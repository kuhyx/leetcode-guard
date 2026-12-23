# Copyright (c) 2026 Krzysztof Rudnicki
"""Whether the PC switched virtual terminals while the Tk loop was frozen.

X answers no window until the graphics driver has switched, and the lock is not
on the monitor meanwhile. On 2026-12-23 the night lockdown moved to tty1 and
nouveau took 32.7 s over it (diet-guard-gate:c890f31a21). gatelock 0.18.2 logs
such a freeze instead of filing it; ``_host_stall`` has its own tick, so the
same judgment is made here.

The watching thread samples the terminal every 100 ms, because the Tk thread
does no file I/O per tick. The Tk thread reads it once, after a freeze over 1 s
has ended. It is a sysfs file in memory, never the disk.
"""

from __future__ import annotations

from collections import deque
from itertools import groupby
import logging
import threading
import time
from typing import TYPE_CHECKING, Final

from gatelock.error_report import ACTIVE_VT

if TYPE_CHECKING:
    from collections.abc import Callable
    from pathlib import Path

_logger: Final = logging.getLogger(__name__)
_KEEP: Final = 600
"""Samples kept: a minute at the watchdog's 100 ms."""


class TerminalWatch:
    """The virtual terminal on the monitor, by monotonic time."""

    def __init__(
        self,
        path: Path | None = None,
        *,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        """Read ``path``, by default the kernel's active terminal."""
        self._path: Path | None = ACTIVE_VT if path is None else path
        self._clock = clock
        self._samples: deque[tuple[float, str]] = deque(maxlen=_KEEP)
        self._lock = threading.Lock()

    def _shown(self) -> str | None:
        """The terminal now; an unreadable file is warned of once, then dropped."""
        if self._path is None:
            return None
        try:
            return self._path.read_text(encoding="ascii").strip()
        except (OSError, ValueError) as exc:
            _logger.warning("no active terminal in %s: %s", self._path, exc)
            self._path = None
            return None

    def sample(self) -> None:
        """Remember the terminal now (the watching thread, every 100 ms)."""
        shown = self._shown()
        if shown is not None:
            at = self._clock()
            with self._lock:
                self._samples.append((at, shown))

    def switched(self, since: float) -> str | None:
        """``"tty7 to tty1"`` if the terminal changed after ``since``, else None.

        The start is the newest sample at or before ``since``, or the oldest one.
        """
        now = self._shown()
        with self._lock:
            samples = list(self._samples)
        if now is None or not samples:
            return None
        before = [shown for at, shown in samples if at <= since][-1:]
        after = [shown for at, shown in samples if at > since]
        path = [shown for shown, _ in groupby([*before, *after, now])]
        return " to ".join(path) if len(path) > 1 else None
