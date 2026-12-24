"""What a press sends him to the tutor for, and what proves it done."""

from __future__ import annotations

from dataclasses import replace

import pytest

from leetcode_guard._review_due import CLEAR, UNKNOWN
from leetcode_guard._tutor_task import TutorTask, task_done, tutor_task
from leetcode_guard._viewmodel_phase import NONE_SCREEN, build_phase_screen
from leetcode_guard.tests._phase_fixtures import SOLVE, THEORY
from leetcode_guard.tests._review_first_fixtures import DUE

LEARN = TutorTask("prefix-sums", review=False)
REVIEW = TutorTask("prefix-sums", review=True)
LEARNING = build_phase_screen(THEORY)
SOLVING = build_phase_screen(SOLVE)
REVIEWING = build_phase_screen(SOLVE, DUE)


@pytest.mark.parametrize(
    ("screen", "task"),
    [(LEARNING, LEARN), (REVIEWING, REVIEW), (SOLVING, None), (NONE_SCREEN, None)],
    ids=["theory", "cards due", "rework chat", "no phase"],
)
def test_the_task_is_what_the_screen_asks_for(screen, task):
    """The rework chat has no end the lock could see."""
    assert tutor_task(screen) == task


@pytest.mark.parametrize(
    ("screen", "due", "done"),
    [
        (LEARNING, None, False),
        (build_phase_screen(replace(THEORY, step="review")), None, False),
        (NONE_SCREEN, None, False),
        (SOLVING, UNKNOWN, True),
        (REVIEWING, DUE, True),
        (build_phase_screen(replace(THEORY, unit="stack-queue")), None, True),
    ],
    ids=["same", "next step", "unreadable", "solve", "solve, cards due", "next unit"],
)
def test_theory_is_done_when_the_unit_moved_on(screen, due, done):
    """An unreadable phase paints "none": that is not a learnt module."""
    assert task_done(LEARN, screen, due) is done


@pytest.mark.parametrize(
    ("screen", "due", "done"),
    [
        (REVIEWING, DUE, False),
        (SOLVING, UNKNOWN, False),
        (SOLVING, None, False),
        (SOLVING, CLEAR, True),
    ],
    ids=["due", "cannot check", "module unknown", "clear"],
)
def test_a_review_is_done_when_nothing_is_due(screen, due, done):
    """Only the tutor's signed file says so."""
    assert task_done(REVIEW, screen, due) is done
