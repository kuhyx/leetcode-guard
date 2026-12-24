"""Leaving the exercise brings the full lock back (kuhy, 2026-12-24).

X is faked here; ``scripts/verify_study_leash.py`` asks a real i3.
"""

from __future__ import annotations

from types import SimpleNamespace
from unittest.mock import MagicMock

import pytest

from leetcode_guard import _focus_sight, _study_leash
from leetcode_guard._focus_sight import FocusWatch, Sight, is_exercise, look
from leetcode_guard._study_leash import AWAY_LIMIT_S, LAUNCH_S, AwayBudget, StudyLeash


class GoneError(Exception):
    """The window was closed while we looked."""


@pytest.mark.parametrize(
    ("wm_class", "title", "expected"),
    [
        (("helium", "Helium"), "Print in Order - LeetCode - Helium", True),
        (("chromium", "Chromium"), "Print in Order - LeetCode", True),
        (("firefox", "firefox"), "Two Sum - LeetCode \u2014 Mozilla Firefox", True),
        (("helium", "Helium"), "leetcode.com/problems/two-sum - Helium", True),
        (("tutor", "tutor"), "anything", True),
        (("helium", "Helium"), "Two Sum - LeetCode - YouTube - Helium", False),
        (("helium", "Helium"), "leetcode - Google Search - Helium", False),
        (("terminator", "Terminator"), "Leetcode lock bypass", False),
        ((), "", False),
    ],
)
def test_only_the_exercise_counts(wm_class, title, expected):
    """A video or a terminal about LeetCode is not the exercise."""
    assert is_exercise(wm_class, title) is expected


def display(*, manager: bool = True, active=(7,), title: object = b"", gone=False):
    """A fake X connection with one focused window."""
    root_props = {
        "_NET_SUPPORTING_WM_CHECK": SimpleNamespace(value=[1]) if manager else None,
        "_NET_ACTIVE_WINDOW": None if active is None else SimpleNamespace(value=active),
    }
    fake, window = MagicMock(), MagicMock()
    fake.intern_atom.side_effect = lambda name: name
    fake.screen().root.get_full_property.side_effect = lambda atom, _: root_props[atom]
    fake.create_resource_object.return_value = window
    window.get_wm_class.return_value = None
    window.get_full_property.return_value = (
        None if title is None else SimpleNamespace(value=title)
    )
    if gone:
        window.get_full_property.side_effect = GoneError
    return fake


@pytest.mark.parametrize(
    ("fake", "expected"),
    [
        (display(title=b"Two Sum - LeetCode"), Sight.ON_TASK),
        (display(title="Two Sum - LeetCode"), Sight.ON_TASK),
        (display(title=None), Sight.AWAY),
        (display(active=(0,)), Sight.AWAY),
        (display(active=None), Sight.AWAY),
        (display(gone=True), Sight.AWAY),
        (display(manager=False), Sight.UNKNOWN),
    ],
)
def test_look(fake, expected):
    """A closed page is away; a screen nobody manages cannot be checked."""
    assert look(fake, GoneError) is expected


@pytest.mark.parametrize(
    ("held", "expected"), [(True, Sight.BESIDE), (False, Sight.AWAY)]
)
@pytest.mark.parametrize(
    "wm_class", [("xterm", "leetcode-coach"), ("chromium", "leetcode-search")]
)
def test_claude_and_the_extra_tab_count_only_when_held(wm_class, held, expected):
    """Anyone can give a window that class; the hold is what makes it safe."""
    fake = display(title=b"Claude")
    fake.create_resource_object().get_wm_class.return_value = wm_class
    assert look(fake, GoneError, held=held) is expected


def spend(budget: AwayBudget, sight: Sight, seconds: float) -> bool:
    """Spend whole seconds one tick at a time; whether it ran out."""
    ran_out = False
    for _ in range(int(seconds)):
        ran_out = budget.spend(sight, 1.0) or ran_out
    return ran_out


def test_never_showing_the_exercise_runs_out():
    """Open, then close the page at once: the launch time, then the limit."""
    budget = AwayBudget()
    budget.opened()
    assert not spend(budget, Sight.AWAY, LAUNCH_S + AWAY_LIMIT_S - 1)
    assert budget.spend(Sight.AWAY, 1.0)


def test_the_launch_time_ends_at_the_first_sight_of_the_exercise():
    """The original bypass: the page shows, then it is closed."""
    budget = AwayBudget()
    budget.opened()
    budget.spend(Sight.ON_TASK, 1.0)
    assert spend(budget, Sight.AWAY, AWAY_LIMIT_S)


