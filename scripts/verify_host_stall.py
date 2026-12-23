#!/usr/bin/env python3
# Copyright (c) 2026 Krzysztof Rudnicki
r"""Freeze a real Tk loop three ways; only the lock's own freeze reaches the spool.

c890f31a (2026-12-20, 9.8 s): the host ran out of memory and the lock's Tk
thread waited on page reclaim. Run in a memory-capped scope under Xvfb::

    xvfb-run -a systemd-run --user --scope -q -p MemoryHigh=48M \\
        -p MemoryMax=200M -p MemorySwapMax=0 \\
        python3 scripts/verify_host_stall.py

Freeze 1 touches 4 MB chunks on the Tk thread for 1.5 s, holding the scope
``OVER_MB`` past its ``memory.high``, so the kernel's throttle puts the thread
to sleep (``__mem_cgroup_handle_over_high``, no swap to escape to). The
throttle has no end of its own (a run sat in it for 2 minutes), so a ``sh``
started before the hog lifts the scope's ``memory.high`` after ``FREEZE_S``,
which ends it. A thread cannot: the throttled Tk thread holds the GIL. Freeze 2
spins the CPU for 2 s. Freeze 3 does the same while the PC switches from tty7
to tty1 (a stand-in for the kernel's file; 2026-12-23, 32.7 s). Exits 0 when the
memory freeze lasted >= 1 s and the spool holds freeze 2 only.

The process pins itself to one CPU. PSI weighs each CPU's stall by how busy
that CPU was, so a task that migrates while it is throttled is undercounted in
its own cgroup (20-75% of the freeze, measured). Pinned, the count matches the
freeze. Production also reads the host's ``full`` total, which the 2026-12-20
outage drove to 85%.
"""

from __future__ import annotations

from collections import deque
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import tkinter as tk

from gatelock.error_report import Reporter

from leetcode_guard import _vt_switch
from leetcode_guard._host_stall import own_pressure_file
from leetcode_guard._stall_watchdog import watching

FREEZE_S = 1.5
CHUNK = 4 << 20
OVER_MB = 6
"""How far past ``memory.high`` the hog holds the scope."""
CPU_S = 2.0
FILED_MS = range(1800, 2601)
"""The CPU freeze as filed: 2 s, less the 100 ms tick, plus scheduling slack."""


def say(line: str) -> None:
    """One result line on stdout (``print`` is lint-banned, T201)."""
    sys.stdout.write(line + "\n")
    sys.stdout.flush()


def scope() -> Path:
    """This process's cgroup directory, which must have a ``memory.high``."""
    pressure = own_pressure_file()
    if pressure is None:
        sys.exit("no cgroup v2: run in a systemd-run scope")
    if (pressure.parent / "memory.high").read_text().strip() == "max":
        sys.exit("no memory.high: run with -p MemoryHigh=48M")
    return pressure.parent


def ring_chunks(cg: Path) -> int:
    """Chunks that hold the scope ``OVER_MB`` past its ``memory.high``."""
    high = int((cg / "memory.high").read_text())
    room = high - int((cg / "memory.current").read_text())
    return max(1, room // CHUNK + 1 + (OVER_MB << 20) // CHUNK)


def main() -> int:
    """Run the three freezes and judge the spool."""
    os.sched_setaffinity(0, {min(os.sched_getaffinity(0))})
    spool = Path(tempfile.mkdtemp()) / "spool"
    rep = Reporter(app="leetcode-guard", repo="r", spool=spool)
    active = spool.parent / "active"
    active.write_text("tty7\n", encoding="ascii")
    _vt_switch.ACTIVE_VT = active
    root = tk.Tk()
    cg = scope()
    hog: deque[bytearray] = deque(maxlen=ring_chunks(cg))
    hog_s = [0.0]

    def memory_freeze() -> None:
        lift = subprocess.Popen(
            ["/bin/sh", "-c", f'sleep {FREEZE_S}; echo max > "$0"', cg / "memory.high"]
        )
        start = time.monotonic()
        chunks = 0
        while time.monotonic() - start < FREEZE_S:
            blob = bytearray(CHUNK)
            for i in range(0, CHUNK, 4096):
                blob[i] = 1
            hog.append(blob)
            chunks += 1
        hog_s[0] = time.monotonic() - start
        lift.wait(timeout=30)
        say(f"memory freeze {hog_s[0]:.1f} s, {chunks} x 4 MB, ring {hog.maxlen}")
        hog.clear()

    def cpu_freeze() -> None:
        end = time.monotonic() + CPU_S
        while time.monotonic() < end:
            pass
        say(f"cpu freeze {CPU_S} s")

    def switch_freeze() -> None:
        active.write_text("tty1\n", encoding="ascii")
        cpu_freeze()

    with watching(root, rep):
        root.after(500, memory_freeze)
        root.after(500 + 3000, cpu_freeze)
        root.after(500 + 6000, switch_freeze)
        root.after(500 + 9000, root.destroy)
        root.mainloop()
    file = spool / "leetcode-guard.jsonl"
    lines = file.read_text().splitlines() if file.exists() else []
    waits = [json.loads(x)["durationMs"] for x in lines]
    say(f"filed waits (ms): {waits}")
    ok = hog_s[0] >= 1 and len(waits) == 1 and waits[0] in FILED_MS
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
