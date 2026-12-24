"""Hold the exercise on the screen while study mode is on (2026-12-24).

Study mode used to leave the whole PC open beside the LeetCode page. The Dart
program ``exercise_hold`` (``app/bin/exercise_hold.dart``) opens the page and
Claude side by side in fullscreen and keeps them there, with i3's shortcuts off;
the learn button and the review row get the tutor alone in the same way.
This module starts and stops it.

**Off until the i3 config has the mode** ``exercise`` (``app/tool/i3-exercise.conf``):
:meth:`ScreenHold.ready` asks for it, and without it the page opens as before.

The pipe to its stdin is the safety line: the hold ends when the pipe closes, so
a lock that dies, however it dies, gives the PC back.
``DOCS-unclosable-screen.md``.
"""

from __future__ import annotations

import contextlib
import logging
import os
from pathlib import Path
import subprocess
from typing import TYPE_CHECKING, Final

if TYPE_CHECKING:
    from leetcode_guard._lock_deps import GuardDeps
    from leetcode_guard._tutor_task import TutorTask

_logger: Final = logging.getLogger(__name__)

PROGRAM: Final = (
    Path(__file__).resolve().parent.parent / "app/build/hold/bundle/bin/exercise_hold"
)
ANSWER_S: Final = 2.0
"""i3 answers in well under 0.1 s. This runs once per press of Open, on the Tk
thread, so a hung i3 costs this much and then the page opens without the hold."""


class ScreenHold:
    """Starts and stops the one ``exercise_hold`` of this lock."""

    def __init__(self, program: Path = PROGRAM) -> None:
        """Nothing runs until :meth:`start`."""
        self._program = program
        self._broken = False
        self.task: TutorTask | None = None
        """What the held tutor is for; ``None`` with a page or the rework chat."""
        self.process: subprocess.Popen[bytes] | None = None
        """The hold in charge; ``None`` after :meth:`stop` and :meth:`give_up`."""
        self._with_page = False

    @property
    def active(self) -> bool:
        """Whether the screen is held now. Any thread may ask."""
        process = self.process
        return process is not None and process.poll() is None

    @property
    def has_tab(self) -> bool:
        """Whether there is an extra tab to turn to: LeetCode is held, not the tutor."""
        return self._with_page and self.active

    def turn_tab(self) -> None:
        """LeetCode or the extra tab in front; Ctrl+T does the same."""
        process = self.process
        if process is None or process.stdin is None:
            return
        with contextlib.suppress(OSError):  # it just ended: nothing to turn
            process.stdin.write(b"tab\n")  # ``kTurnTab``, ``hold_main.dart``

    def ready(self) -> bool:
        """Whether a hold can work here: built, never failed, and i3 is set up."""
        if self._broken or not self._program.is_file():
            return False
        return _run(str(self._program), "--check") == 0

    def start(self, url: str) -> subprocess.Popen[bytes] | None:
        """Hold LeetCode's ``url`` and Claude, in place of any hold before it."""
        self._with_page = True
        return self._start("--url", url)

    def start_tutor(
        self, route: str, task: TutorTask | None
    ) -> subprocess.Popen[bytes] | None:
        """Hold the tutor on ``route``; ``task`` stays in :attr:`task`."""
        self._with_page = False
        process = self._start("--tutor", route)
        self.task = task
        return process

    def _start(self, *what: str) -> subprocess.Popen[bytes] | None:
        self.stop()
        try:
            self.process = subprocess.Popen(
                [str(self._program), *what],
                stdin=subprocess.PIPE,
                bufsize=0,  # a line that could not go out must not fail ``stop``
                env=_own_display(),
            )
        except OSError, ValueError:
            _logger.exception("could not start the exercise screen")
            self._broken = True
        return self.process

    def stop(self) -> None:
        """Let go of the screen. Idempotent; never waits (the Tk thread)."""
        process, self.process, self.task = self.process, None, None
        if process is None:
            return
        if process.stdin is not None:
            process.stdin.close()
        process.terminate()

    def give_up(self) -> None:
        """It failed: never again in this lock, and the shortcuts work again.

        A hold that ends by itself has done the second part. A killed one has not.
        """
        self._broken = True
        self.stop()
        _run("i3-msg", 'mode "default"')


def screen_held(deps: GuardDeps) -> bool:
    """Whether this lock holds the screen now."""
    hold = deps.seams.hold
    return hold is not None and hold.active


def tab_offered(deps: GuardDeps) -> bool:
    """Whether the held screen has an extra tab to turn to."""
    hold = deps.seams.hold
    return hold is not None and hold.has_tab


def turn_tab(deps: GuardDeps) -> None:
    """The strip's button for the extra tab."""
    if deps.seams.hold is not None:
        deps.seams.hold.turn_tab()


def release_screen(deps: GuardDeps) -> None:
    """Study mode ended: let go of the screen, if it is held."""
    if deps.seams.hold is not None:
        deps.seams.hold.stop()


def _own_display() -> dict[str, str]:
    """The environment without ``I3SOCK``: ``i3-msg`` then asks ``DISPLAY``'s i3.

    A lock on a hidden display inherits the socket of the real desktop, and
    would hold that screen.
    """
    return {name: value for name, value in os.environ.items() if name != "I3SOCK"}


def _run(*command: str) -> int | None:
    """The exit code, or ``None`` when there was no answer."""
    try:
        return subprocess.run(
            command,
            check=False,
            capture_output=True,
            timeout=ANSWER_S,
            env=_own_display(),
        ).returncode
    except (OSError, subprocess.SubprocessError) as exc:
        _logger.warning("no answer from %s: %r", command[0], exc)
        return None
