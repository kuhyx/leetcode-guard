"""Say *why* the Tk loop froze, while it is frozen.

gatelock's stall watch reports ``perf.slow: slow wait: tk.mainloop`` only after
the loop wakes up, with a duration and nothing else; c890f31a came back three
times because the board never named the cause (watch armed too early, swap-in,
and finally a poll handler doing ~100 ms of CPU on the Tk thread). This watches
from a second thread: when the Tk thread has not run its heartbeat for
:data:`THRESHOLD_S`, it writes one journal WARNING with the Tk thread's current
stack, ``/proc/pressure/*`` and the load average. A recurrence then names its
own cause. Nothing here touches Tk from the watching thread.
"""

from __future__ import annotations

import contextlib
import faulthandler
import logging
from pathlib import Path
import tempfile
import threading
import time
from typing import TYPE_CHECKING, Final

from gatelock.error_report import watch_stalls

if TYPE_CHECKING:
    from collections.abc import Callable, Iterator
    import tkinter as tk

    from gatelock.error_report import Reporter

_logger: Final = logging.getLogger(__name__)

THRESHOLD_S: Final = 0.5
"""A heartbeat this late is a stall worth a stack; the board's own bar is 1 s."""
BEAT_MS: Final = 100
_PRESSURE: Final = ("cpu", "io", "memory")


def system_lines(proc: Path = Path("/proc")) -> str:
    """PSI (cpu, io, memory) and the load average, one line each; never raises."""
    lines: list[str] = []
    for name in _PRESSURE:
        with contextlib.suppress(OSError):
            text = (proc / "pressure" / name).read_text(encoding="utf-8")
            lines.append(f"pressure/{name}: " + " | ".join(text.strip().splitlines()))
    with contextlib.suppress(OSError):
        lines.append(
            "loadavg: " + (proc / "loadavg").read_text(encoding="utf-8").strip()
        )
    return "\n".join(lines)


def _all_stacks() -> str:
    """Every thread's current stack, via the public ``faulthandler`` dump."""
    with tempfile.TemporaryFile("w+", encoding="utf-8") as sink:
        faulthandler.dump_traceback(sink, all_threads=True)
        sink.seek(0)
        return sink.read()


class StallWatchdog:
    """Heartbeat on the Tk thread, judged from a watching thread."""

    def __init__(
        self,
        root: tk.Misc,
        *,
        clock: Callable[[], float] = time.monotonic,
        report: Callable[[str], None] | None = None,
        proc: Path = Path("/proc"),
    ) -> None:
        """Watch ``root``; call :meth:`start` from the Tk thread."""
        self._root = root
        self._clock = clock
        self._report = report if report is not None else self._log
        self._proc = proc
        self._beat = clock()
        self._reported_for = -1.0
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None

    @staticmethod
    def _log(text: str) -> None:
        _logger.warning("%s", text)

    def start(self) -> None:
        """Begin beating (Tk thread only) and start the watching thread."""
        self._beat = self._clock()
        self._root.after(BEAT_MS, self._heartbeat)
        self._thread = threading.Thread(
            target=self._watch, name="tk-stall-watchdog", daemon=True
        )
        self._thread.start()

    def stop(self) -> None:
        """End the watching thread. Idempotent."""
        self._stop.set()

    def _heartbeat(self) -> None:
        """On the Tk thread: prove the loop is turning."""
        self._beat = self._clock()
        if not self._stop.is_set():
            with contextlib.suppress(Exception):  # the window is gone: beat ends
                self._root.after(BEAT_MS, self._heartbeat)

    def _watch(self) -> None:
        while not self._stop.wait(THRESHOLD_S / 5):
            self.check()

    def check(self) -> bool:
        """Report once per stall if the heartbeat is overdue; whether it did."""
        beat = self._beat
        late = self._clock() - beat - BEAT_MS / 1000
        if late < THRESHOLD_S or beat == self._reported_for:
            return False
        self._reported_for = beat
        stack = _all_stacks()
        self._report(
            f"the Tk loop has not run for {late * 1000:.0f} ms; every thread's "
            "stack now (the Tk thread is MainThread):\n"
            f"{stack}{system_lines(self._proc)}"
        )
        return True


@contextlib.contextmanager
def watching(root: tk.Misc, reporter: Reporter | None) -> Iterator[None]:
    """Both stall watches for the lifetime of the Tk loop.

    gatelock's reports the freeze to the board once it is over (only with a
    ``reporter``, which the CLI installs); the watchdog writes its stack and
    the system pressure to the journal while it lasts.
    """
    if reporter is not None:
        watch_stalls(root, reporter)
    dog = StallWatchdog(root)
    dog.start()
    try:
        yield
    finally:
        dog.stop()
