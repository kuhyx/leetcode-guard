"""What a problem's Open button does: the held screen, or a plain browser.

The ordering that matters: **find the browser before touching the grab.**
Discovering there is none after standing the lock down would leave the machine
unguarded for nothing.
"""

from __future__ import annotations

import logging
from typing import TYPE_CHECKING, Any, Final, Protocol

from leetcode_guard._browser import find_opener, launch
from leetcode_guard._launch_watch import watch_exit

if TYPE_CHECKING:
    from collections.abc import Callable
    import subprocess

    from leetcode_guard._hold import ScreenHold
    from leetcode_guard._lock_deps import GuardDeps
    from leetcode_guard._lock_state import RunState
    from leetcode_guard._study import StudySession

    Say = Callable[..., None]  # ``StudyMixin._say(message, url=...)``

_logger: Final = logging.getLogger(__name__)


class HoldHost(Protocol):
    """What holding the screen needs from the lock (``StudyMixin``)."""

    deps: GuardDeps
    run_state: RunState
    lock: Any

    def enter_study(self, spawn: Callable[[], bool], *, held: bool = False) -> None:
        """Suspend, spawn, roll back on a failed spawn, raise the strip."""

    def session(self) -> StudySession:
        """The study session (``active``, ``generation``)."""

    def back_to_lock(self) -> None:
        """End study mode for a real reason: forget it, re-assert the lock."""


def enter_held(
    host: HoldHost,
    start: Callable[[ScreenHold], subprocess.Popen[bytes] | None],
    plain: Callable[[], bool],
) -> None:
    """Enter study mode on what ``start`` holds, or on ``plain`` without a hold.

    ``plain`` is also the answer to a hold that does not start or ends by itself:
    its window may never have opened.
    """
    hold = None if host.run_state.demo else host.deps.seams.hold
    if hold is None or not hold.ready():
        host.enter_study(plain)
        return

    def unheld() -> bool:
        host.session().free_vt()  # study mode was entered for a held screen
        return plain()

    def take() -> bool:
        process = start(hold)
        if process is None:
            return unheld()

        def ended(status: int) -> None:
            if hold.process is not process:
                return  # stopped on purpose, or a newer hold is in charge
            _logger.warning("the held screen ended with %d; going on plain", status)
            hold.give_up()
            if not unheld():
                host.back_to_lock()

        watch_exit(host.lock.root.after, process, ended)
        return True

    host.enter_study(take, held=True)


class OpenButton:
    """Built per press by ``StudyMixin.open_problem``, like ``LearnButton``."""

    def __init__(self, host: HoldHost, say: Say) -> None:
        """Keep the lock and its status-line reporter."""
        self._host = host
        self._say = say

    def open_problem(self, url: str) -> None:
        """Open ``url``, standing the lock down so it can be worked on.

        Each step can refuse: 1. resolve a browser **without spawning** (none: no
        suspend); 2. suspend (a failure leaves the lock fully asserted); 3. spawn
        for real (a failure rolls the suspend back).
        """
        if find_opener() is None:
            self._say("no browser launcher found", url=url)
            _logger.warning("no browser to open %s with; the lock is unchanged", url)
            return
        enter_held(self._host, lambda hold: hold.start(url), lambda: self._spawn(url))

    def _spawn(self, url: str) -> bool:
        """Launch the browser, reporting failure on the surface.

        Guarded though :func:`launch` promises not to raise: the grab is down, so
        anything escaping skips the rollback and leaves the machine open.
        """
        try:
            result = launch(url)
        except Exception:  # pylint: disable=broad-exception-caught
            _logger.exception("the browser launcher raised; treating as a failure")
            self._say("the browser launcher raised", url=url)
            return False
        if not result.ok:
            self._say(f"could not open a browser ({result.reason})", url=url)
        return result.ok
