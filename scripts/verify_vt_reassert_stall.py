"""Prove the VT re-assert no longer blocks the Tk thread (c890f31a, tk.mainloop).

Run under Xvfb, never on a real display::

    xvfb-run -a python3 scripts/verify_vt_reassert_stall.py

A fake ``setxkbmap`` that takes 1.9 s to load a keymap (what kuhy's Xorg does:
an EDID re-read per load) is put first on PATH, then gatelock's real
``RecoveryLoop._reassert_vt`` runs on the Tk thread while a 50 ms heartbeat
measures how late Tk gets. Without the guard the heartbeat is ~1.9 s late; with
``_vt_guard.install()`` it is not. Exits 1 unless the guarded run stays <1 s.
"""

from __future__ import annotations

import os
from pathlib import Path
import stat
import sys
import tempfile
import time
import tkinter as tk
from types import SimpleNamespace

import gatelock._recovery as recovery

from leetcode_guard import _vt_guard

DELAY_S = 1.9
LIMIT_S = 1.0
BEAT_MS = 50


def _fake_setxkbmap(directory: Path) -> None:
    script = directory / "setxkbmap"
    script.write_text(
        '#!/bin/sh\n[ "$1" = "-query" ] && { echo "options: srvrkeys:none"; exit 0; }\n'
        f"sleep {DELAY_S}\n"
    )
    script.chmod(script.stat().st_mode | stat.S_IXUSR)


def _worst_beat(*, ticks: int) -> float:
    """Longest heartbeat lateness while one re-assert runs on the Tk thread."""
    root = tk.Tk()
    stub = SimpleNamespace(
        _ticks=ticks,
        _parts=SimpleNamespace(
            config=SimpleNamespace(resolved_disable_vt=lambda: True)
        ),
    )
    worst = 0.0
    last = time.monotonic()
    end = last + DELAY_S + 0.8

    def beat() -> None:
        nonlocal worst, last
        now = time.monotonic()
        worst = max(worst, now - last - BEAT_MS / 1000)
        last = now
        if now < end:
            root.after(BEAT_MS, beat)
        else:
            root.quit()

    root.after(BEAT_MS, beat)
    root.after(200, lambda: recovery.RecoveryLoop._reassert_vt(stub))
    root.mainloop()
    time.sleep(DELAY_S)  # let a worker finish before the next run
    root.destroy()
    return worst


def main() -> int:
    """Measure unguarded then guarded; return 1 when the guarded run stalls."""
    with tempfile.TemporaryDirectory() as tmp:
        _fake_setxkbmap(Path(tmp))
        os.environ["PATH"] = f"{tmp}:{os.environ['PATH']}"
        tick = recovery._VT_REASSERT_EVERY
        before = _worst_beat(ticks=tick)
        _vt_guard.install()
        after = _worst_beat(ticks=tick)
    print(f"max Tk lateness: unguarded {before:.3f} s, guarded {after:.3f} s")
    if before < LIMIT_S:
        print("FAIL: the unguarded run did not reproduce the stall")
        return 1
    if after >= LIMIT_S:
        print(f"FAIL: guarded run still stalls Tk for {after:.3f} s")
        return 1
    print("OK: the re-assert no longer blocks the Tk thread")
    return 0


if __name__ == "__main__":
    sys.exit(main())
