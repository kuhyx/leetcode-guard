"""What a problem's Open button does: the exercise screen, or a plain browser.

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

    from leetcode_guard._hold import ScreenHold
    from leetcode_guard._lock_deps import GuardDeps
    from leetcode_guard._lock_state import RunState
    from leetcode_guard._study import StudySession

    Say = Callable[..., None]  # ``StudyMixin._say(message, url=...)``

_logger: Final = logging.getLogger(__name__)


class OpenHost(Protocol):
    """What the Open button needs from the lock (``StudyMixin``)."""

    deps: GuardDeps
    run_state: RunState
    lock: Any

    def enter_study(self, spawn: Callable[[], bool], *, held: bool = False) -> None:
        """Suspend, spawn, roll back on a failed spawn, raise the strip."""

    def session(self) -> StudySession:
        """The study session."""

    def back_to_lock(self) -> None:
        """End study mode for a real reason: forget it, re-assert the lock."""


class OpenButton:
    """Built per press by ``StudyMixin.open_problem``, like ``LearnButton``."""

    def __init__(self, host: OpenHost, say: Say) -> None:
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
        hold = None if self._host.run_state.demo else self._host.deps.seams.hold
        if hold is not None and hold.ready():
            self._host.enter_study(lambda: self._take(hold, url), held=True)
        else:
            self._host.enter_study(lambda: self._spawn(url))

    def _take(self, hold: ScreenHold, url: str) -> bool:
        """Hold the screen for ``url``; without a hold, the plain browser."""
        process = hold.start(url)
        if process is None:
            return self._unheld(url)
        watch_exit(
            self._host.lock.root.after,
            process,
            lambda status: self._ended(hold, process, url, status),
        )
        return True

    def _ended(self, hold: ScreenHold, process: object, url: str, status: int) -> None:
        """The hold ended by itself, so the page may never have opened."""
        if hold.process is not process:
            return  # stopped on purpose, or a newer hold is in charge
        _logger.warning(
            "the exercise screen ended with %d; opening %s without it", status, url
        )
        hold.give_up()
        if not self._unheld(url):
            self._host.back_to_lock()

    def _unheld(self, url: str) -> bool:
        """The page the old way, after study mode was entered for a held screen."""
        self._host.session().free_vt()
        return self._spawn(url)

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
