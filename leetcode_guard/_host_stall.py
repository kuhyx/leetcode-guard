# Copyright (c) 2026 Krzysztof Rudnicki
"""File a frozen Tk loop as the lock's bug only when the lock caused it.

c890f31a came back a sixth time on 2026-12-20 at 9.8 s. The watchdog's stacks
showed the Tk thread in ordinary calls (a ``configure``, an ``after``). The
whole host was out of memory: ``pressure/memory full avg10=85``, load 74, eight
1 GB test servers in swap, and an unclean reboot a minute later. Nothing the
lock can change makes its loop turn while the kernel has no pages for it.

So the freeze is judged by two memory-stall totals (microseconds), whichever
grew more: the lock's own cgroup ``memory.pressure`` ``some`` (a task of the
lock waited on memory) and the host's ``/proc/pressure/memory`` ``full`` (every
busy task on the host waited, as on 2026-12-20). The own total alone is not
enough: in a capped scope it counted 20-75% of a reclaim freeze when the task
moved between CPUs, and all of it when the task was pinned to one. If either
total covers at least half the freeze, the host's memory froze the loop. That
freeze goes to the journal, not to the board. A freeze the lock causes (CPU or
file I/O on the Tk thread, a blocking X call) has no such wait and is filed as
before. The watching thread takes a sample every 100 ms (:meth:`sample`). The
Tk thread reads the file once, after a freeze over 1 s has already ended. It is
a cgroup file in memory, never the disk.

A freeze during a switch of virtual terminals is journalled too (``_vt_switch``).

The tick is gatelock's ``watch_stalls`` with these judgments added. It has the
same 100 ms tick, the same monotonic lateness and the same ``tk.mainloop`` report.
"""

from __future__ import annotations

from collections import deque
from contextlib import suppress
import logging
from pathlib import Path
import threading
import time
from tkinter import TclError
from typing import TYPE_CHECKING, Final, Protocol

from gatelock.error_report import STALL_TICK_MS

if TYPE_CHECKING:
    from collections.abc import Callable
    import tkinter as tk

    from gatelock.error_report import Reporter

    from leetcode_guard._vt_switch import TerminalWatch

_logger: Final = logging.getLogger(__name__)

OPERATION: Final = "tk.mainloop"
HOST_SHARE: Final = 0.5
"""The share of a freeze spent waiting on memory that makes it the host's."""
HOST_FILE: Final = Path("/proc/pressure/memory")
_KEEP: Final = 600
"""Samples kept: a minute at the watchdog's 100 ms."""


def own_pressure_file(
    proc: Path = Path("/proc"), cgroup_root: Path = Path("/sys/fs/cgroup")
) -> Path | None:
    """This process's cgroup v2 ``memory.pressure``; None without one."""
    try:
        lines = (proc / "self" / "cgroup").read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        _logger.warning("no cgroup for the host-stall check: %s", exc)
        return None
    for line in lines:
        if line.startswith("0::"):
            return cgroup_root / line[3:].lstrip("/") / "memory.pressure"
    return None


def stall_total_us(path: Path, kind: str = "some") -> int | None:
    """The ``<kind> ... total=`` microseconds in ``path``; None without that line.

    Raises ``OSError`` when the file cannot be read.
    """
    text = path.read_text(encoding="utf-8")
    for line in text.splitlines():
        if line.startswith(f"{kind} ") and " total=" in line:
            return int(line.rsplit("total=", 1)[1])
    return None


class StallMeter(Protocol):
    """Sampled by the watching thread, asked by the Tk thread after a freeze."""

    def sample(self) -> None:
        """Remember the total now."""

    def stalled_ms(self, since: float) -> int:
        """Milliseconds of memory wait from ``since`` to now."""


class PressureMeter:
    """One memory-stall total (a PSI file's line), by monotonic time."""

    def __init__(
        self,
        path: Path | None,
        *,
        kind: str = "some",
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        """Read ``path``'s ``kind`` line (None: no memory wait is ever seen)."""
        self._path = path
        self._kind = kind
        self._clock = clock
        self._samples: deque[tuple[float, int]] = deque(maxlen=_KEEP)
        self._lock = threading.Lock()

    def _total(self) -> int | None:
        """The file's total; an unreadable file is warned of once, then dropped."""
        if self._path is None:
            return None
        try:
            return stall_total_us(self._path, self._kind)
        except OSError as exc:
            _logger.warning(
                "no memory pressure in %s for the host-stall check: %s",
                self._path,
                exc,
            )
            self._path = None
            return None

    def sample(self) -> None:
        """Remember the total now (the watching thread, every 100 ms)."""
        total = self._total()
        if total is not None:
            at = self._clock()
            with self._lock:
                self._samples.append((at, total))

    def stalled_ms(self, since: float) -> int:
        """Milliseconds of memory wait from ``since`` to now.

        The start is the newest sample at or before ``since``. Without one it
        is the oldest sample, which can only make the wait look shorter.
        """
        end = self._total()
        with self._lock:
            samples = list(self._samples)
        if end is None or not samples:
            return 0
        start = samples[0][1]
        for at, total in samples:
            if at > since:
                break
            start = total
        return max(0, (end - start) // 1000)


class LargestStall:
    """Several meters; a freeze's memory wait is the largest of theirs."""

    def __init__(self, *meters: PressureMeter) -> None:
        """Sample and ask each of ``meters``."""
        self._meters = meters

    def sample(self) -> None:
        """Sample every meter."""
        for meter in self._meters:
            meter.sample()

    def stalled_ms(self, since: float) -> int:
        """The largest memory wait any meter saw since ``since``."""
        return max((m.stalled_ms(since) for m in self._meters), default=0)


def lock_and_host() -> LargestStall:
    """The lock's own cgroup ``some`` and the host's ``full`` memory stall."""
    return LargestStall(
        PressureMeter(own_pressure_file()), PressureMeter(HOST_FILE, kind="full")
    )


def host_froze(meter: StallMeter, since: float, late_ms: int) -> int | None:
    """The memory wait in ms if the host froze the loop; None if the lock did."""
    waited = meter.stalled_ms(since)
    return waited if waited >= late_ms * HOST_SHARE else None


def watch_stalls(
    root: tk.Misc, reporter: Reporter, meter: StallMeter, terminals: TerminalWatch
) -> None:
    """Report each freeze of ``root``'s loop that the lock caused.

    A freeze that the host's memory or a switch of virtual terminals caused is
    journalled as a WARNING instead.
    """
    last = [reporter.monotonic()]

    def tick() -> None:
        now = reporter.monotonic()
        start, last[0] = last[0], now
        late = round((now - start) * 1000) - STALL_TICK_MS
        if late > reporter.threshold * 1000:
            waited = host_froze(meter, start, late)
            switched = terminals.switched(start)
            if switched is not None:
                _logger.warning(
                    "the Tk loop froze %d ms while the PC switched from %s: the "
                    "X server's wait, not filed as the lock's bug",
                    late,
                    switched,
                )
            elif waited is None:
                stamp = int(reporter.clock() * 1000)
                reporter.slow(OPERATION, late, wait_id=f"stall-{stamp:x}")
            else:
                _logger.warning(
                    "the Tk loop froze %d ms, %d ms of it waiting on memory: the "
                    "host was out of memory, not filed as the lock's bug",
                    late,
                    waited,
                )
        with suppress(TclError):  # the window is gone: the watch ends
            root.after(STALL_TICK_MS, tick)

    root.after(STALL_TICK_MS, tick)
