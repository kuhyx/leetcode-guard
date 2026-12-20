"""The stall watchdog names a freeze's cause while it lasts (c890f31a)."""

from __future__ import annotations

import logging
import threading
import time
from typing import TYPE_CHECKING
from unittest.mock import MagicMock

from leetcode_guard._stall_watchdog import StallWatchdog, system_lines, watching

if TYPE_CHECKING:
    from pathlib import Path

    import pytest


class FakeRoot:
    """Records ``after`` calls; runs nothing."""

    def __init__(self) -> None:
        """No jobs yet."""
        self.jobs: list[object] = []

    def after(self, _ms: int, func: object) -> str:
        """Remember the job."""
        self.jobs.append(func)
        return "job"


class Clock:
    """A settable clock."""

    def __init__(self) -> None:
        """Start at zero."""
        self.now = 0.0

    def __call__(self) -> float:
        """The current fake time."""
        return self.now


def make(tmp_path: Path) -> tuple[StallWatchdog, Clock, list[str]]:
    """A watchdog on a fake root and clock, with a /proc stand-in."""
    (tmp_path / "pressure").mkdir()
    (tmp_path / "pressure" / "cpu").write_text("some avg10=30.00\nfull avg10=0.00\n")
    (tmp_path / "loadavg").write_text("29.10 20.00 10.00 3/900 123\n")
    clock, said = Clock(), []
    return (
        StallWatchdog(FakeRoot(), clock=clock, report=said.append, proc=tmp_path),
        clock,
        said,
    )


def test_a_beat_on_time_reports_nothing(tmp_path: Path):
    """A loop that keeps beating is not a stall."""
    dog, clock, said = make(tmp_path)
    dog.start()
    clock.now = 0.4
    dog._heartbeat()
    clock.now = 0.6

    assert not dog.check()
    assert not said
    dog.stop()


def test_a_missed_beat_reports_the_stack_and_the_pressure_once(tmp_path: Path):
    """The Tk thread's stack, PSI and loadavg, once per stall."""
    dog, clock, said = make(tmp_path)
    dog.start()
    clock.now = 1.2

    assert dog.check()
    assert not dog.check()
    assert len(said) == 1
    assert "has not run for" in said[0]
    assert "test_a_missed_beat" in said[0]
    assert "pressure/cpu: some avg10=30.00 | full avg10=0.00" in said[0]
    assert "loadavg: 29.10" in said[0]
    dog.stop()


def test_the_next_stall_reports_again(tmp_path: Path):
    """After the loop beats again, a second freeze is a second report."""
    dog, clock, said = make(tmp_path)
    dog.start()
    clock.now = 1.0
    dog.check()
    dog._heartbeat()
    clock.now = 2.5

    assert dog.check()
    assert len(said) == 2
    dog.stop()


def test_missing_proc_files_are_skipped(tmp_path: Path):
    """No /proc/pressure (old kernel): the line is absent, nothing raises."""
    assert system_lines(tmp_path) == ""


def test_the_thread_catches_a_real_freeze(caplog: pytest.LogCaptureFixture):
    """A thread polling the real clock logs a WARNING for a 1.2 s block."""
    root = FakeRoot()
    with caplog.at_level(logging.WARNING), watching(root, None):
        time.sleep(1.2)
        deadline = time.monotonic() + 2
        while "has not run for" not in caplog.text and time.monotonic() < deadline:
            time.sleep(0.05)

    assert "has not run for" in caplog.text
    assert not [
        t
        for t in threading.enumerate()
        if t.name == "tk-stall-watchdog" and t.is_alive() and t.daemon is False
    ]


def test_the_watching_thread_samples_the_meter(tmp_path: Path):
    """The watchdog feeds the host-stall meter on every pass."""
    meter = MagicMock()
    dog = StallWatchdog(FakeRoot(), meter=meter)
    dog.start()
    deadline = time.monotonic() + 2
    while not meter.sample.called and time.monotonic() < deadline:
        time.sleep(0.02)
    dog.stop()
    assert meter.sample.called


def test_a_watchdog_without_a_meter_still_watches(caplog: pytest.LogCaptureFixture):
    """No meter (tools, tests): the thread only checks the heartbeat."""
    dog = StallWatchdog(FakeRoot())
    with caplog.at_level(logging.WARNING):
        dog.start()
        deadline = time.monotonic() + 2
        while "has not run for" not in caplog.text and time.monotonic() < deadline:
            time.sleep(0.05)
        dog.stop()
    assert "has not run for" in caplog.text
