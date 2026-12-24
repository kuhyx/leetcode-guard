#!/usr/bin/env python3
"""Freeze the X server under the study strip and time the Tk loop.

``perf.slow: slow wait: tk.mainloop`` (c890f31a) came back a fifth time on
2026-12-14 (1913 ms) with every Python thread idle, the host idle and the Tk
thread in ``mainloop``: nothing of ours was running; Tk was waiting on the X
server. The study strip's one-second tick used to ``lift()`` (a round trip) and
reconfigure its title (a redraw) every second, so one X stall of 1-2 s stalled
the loop for the whole of it. A bare Tk root does not stall.

This starts Xvfb + i3, builds the real strip, freezes Xvfb (SIGSTOP) for
``--freeze`` seconds three times and prints ``max_wait_s`` (gatelock's stall
watch measure: how late a 100 ms ``after`` tick fires). Exits 1 at ``--budget``.
i3 runs the user's own config minus ``exec``/``bar`` (no session autostart): an
empty config does not reproduce the stall (old strip: 0.008 s there, 1.2 s here).

    scripts/verify_strip_xstall.py [--freeze 1.9] [--budget 1.0]
"""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parent.parent
TICK_S = 0.1
FREEZES = 3


def _child(x_pid: int, freeze: float) -> float:
    """Run the strip on the current DISPLAY; return the worst tick lateness (s)."""
    import tkinter as tk

    sys.path.insert(0, str(ROOT))
    from gatelock import LockConfig, OutputRect

    from leetcode_guard._study_strip import build_strip
    from leetcode_guard._study_strip_text import StripText

    root = tk.Tk()
    root.geometry("600x400+0+0")
    text = StripText(needed=3, earned=1)
    strip = build_strip(
        root,
        LockConfig(),
        text,
        rect=OutputRect(0, 0, 1600, 1200),
        on_back=lambda: None,
    )
    strip.schedule(lambda: text)
    state = {"last": time.monotonic(), "worst": 0.0}

    def tick() -> None:
        now = time.monotonic()
        state["worst"] = max(state["worst"], now - state["last"] - TICK_S)
        state["last"] = now
        root.after(int(TICK_S * 1000), tick)

    def freezer() -> None:
        for _ in range(FREEZES):
            time.sleep(2.3)
            os.kill(x_pid, signal.SIGSTOP)
            time.sleep(freeze)
            os.kill(x_pid, signal.SIGCONT)
        time.sleep(2.3)
        root.after(0, root.quit)

    root.after(int(TICK_S * 1000), tick)
    threading.Thread(target=freezer, daemon=True).start()
    root.mainloop()
    return state["worst"]


def _wm_config() -> str:
    """The user's i3 config without autostart (``exec``) or ``bar`` blocks."""
    source = Path.home() / ".config/i3/config"
    if not source.is_file():
        return "font pango:monospace 8\n"
    kept: list[str] = []
    depth = 0
    for line in source.read_text().splitlines():
        bare = line.strip()
        if depth or re.match(r"bar\b", bare):
            depth += bare.count("{") - bare.count("}")
        elif not re.match(r"exec(_always)?\b", bare):
            kept.append(line)
    return "\n".join(kept) + "\n"


def main() -> int:
    """Start the X stack, run the child, report."""
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--freeze", type=float, default=1.9)
    parser.add_argument("--budget", type=float, default=1.0)
    parser.add_argument("--child", type=int, default=0, help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.child:
        print(f"{_child(args.child, args.freeze):.3f}")
        return 0
    display = f":{90 + os.getpid() % 9}"
    with tempfile.TemporaryDirectory() as scratch:
        config = Path(scratch, "i3.conf")
        config.write_text(_wm_config())
        xvfb = subprocess.Popen(
            ["Xvfb", display, "-screen", "0", "1600x1200x24"],
            stderr=subprocess.DEVNULL,
        )
        env = {**os.environ, "DISPLAY": display}
        env.pop("I3SOCK", None)  # the live i3's socket: a second i3 refuses to start
        time.sleep(1)
        wm = subprocess.Popen(
            ["i3", "-c", str(config)], env=env, stdout=subprocess.DEVNULL
        )
        time.sleep(2)
        try:
            done = subprocess.run(
                [
                    sys.executable,
                    __file__,
                    "--child",
                    str(xvfb.pid),
                    "--freeze",
                    str(args.freeze),
                ],
                env=env,
                capture_output=True,
                text=True,
                check=False,
                timeout=45,
            )
        finally:
            wm.terminate()
            xvfb.terminate()
    worst = float(done.stdout.strip().splitlines()[-1])
    print(f"freeze_s={args.freeze} x{FREEZES} max_wait_s={worst:.3f}")
    return 1 if worst >= args.budget else 0


if __name__ == "__main__":
    sys.exit(main())
