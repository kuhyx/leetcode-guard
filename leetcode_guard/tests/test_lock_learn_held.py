"""The learn button on the held screen, and the lock coming back by itself."""

from __future__ import annotations

from typing import TYPE_CHECKING

import pytest

from leetcode_guard import _glyphs as g
from leetcode_guard._browser import LaunchResult
from leetcode_guard._tutor_task import TutorTask
from leetcode_guard.tests._phase_fixtures import SOLVE, SUBJECT, THEORY, unit_pool
from leetcode_guard.tests._review_first_fixtures import (
    ROUTE,
    SOLVE_R,
    T_MS,
    install_tutor,
    write_module_due,
)
from leetcode_guard.tests.test_lock_open import FakeHold, exit_with, held_guard

if TYPE_CHECKING:
    from pathlib import Path

    from leetcode_guard._phase_view import PhaseView

LEARN = f"/learn/{SUBJECT}/prefix-sums"
REWORK = f"/rework/{SUBJECT}/prefix-sums/range-sum"


@pytest.fixture(name="tutor", autouse=True)
def _tutor(monkeypatch: pytest.MonkeyPatch) -> list[str]:
    return install_tutor(monkeypatch)


def _guard(tmp_path: Path, key: Path, hold: FakeHold, view: PhaseView):
    """A lock that starts on ``view``."""
    return held_guard(tmp_path, key, hold, pool=unit_pool(), phase=lambda: view)


def _poll(guard, view: PhaseView | None = None) -> None:
    """One poll's repaint, which reads ``view`` from now on."""
    if view is not None:
        guard.deps.seams.phase = lambda: view
    guard.repaint(guard.deps.probe)


def test_learn_holds_the_tutor(tmp_path, hmac_key, tutor):
    """No plain window; Back to lock lets go."""
    hold = FakeHold()
    guard = _guard(tmp_path, hmac_key, hold, THEORY)
    assert guard.open_learn(LEARN)
    assert (hold.urls, tutor) == ([LEARN], [])
    assert hold.task == TutorTask("prefix-sums", review=False)
    assert guard.session().active
    guard.back_to_lock()
    assert not hold.active


def test_the_lock_comes_back_when_the_module_is_learnt(tmp_path, hmac_key):
    """Not on a poll that changes nothing."""
    hold = FakeHold()
    guard = _guard(tmp_path, hmac_key, hold, THEORY)
    guard.open_learn(LEARN)
    _poll(guard)
    assert guard.session().active
    _poll(guard, SOLVE)
    assert not guard.session().active
    assert not hold.active
    assert guard.strip is None


def test_the_lock_comes_back_when_the_due_cards_are_done(tmp_path, hmac_key):
    """The tutor's signed file says nothing is due any more."""
    write_module_due(hmac_key, [T_MS - 1])
    hold = FakeHold()
    guard = _guard(tmp_path, hmac_key, hold, SOLVE_R)
    guard.open_problem(ROUTE)
    _poll(guard)
    assert hold.active
    write_module_due(hmac_key, [T_MS + 3_600_000])
    _poll(guard)
    assert not guard.session().active


def test_the_rework_chat_ends_by_hand(tmp_path, hmac_key):
    """It has no last card, so no poll ends it."""
    hold = FakeHold()
    guard = _guard(tmp_path, hmac_key, hold, SOLVE)
    guard.open_learn(REWORK)
    _poll(guard)
    assert hold.active


def test_a_hold_that_fails_opens_the_plain_tutor(tmp_path, hmac_key, tutor):
    """As with the page: the way to the work must not depend on the hold."""
    hold = FakeHold()
    guard = _guard(tmp_path, hmac_key, hold, THEORY)
    guard.open_learn(LEARN)
    exit_with(guard, hold.process, 4)
    assert (hold.gave_up, tutor) == (1, [LEARN])
    _poll(guard, SOLVE)
    assert guard.session().active  # a plain window has no end of its own


def test_no_tutor_at_all_brings_the_lock_back(tmp_path, hmac_key, monkeypatch):
    """The hold ended and the launcher fails too."""
    hold = FakeHold()
    guard = _guard(tmp_path, hmac_key, hold, THEORY)
    guard.open_learn(LEARN)
    monkeypatch.setattr(
        "leetcode_guard._lock_learn.launch_tutor",
        lambda _route: LaunchResult(ok=False, reason="vanished"),
    )
    exit_with(guard, hold.process, 5)
    assert not guard.session().active
    marks = [
        call.kwargs.get("text")
        for view in guard.frames.views.values()
        for call in view.phase.learn.configure.call_args_list
    ]
    assert g.NO_ENTRY in marks
