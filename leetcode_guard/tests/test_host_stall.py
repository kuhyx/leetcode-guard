# Copyright (c) 2026 Krzysztof Rudnicki
"""A freeze the host's memory caused is journalled, not filed (c890f31a)."""

from __future__ import annotations

import json
import logging
import tkinter as tk
from typing import TYPE_CHECKING
from unittest.mock import MagicMock

from gatelock.error_report import STALL_TICK_MS, Reporter

from leetcode_guard import _host_stall
from leetcode_guard._host_stall import (
    LargestStall,
    PressureMeter,
    host_froze,
    lock_and_host,
    own_pressure_file,
    stall_total_us,
    watch_stalls,
)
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


def write_total(path: Path, us: int) -> None:
    """Write a cgroup ``memory.pressure`` with ``some total=us``."""
    path.write_text(
        f"some avg10=0.00 avg60=0.00 avg300=0.00 total={us}\n"
        f"full avg10=0.00 avg60=0.00 avg300=0.00 total={us // 2}\n"
    )


def rig(tmp_path: Path) -> tuple[Path, Clock, PressureMeter, Reporter, MagicMock]:
    """A pressure file, a clock, a meter on both, a reporter and a fake root."""
    path = tmp_path / "memory.pressure"
    write_total(path, 1_000)
    clock = Clock()
    meter = PressureMeter(path, clock=clock)
    rep = Reporter(
        app="leetcode-guard",
        repo="r",
        spool=tmp_path / "spool",
        clock=clock,
        monotonic=clock,
    )
    root = MagicMock()
    return path, clock, meter, rep, root


def spool(tmp_path: Path) -> list[dict[str, object]]:
    """The reports written so far."""
    file = tmp_path / "spool" / "leetcode-guard.jsonl"
    if not file.exists():
        return []
    return [json.loads(line) for line in file.read_text().splitlines()]


def test_own_pressure_file_follows_the_v2_line(tmp_path: Path) -> None:
    (tmp_path / "self").mkdir()
    (tmp_path / "self" / "cgroup").write_text("0::/user.slice/x.service\n")
    found = own_pressure_file(tmp_path, tmp_path / "cg")
    assert found == tmp_path / "cg" / "user.slice" / "x.service" / "memory.pressure"


def test_own_pressure_file_without_v2_or_proc(tmp_path: Path, caplog) -> None:
    (tmp_path / "self").mkdir()
    (tmp_path / "self" / "cgroup").write_text("1:name=systemd:/x\n")
    assert own_pressure_file(tmp_path, tmp_path) is None
    with caplog.at_level(logging.WARNING):
        assert own_pressure_file(tmp_path / "none", tmp_path) is None
    assert "no cgroup" in caplog.text


def test_stall_total_reads_some_and_tolerates_junk(tmp_path: Path) -> None:
    path = tmp_path / "memory.pressure"
    write_total(path, 4_321)
    assert stall_total_us(path) == 4_321
    assert stall_total_us(path, "full") == 2_160
    path.write_text("full avg10=0.00 total=9\n")
    assert stall_total_us(path) is None


def test_an_unreadable_file_is_warned_once_and_dropped(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    meter = PressureMeter(tmp_path / "missing")
    with caplog.at_level(logging.WARNING):
        meter.sample()
        meter.sample()
        assert host_froze(meter, 0.0, 2_000) is None
    assert caplog.text.count("no memory pressure in") == 1


def test_the_real_files_read(caplog: pytest.LogCaptureFixture) -> None:
    """On this host both files read (cgroup v2 and PSI are what run the lock)."""
    meter = lock_and_host()
    with caplog.at_level(logging.WARNING):
        meter.sample()
        assert meter.stalled_ms(0.0) >= 0
    assert "no memory pressure" not in caplog.text


def test_the_largest_meter_judges(tmp_path: Path) -> None:
    """The own total undercounts reclaim (20-75% of it, unpinned); the host's
    ``full`` can cover the rest, so the larger of the two wait counts."""
    own, clock, own_meter, _, _ = rig(tmp_path)
    host = tmp_path / "host"
    write_total(host, 0)
    both = LargestStall(own_meter, PressureMeter(host, kind="full", clock=clock))
    both.sample()
    write_total(own, 1_000 + 500_000)  # own: 500 ms
    write_total(host, 2 * 1_500_000)  # host full: 1500 ms
    assert both.stalled_ms(clock.now) == 1_500
    assert host_froze(both, clock.now, 2_000) == 1_500
    write_total(host, 0)
    assert host_froze(both, clock.now, 2_000) is None  # 500 of 2000
    assert LargestStall().stalled_ms(clock.now) == 0


def test_stalled_ms_starts_at_the_sample_before_the_freeze(tmp_path: Path) -> None:
    path, clock, meter, _, _ = rig(tmp_path)
    assert meter.stalled_ms(clock.now) == 0  # no samples yet
    meter.sample()  # t=100, 1 ms
    clock.now = 101.0
    write_total(path, 501_000)
    meter.sample()  # t=101, 501 ms
    write_total(path, 2_501_000)
    assert meter.stalled_ms(100.5) == 2_500  # from the t=100 sample
    assert meter.stalled_ms(101.0) == 2_000
    assert meter.stalled_ms(50.0) == 2_500  # older than every sample: the oldest


def test_a_meter_without_a_file_never_blames_the_host(tmp_path: Path) -> None:
    meter = PressureMeter(None)
    meter.sample()
    assert host_froze(meter, 0.0, 2_000) is None


def test_host_froze_needs_half_the_freeze(tmp_path: Path) -> None:
    path, clock, meter, _, _ = rig(tmp_path)
    meter.sample()
    write_total(path, 1_000 + 999_000)
    assert host_froze(meter, clock.now, 2_000) is None  # 999 ms of 2000
    write_total(path, 1_000 + 1_000_000)
    assert host_froze(meter, clock.now, 2_000) == 1_000


def test_a_freeze_the_lock_caused_is_filed(tmp_path: Path) -> None:
    _, clock, meter, rep, root = rig(tmp_path)
    watch_stalls(root, rep, meter, TerminalWatch(tmp_path / "none"))
    tick = root.after.call_args.args[1]
    meter.sample()
    clock.now += 0.1
    tick()  # on time
    clock.now += 2.5  # 2.5 s of CPU on the Tk thread: no memory wait
    tick()
    (entry,) = spool(tmp_path)
    assert entry["operation"] == "tk.mainloop"
    assert entry["durationMs"] == 2500 - STALL_TICK_MS


def test_a_freeze_the_host_memory_caused_is_journalled(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    path, clock, meter, rep, root = rig(tmp_path)
    watch_stalls(root, rep, meter, TerminalWatch(tmp_path / "none"))
    tick = root.after.call_args.args[1]
    clock.now += 0.1
    tick()
    meter.sample()
    clock.now += 9.9  # 2026-12-20: 9.8 s late, the lock's tasks waiting on memory
    write_total(path, 1_000 + 8_000_000)
    with caplog.at_level(logging.WARNING, logger=_host_stall.__name__):
        tick()
    assert spool(tmp_path) == []
    assert "froze 9800 ms, 8000 ms of it waiting on memory" in caplog.text


def test_the_watch_ends_with_the_window(tmp_path: Path) -> None:
    _, _, meter, rep, root = rig(tmp_path)
    watch_stalls(root, rep, meter, TerminalWatch(tmp_path / "none"))
    tick = root.after.call_args.args[1]
    root.after.side_effect = tk.TclError("destroyed")
    tick()  # must not raise
    assert root.after.call_count == 2
