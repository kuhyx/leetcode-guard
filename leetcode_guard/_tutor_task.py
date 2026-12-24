"""When the held tutor is done: the module is learnt, or its due cards are.

kuhy (2026-12-24): the tutor keeps the screen until the cards of the module are
finished, then the lock comes back by itself, so he can choose an exercise. The
lock already reads the tutor's files on every poll; this asks each repaint
whether what the press was for is done.

"Cannot check" is never "done": files that cannot be read leave the tutor on the
screen, and the strip still has the way back.

Only for a tutor that :class:`~leetcode_guard._hold.ScreenHold` holds. In a plain
window the session has no end of its own, as before.
"""

from __future__ import annotations

import logging
from typing import TYPE_CHECKING, Final, NamedTuple, Protocol

from leetcode_guard._review_due import DueStatus

if TYPE_CHECKING:
    from leetcode_guard._lock_deps import GuardDeps
    from leetcode_guard._lock_state import RunState
    from leetcode_guard._review_due import DueRead
    from leetcode_guard._viewmodel import ViewModel
    from leetcode_guard._viewmodel_phase import PhaseScreen

_logger: Final = logging.getLogger(__name__)


class TutorTask(NamedTuple):
    """What one press sent him to the tutor for."""

    unit: str
    review: bool
    """The due cards of a unit being solved; else its theory."""


class TutorHost(Protocol):
    """What :func:`return_when_learnt` needs from the lock."""

    deps: GuardDeps
    run_state: RunState
    model: ViewModel

    def back_to_lock(self) -> None:
        """End study mode for a real reason: forget it, re-assert the lock."""


def tutor_task(screen: PhaseScreen) -> TutorTask | None:
    """The task the screen shows; ``None``: the rework chat, which has no end."""
    if screen.phase == "theory":
        return TutorTask(screen.unit, review=False)
    if screen.review is not None:
        return TutorTask(screen.unit, review=True)
    return None


def task_done(task: TutorTask, screen: PhaseScreen, due: DueRead | None) -> bool:
    """Whether the screen now proves ``task`` done.

    Theory: the unit moved on to its problems, or the next unit's theory leads.
    The step inside a unit (learn, review, fix a card) is not an end: its button
    leads to the next one. Phase "none" is what an unreadable phase looks like.
    """
    if task.review:
        return due is not None and due.status is DueStatus.CLEAR
    return screen.phase == "solve" or (
        screen.phase == "theory" and screen.unit != task.unit
    )


def return_when_learnt(host: TutorHost) -> None:
    """After a repaint: put the lock back once the held tutor's task is done."""
    hold = host.deps.seams.hold
    if hold is None or hold.task is None or not hold.active:
        return
    if task_done(hold.task, host.model.screen, host.run_state.phases.review):
        _logger.info("the tutor is done with %s; back to the lock", hold.task)
        host.back_to_lock()
