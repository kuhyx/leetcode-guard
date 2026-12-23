# Copyright (c) 2026 Krzysztof Rudnicki
"""A freeze during a switch of virtual terminals is not the lock's bug."""

from __future__ import annotations

import json
import logging
import time
from typing import TYPE_CHECKING
from unittest.mock import MagicMock

from gatelock.error_report import Reporter

from leetcode_guard import _host_stall
from leetcode_guard._host_stall import PressureMeter, watch_stalls
from leetcode_guard._stall_watchdog import StallWatchdog
from leetcode_guard._vt_switch import TerminalWatch

if TYPE_CHECKING:
    from pathlib import Path

    import pytest


class Clock:
    """A settable monotonic clock."""

    def __init__(self) -> None:
        """Start at 100 s."""
        self.now = 100.0

    def __call__(self) -> float:
        """The current fake time."""
        return self.now


def rig(tmp_path: Path) -> tuple[Path, Clock, TerminalWatch]:
    """The active-terminal file on tty7, a clock and a watch on both."""
    path = tmp_path / "active"
    path.write_text("tty7\n", encoding="ascii")
    clock = Clock()
    return path, clock, TerminalWatch(path, clock=clock)


def test_a_terminal_that_stays_is_no_switch(tmp_path: Path) -> None:
    _, clock, terminals = rig(tmp_path)
    assert terminals.switched(clock.now) is None  # no samples yet
    terminals.sample()
    clock.now += 0.1
    terminals.sample()
    assert terminals.switched(100.0) is None


def test_a_switch_is_named_from_the_start_of_the_freeze(tmp_path: Path) -> None:
    path, clock, terminals = rig(tmp_path)
    terminals.sample()  # t=100, tty7
    clock.now = 101.0
    path.write_text("tty1\n", encoding="ascii")
    assert terminals.switched(100.5) == "tty7 to tty1"
    terminals.sample()  # t=101, tty1
    assert terminals.switched(100.5) == "tty7 to tty1"
    assert terminals.switched(101.0) is None  # switched before this freeze


def test_a_switch_there_and_back_is_a_switch(tmp_path: Path) -> None:
    path, clock, terminals = rig(tmp_path)
    terminals.sample()
    clock.now = 101.0
    path.write_text("tty1\n", encoding="ascii")
    terminals.sample()
    path.write_text("tty7\n", encoding="ascii")
    assert terminals.switched(100.0) == "tty7 to tty1 to tty7"


def test_no_terminal_file_is_warned_of_once(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    terminals = TerminalWatch(tmp_path / "none")
    with caplog.at_level(logging.WARNING):
        terminals.sample()
        terminals.sample()
    assert caplog.text.count("no active terminal in") == 1
    assert terminals.switched(0.0) is None


def test_a_freeze_during_a_switch_is_journalled(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    path, clock, terminals = rig(tmp_path)
    spool = tmp_path / "spool"
    rep = Reporter(
        app="leetcode-guard", repo="r", spool=spool, monotonic=clock, clock=clock
    )
    root = MagicMock()
    watch_stalls(root, rep, PressureMeter(None), terminals)
    tick = root.after.call_args.args[1]
    terminals.sample()
    path.write_text("tty1\n", encoding="ascii")
    clock.now += 32.8  # 2026-12-23: the night lockdown moved to tty1
    with caplog.at_level(logging.WARNING, logger=_host_stall.__name__):
        tick()
    assert "froze 32700 ms while the PC switched from tty7 to tty1" in caplog.text
    assert not spool.exists()
    terminals.sample()
    clock.now += 2.1  # no switch in this one: the lock's own freeze
    tick()
    (filed,) = (spool / "leetcode-guard.jsonl").read_text().splitlines()
    assert json.loads(filed)["durationMs"] == 2000


def test_the_watching_thread_samples_the_terminal() -> None:
    terminals = MagicMock()
    dog = StallWatchdog(MagicMock(), terminals=terminals)
    dog.start()
    deadline = time.monotonic() + 2
    while not terminals.sample.called and time.monotonic() < deadline:
        time.sleep(0.02)
    dog.stop()
    assert terminals.sample.called
