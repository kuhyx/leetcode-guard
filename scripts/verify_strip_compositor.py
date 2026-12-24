#!/usr/bin/env python3
"""Does the study strip come back over a new window while picom runs?

Xvfb + i3 + picom, the real strip, a window, an i3 restart, a window. The
restart is what it takes: i3 makes every window frame anew, on top of the strip,
and keeps later ones up there; before it, i3 stacks new windows under the strip.
Prints ``covered`` without the cover watch (the 2026-12-24 bug: True) and with
it (must be False). Exits 1 unless it is exactly that. Never uses the live
display.

    scripts/verify_strip_compositor.py
"""

from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent


def _child(*, watch: bool) -> bool:
    """Build the strip on the current DISPLAY; is it covered 4 s after a window?"""
    import tkinter as tk

    from Xlib import X, display, error

    sys.path.insert(0, str(ROOT))
    from gatelock import LockConfig, OutputRect

    from leetcode_guard import _strip_cover
    from leetcode_guard._study_strip import build_strip
    from leetcode_guard._study_strip_text import StripText

    if not watch:
        _strip_cover.CoverWatch.start = lambda _self: False
    root = tk.Tk()
    root.withdraw()
    text = StripText(needed=3, earned=1)
    rect = OutputRect(0, 0, 1600, 1200)
    strip = build_strip(root, LockConfig(), text, rect=rect, on_back=lambda: None)
    strip.schedule(lambda: text)
    opened: list[subprocess.Popen[bytes]] = []
    command = [sys.executable, "-m", "tkinter"]

    def open_window() -> None:
        opened.append(subprocess.Popen(command))

    root.after(300, open_window)
    root.after(2500, lambda: subprocess.run(["i3-msg", "restart"], check=True))
    root.after(4500, open_window)
    root.after(8500, root.quit)
    root.mainloop()
    x = display.Display()
    window = x.create_resource_object("window", strip.window.winfo_id())
    covered = _strip_cover.is_covered(x.screen().root, window, X, error.XError)
    for process in opened:
        process.terminate()
    return covered


def _run(name: str, number: int) -> bool:
    """One X stack, one child; whether the strip ended up covered."""
    env = {**os.environ, "DISPLAY": f":{number}"}
    quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL}
    with tempfile.TemporaryDirectory() as scratch:
        config = Path(scratch, "i3.conf")
        socket = Path(scratch, "i3.sock")  # not the live i3's, which is in I3SOCK
        env["I3SOCK"] = str(socket)
        config.write_text(f"font pango:monospace 8\nipc-socket {socket}\n")
        stack = []
        try:
            for command in (
                ["Xvfb", f":{number}", "-screen", "0", "1600x1200x24"],
                ["i3", "-c", str(config)],
                ["picom", "--config", "/dev/null", "--backend", "xrender"],
            ):
                stack.append(subprocess.Popen(command, env=env, **quiet))
                time.sleep(1.5)
            if any(process.poll() is not None for process in stack):
                sys.exit("the X stack did not start")
            done = subprocess.run(
                [sys.executable, __file__, name],
                env=env, capture_output=True, text=True, check=True, timeout=45,
            )  # fmt: skip
        finally:
            for process in reversed(stack):
                process.terminate()
    return done.stdout.split()[-1] == "True"


def main() -> int:
    """Run both cases and compare."""
    if len(sys.argv) > 1:
        print(_child(watch=sys.argv[1] == "watch"))
        return 0
    base = 100 + os.getpid() % 400
    before, after = _run("bare", base), _run("watch", base + 1)
    print(f"covered: without the watch={before}, with it={after}")
    return 0 if before and not after else 1


if __name__ == "__main__":
    sys.exit(main())
