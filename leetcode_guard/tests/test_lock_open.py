"""The Open button on the exercise screen, and every way back from it."""

from __future__ import annotations

from typing import TYPE_CHECKING
from unittest.mock import MagicMock

import pytest

from leetcode_guard._study_restart import wind_down_study
from leetcode_guard.tests.test_lock_study import URL, locked_guard

if TYPE_CHECKING:
    from pathlib import Path


class FakeHold:
    """A ``ScreenHold`` that only keeps count."""

    def __init__(self, *, ready: bool = True, starts: bool = True) -> None:
        """Ready to hold, and able to start, unless told otherwise."""
        self.is_ready, self.starts = ready, starts
        self.process: MagicMock | None = None
        self.urls: list[str] = []
        self.task: object = None
        self.gave_up = 0
        self.turned = 0

    @property
    def active(self) -> bool:
        """Whether it holds."""
        return self.process is not None

    @property
    def has_tab(self) -> bool:
        """An extra tab comes with the page."""
        return self.active and self.task is None

    def turn_tab(self) -> None:
        """Count the presses."""
        self.turned += 1

    def ready(self) -> bool:
        """What the test said."""
        return self.is_ready

    def start(self, url: str) -> MagicMock | None:
        """Hold, or fail to."""
        self.urls.append(url)
        self.process = MagicMock(**{"poll.return_value": None}) if self.starts else None
        return self.process

    def start_tutor(self, route: str, task: object) -> MagicMock | None:
        """Hold the tutor, or fail to."""
        self.task = task
        return self.start(route)

    def stop(self) -> None:
        """Let go."""
        self.process = self.task = None

    def give_up(self) -> None:
        """Let go for good."""
        self.process, self.gave_up = None, self.gave_up + 1


@pytest.fixture(name="vt")
def _vt(monkeypatch):
    """Counts how often the text consoles are switched back on."""
    vt = MagicMock()
    monkeypatch.setattr("leetcode_guard._study_steps.restore_vt_switching", vt)
    return vt


def held_guard(tmp_path: Path, hmac_key: Path, hold: FakeHold, **kwargs):
    """A production lock with ``hold`` in place."""
    guard = locked_guard(tmp_path, hmac_key, **{"demo_mode": False, **kwargs})
    guard.deps.seams.hold = hold
    return guard


def exit_with(guard, process: MagicMock, status: int) -> None:
    """The hold ended with ``status``; run the poll that notices."""
    process.poll.return_value = status
    ticks = [
        call.args[1]
        for call in guard.lock.root.after.call_args_list
        if call.args[1].__module__ == "leetcode_guard._launch_watch"
    ]
    ticks[-1]()


def test_open_holds_the_screen(tmp_path, hmac_key, no_spawn, vt):
    """No plain browser, and no text console to walk away to."""
    hold = FakeHold()
    guard = held_guard(tmp_path, hmac_key, hold)
    guard.open_problem(URL)
    assert (hold.urls, no_spawn) == ([URL], [])
    assert guard.session().active
    vt.assert_not_called()
    guard.back_to_lock()
    assert not hold.active


@pytest.mark.parametrize(
    ("ready", "demo"), [(False, False), (True, True)], ids=["not set up", "demo"]
)
def test_otherwise_open_is_what_it_was(
    tmp_path, hmac_key, no_spawn, vt, *, ready, demo
):
    """The i3 config has no mode yet, or this is the demo."""
    hold = FakeHold(ready=ready)
    guard = held_guard(tmp_path, hmac_key, hold, demo_mode=demo)
    guard.open_problem(URL)
    assert (hold.urls, no_spawn) == ([], [URL])
    assert vt.called is guard.run_state.config.resolved_disable_vt()


def test_a_hold_that_does_not_start_opens_the_browser(tmp_path, hmac_key, no_spawn, vt):
    """The way to the exercise must work without it (the 2026-08-05 rule)."""
    guard = held_guard(tmp_path, hmac_key, FakeHold(starts=False))
    guard.open_problem(URL)
    assert no_spawn == [URL]
    assert guard.session().active
    vt.assert_called_once()


def test_a_hold_that_ends_early_opens_the_browser(tmp_path, hmac_key, no_spawn, vt):
    """The page never came (4), or somebody killed the program (-9)."""
    hold = FakeHold()
    guard = held_guard(tmp_path, hmac_key, hold)
    guard.open_problem(URL)
    exit_with(guard, hold.process, 4)
    assert (hold.gave_up, no_spawn) == (1, [URL])
    assert guard.session().active
    vt.assert_called_once()


def test_nothing_to_study_with_brings_the_lock_back(
    tmp_path, hmac_key, no_spawn, monkeypatch
):
    """The hold ended and the browser fails too."""
    hold = FakeHold()
    guard = held_guard(tmp_path, hmac_key, hold)
    guard.open_problem(URL)
    monkeypatch.setattr(
        "leetcode_guard._lock_open.launch",
        lambda _url: MagicMock(ok=False, reason="vanished"),
    )
    exit_with(guard, hold.process, 5)
    assert not guard.session().active
    assert no_spawn == []


def test_the_end_of_an_older_hold_changes_nothing(tmp_path, hmac_key, no_spawn):
    """A second Open replaced it; its exit must not end the new one."""
    hold = FakeHold()
    guard = held_guard(tmp_path, hmac_key, hold)
    guard.open_problem(URL)
    first = hold.process
    exit_first = guard.lock.root.after.call_args_list[:]
    guard.open_problem(URL)
    first.poll.return_value = -9
    for call in exit_first:
        if call.args[1].__module__ == "leetcode_guard._launch_watch":
            call.args[1]()
    assert (hold.gave_up, hold.active, no_spawn) == (0, True, [])


def test_a_restart_lets_go_of_the_screen(tmp_path, hmac_key, no_spawn):
    """The lock that starts next decides what the screen shows."""
    hold = FakeHold()
    guard = held_guard(tmp_path, hmac_key, hold)
    guard.open_problem(URL)
    wind_down_study(guard)
    assert not hold.active
    assert no_spawn == []
