"""Study mode lasts only while the exercise is the window in use.

Until 2026-12-24 study mode had no condition at all: press Open, close the
LeetCode tab, and the PC stayed free all day behind a small strip. Now time away
from the exercise is counted, and when it runs out the full lock comes back by
itself, exactly as "Back to lock" brings it (the restart marker goes too, or a
restart would undo it). Open is on that screen, so the way to the exercise is
still one press (the 2026-08-05 rule).

* :data:`LAUNCH_S` after Open, a browser may start before anything counts.
* Then :data:`AWAY_LIMIT_S` away in total. Time on the exercise earns it back at
  :data:`REFILL` per second; a new Open does not, or pressing it would be the
  new bypass.
* ``UNKNOWN``, another lock on the screen and Claude on a held exercise screen
  (``_hold``) count nothing (``_focus_sight``).

It decides no credit, charge or settled day: only which of its two states an
unpaid lock is in.
"""

from __future__ import annotations

import logging
import time
from typing import TYPE_CHECKING, Any, Final, Protocol

from gatelock import stronger_claims

from leetcode_guard._focus_sight import FocusWatch, Sight
from leetcode_guard._hold import screen_held

if TYPE_CHECKING:
    from collections.abc import Callable

    from gatelock import Arbiter

    from leetcode_guard._lock_deps import GuardDeps
    from leetcode_guard._lock_state import RunState

_logger: Final = logging.getLogger(__name__)

LAUNCH_S: Final = 20.0
AWAY_LIMIT_S: Final = 20.0
REFILL: Final = 0.25
TICK_MS: Final = 1_000
_MAX_STEP_S: Final = 2.0
"""One tick counts at most this much, so a stall or a suspend is not time away."""


class AwayBudget:
    """Counts time away from the exercise. No Tk, no X, no clock."""

    def __init__(self) -> None:
        """Start with nothing used."""
        self.away = 0.0
        self._launching = 0.0

    def opened(self) -> None:
        """Open was pressed: allow a launch. Time already spent away stays."""
        self._launching = LAUNCH_S

    def spend(self, sight: Sight, seconds: float) -> bool:
        """Count ``seconds`` of ``sight``; whether the time away has run out."""
        step = min(seconds, _MAX_STEP_S)
        if sight is Sight.ON_TASK:
            self._launching = 0.0
            self.away = max(0.0, self.away - step * REFILL)
        elif sight is Sight.AWAY and self._launching > 0:
            self._launching -= step
        elif sight is Sight.AWAY:
            self.away += step
        return self.away >= AWAY_LIMIT_S


class LeashHost(Protocol):
    """What the leash needs from the lock (``LeetcodeGuard``)."""

    root: Any
    run_state: RunState
    deps: GuardDeps

    def back_to_lock(self) -> None:
        """End study mode for a real reason and re-assert the lock."""


class StudyLeash:
    """Runs the budget on the Tk loop while study mode is on."""

    def __init__(
        self,
        host: LeashHost,
        arbiter: Arbiter,
        *,
        now: Callable[[], float] = time.monotonic,
    ) -> None:
        """Prepare a leash; nothing runs until :meth:`start`."""
        self._host = host
        self._arbiter = arbiter
        self._now = now
        self._last = 0.0
        self._job: str | None = None
        self.budget = AwayBudget()
        self.watch: FocusWatch | None = None

    def start(self) -> None:
        """Open was pressed (or a restart resumed study). Never in the demo."""
        if self._host.run_state.demo:
            return
        self.budget.opened()
        if self.watch is not None:
            return
        self.watch = FocusWatch(
            lambda: bool(stronger_claims(self._arbiter)),
            lambda: screen_held(self._host.deps),
        )
        self.watch.start()
        self._last = self._now()
        self._job = self._host.root.after(TICK_MS, self.tick)

    def stop(self) -> None:
        """Study mode ended. Idempotent."""
        watch, self.watch = self.watch, None
        job, self._job = self._job, None
        if watch is not None:
            watch.stop()
        if job is not None:
            self._host.root.after_cancel(job)

    def tick(self) -> None:
        """Count one step; put the lock back when the time away has run out."""
        self._job = None
        if self.watch is None:
            return
        now = self._now()
        step, self._last = now - self._last, now
        if self.budget.spend(self.watch.sight, step):
            _logger.warning("the exercise was left for too long; locking again")
            # Not zero: right after a relock there is little left to wander with.
            self.budget.away = AWAY_LIMIT_S / 2
            self._host.back_to_lock()
            return
        self._job = self._host.root.after(TICK_MS, self.tick)
