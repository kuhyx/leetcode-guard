#!/usr/bin/env python3
"""Does a real i3 tell the leash when the exercise is left?

Xvfb + i3, one window titled like a LeetCode page: focused, then with a second
window in front, then with every window closed. Prints what ``FocusWatch`` saw
and exits 1 unless it is exactly on task, away, away. Never the live display.

    scripts/verify_study_leash.py
"""

from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent
WINDOW = "import sys,tkinter as t;r=t.Tk();r.title(sys.argv[1]);r.mainloop()"
EXPECTED = ["ON_TASK", "AWAY", "AWAY"]


def _child() -> list[str]:
    """Drive the windows on the current DISPLAY."""
    sys.path.insert(0, str(ROOT))
    from leetcode_guard._focus_sight import FocusWatch

    watch, seen, opened = FocusWatch(lambda: False), [], []
    watch.start()
    for title in ("Print in Order - LeetCode - Helium", "a terminal"):
        opened.append(subprocess.Popen([sys.executable, "-c", WINDOW, title]))
        time.sleep(3.5)
        seen.append(watch.sight.name)
    for process in opened:
        process.kill()
    time.sleep(2.5)
    seen.append(watch.sight.name)
    return seen


def main() -> int:
    """Start the X stack, run the child in it, compare."""
    if len(sys.argv) > 1:
        print(" ".join(_child()))
        return 0
    number = 500 + os.getpid() % 400
    env = {**os.environ, "DISPLAY": f":{number}"}
    quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL}
    with tempfile.TemporaryDirectory() as scratch:
        config, socket = Path(scratch, "i3.conf"), Path(scratch, "i3.sock")
        env["I3SOCK"] = str(socket)
        config.write_text(f"font pango:monospace 8\nipc-socket {socket}\n")
        stack = []
        try:
            for command in (
                ["Xvfb", f":{number}", "-screen", "0", "1600x1200x24"],
                ["i3", "-c", str(config)],
            ):
                stack.append(subprocess.Popen(command, env=env, **quiet))
                time.sleep(1.5)
            done = subprocess.run(
                [sys.executable, __file__, "child"],
                env=env, capture_output=True, text=True, check=True, timeout=45,
            )  # fmt: skip
        finally:
            for process in reversed(stack):
                process.terminate()
    seen = done.stdout.split()
    print(f"saw {seen}, expected {EXPECTED}")
    return 0 if seen == EXPECTED else 1


if __name__ == "__main__":
    sys.exit(main())