def test_a_new_open_does_not_refill_but_work_does():
    """Pressing Open again must not be the new way round."""
    budget = AwayBudget()
    spend(budget, Sight.AWAY, 12)
    budget.opened()
    assert budget.away == pytest.approx(12)
    spend(budget, Sight.ON_TASK, 40)
    assert budget.away == pytest.approx(2)


@pytest.mark.parametrize("sight", [Sight.UNKNOWN, Sight.OTHER_LOCK, Sight.BESIDE])
def test_what_cannot_be_blamed_is_not_counted(sight):
    """No answer, or another lock on the screen, never re-locks."""
    assert not spend(AwayBudget(), sight, 500)


def test_a_stall_is_not_time_away():
    """One late tick (a suspend) counts at most two seconds."""
    budget = AwayBudget()
    assert not budget.spend(Sight.AWAY, 9_999)
    assert budget.away == pytest.approx(2)


@pytest.fixture(name="leash")
def _leash(monkeypatch):
    monkeypatch.setattr(_study_leash, "FocusWatch", MagicMock())
    monkeypatch.setattr(_study_leash, "stronger_claims", lambda _arbiter: ())
    host = MagicMock()
    host.run_state.demo = False
    clock = iter(range(10_000))
    return StudyLeash(host, MagicMock(), now=lambda: float(next(clock))), host


def test_the_lock_comes_back_by_itself(leash):
    """Through back_to_lock, which also clears the restart marker."""
    strap, host = leash
    strap.start()
    strap.start()  # a second Open while studying: still one loop
    host.root.after.assert_called_once()
    other_lock, held = _study_leash.FocusWatch.call_args.args
    assert not other_lock()
    assert held()  # a MagicMock host holds its screen
    strap.watch.sight = Sight.AWAY
    ticks = 0
    while not host.back_to_lock.called:
        strap.tick()
        ticks += 1
    assert ticks == LAUNCH_S + AWAY_LIMIT_S
    strap.stop()
    strap.stop()
    strap.tick()  # a tick already queued when study ended does nothing
    host.back_to_lock.assert_called_once()


def test_stop_cancels_the_pending_tick_and_the_demo_never_starts(leash):
    """A solve or Back to lock leaves nothing running."""
    strap, host = leash
    strap.start()
    strap.stop()
    host.root.after_cancel.assert_called_once()
    host.run_state.demo = True
    strap.start()
    assert strap.watch is None


def _xerror():
    names = ("DisplayError", "XError", "ConnectionClosedError")
    return MagicMock(**dict.fromkeys(names, GoneError))


def test_the_watch_reports_then_fails_to_unknown(monkeypatch):
    """While X answers, the sight is live; after an error it is UNKNOWN."""
    seen, others = [], iter([True, False])
    watch = FocusWatch(lambda: next(others))
    monkeypatch.setattr(_focus_sight, "look", lambda *_, **__: Sight.ON_TASK)
    monkeypatch.setattr(_focus_sight, "xlib_failures", lambda _: (OSError,))

    def wait(_seconds):
        seen.append(watch.sight)
        if len(seen) == 2:
            raise OSError

    watch._stop = MagicMock(wait=wait, is_set=lambda: False)
    watch.run(MagicMock(), _xerror())
    assert seen == [Sight.OTHER_LOCK, Sight.ON_TASK]
    assert watch.sight is Sight.UNKNOWN


def test_a_stopped_watch_looks_no_more():
    """Study mode ended: the thread closes its connection and goes."""
    watch, modules = FocusWatch(lambda: False), MagicMock()
    watch.stop()
    watch.run(modules, _xerror())
    modules.Display.return_value.close.assert_called_once()
    assert watch.sight is Sight.UNKNOWN


def test_start_needs_python_xlib(monkeypatch):
    """Without it nothing is watched, and that is said."""
    monkeypatch.setattr(_focus_sight.threading, "Thread", thread := MagicMock())
    monkeypatch.setattr(_focus_sight, "load_xlib", lambda *_: None)
    assert FocusWatch(lambda: False).start() is False
    monkeypatch.setattr(_focus_sight, "load_xlib", lambda *_: (1, 2))
    watch = FocusWatch(lambda: False)
    assert watch.start() is True
    thread.return_value.start.assert_called_once()
    watch.stop()
