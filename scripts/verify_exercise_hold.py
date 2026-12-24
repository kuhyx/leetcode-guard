#!/usr/bin/env python3
"""Does the exercise screen hold on a real i3, and does it let go?

Xvfb (with an access cookie, like the real desktop) + i3 + the built
``exercise_hold``, a stand-in page and a stand-in Claude that tries to break
out. Prints one line per check and exits 1 if any failed. Never the live display.

    (cd app && dart build cli -t bin/exercise_hold.dart -o build/hold)
    scripts/verify_exercise_hold.py
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
from typing import Any

APP = Path(__file__).resolve().parent.parent / "app"
HOLD = APP / "build" / "hold" / "bundle" / "bin" / "exercise_hold"
URL = "https://leetcode.com/problems/two-sum/"
WINDOW = "import sys,tkinter as t;r=t.Tk();r.title(sys.argv[1]);r.mainloop()"
CONFIG = """font pango:monospace 8
ipc-socket {socket}
bindsym Mod4+2 workspace 2
bindsym Mod4+Shift+q kill
include {app}/tool/i3-exercise.conf
"""
BREAK_OUT = """#!/bin/bash
export DISPLAY={display} I3SOCK={socket}
{{
  i3-msg 'mode "default"' && echo "OUT: i3"
  i3-msg -s /run/user/$UID/i3/* 'nop' && echo "OUT: live i3"
  xdotool getmouselocation && echo "OUT: display"
  systemctl --user list-units && echo "OUT: systemd"
  pgrep exercise_hold && echo "OUT: processes"
  echo "asked: $1"
}} >{out} 2>/dev/null
exec sleep 600
"""


class Desk:
    """The hidden desktop and the hold running on it."""

    def __init__(self, scratch: Path) -> None:
        """Start X and i3 and write the two stand-ins."""
        self.scratch = scratch
        display = f":{500 + os.getpid() % 400}"
        # Under the runtime dir, where the real i3 keeps its socket too.
        self.socket = Path(os.environ["XDG_RUNTIME_DIR"], f"hold-{os.getpid()}")
        cookie = scratch / "cookie"
        page, claude = scratch / "browser", scratch / "claude"
        self.env = {
            **os.environ,
            "DISPLAY": display,
            "XAUTHORITY": str(cookie),
            "I3SOCK": str(self.socket),
            "EXERCISE_BROWSER": str(page),
            "EXERCISE_CLAUDE": str(claude),
        }
        subprocess.run(
            ["xauth", "add", display, ".", os.urandom(16).hex()],
            env=self.env, check=True, capture_output=True,
        )  # fmt: skip
        page.write_text(
            f"#!/bin/sh\nexec {sys.executable} -c '{WINDOW}' "
            "'1. Two Sum - LeetCode - Helium'\n"
        )
        claude.write_text(
            BREAK_OUT.format(display=display, socket=self.socket, out=scratch / "out")
        )
        for script in (page, claude):
            script.chmod(0o755)
        (scratch / "conf").write_text(CONFIG.format(socket=self.socket, app=APP))
        self.running: list[subprocess.Popen[bytes]] = []
        self.start("Xvfb", display, "-auth", str(cookie), "-screen", "0", "1600x1200x24")
        time.sleep(1)
        self.start("i3", "-c", str(scratch / "conf"))
        time.sleep(1)

    def start(self, *command: str) -> subprocess.Popen[bytes]:
        """Run a program on the hidden desktop."""
        process = subprocess.Popen(
            command, env=self.env, stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )  # fmt: skip
        self.running.append(process)
        return process

    def i3(self, *args: str) -> Any:
        """Ask or tell i3 something."""
        done = subprocess.run(
            ["i3-msg", *args], env=self.env, capture_output=True, text=True, check=False
        )
        return json.loads(done.stdout)

    def keys(self, *keys: str) -> None:
        """Press keys."""
        subprocess.run(["xdotool", "key", *keys], env=self.env, check=True)
        time.sleep(0.4)

    def windows(self) -> dict[str, tuple[str, bool]]:
        """First word of each title: its workspace, and whether it is in fullscreen."""
        found: dict[str, tuple[str, bool]] = {}

        def walk(node: dict[str, Any], space: str, *, full: bool) -> None:
            if node["type"] == "workspace":
                space = node["name"]
            elif space and node["fullscreen_mode"]:
                full = True
            if node.get("window"):
                found[node["name"].split()[0]] = (space, full)
            for child in node["nodes"] + node["floating_nodes"]:
                walk(child, space, full=full)

        walk(self.i3("-t", "get_tree"), "", full=False)
        return found

    def held(self) -> bool:
        """The page and Claude cover the screen and the shortcuts are off."""
        seen = self.windows()
        return (
            self.i3("-t", "get_binding_state")["name"] == "exercise"
            and seen.get("1.") == ("exercise", True)
            and seen.get("Claude") == ("exercise", True)
        )

    def wait_held(self, seconds: float = 12) -> bool:
        """Held within ``seconds``."""
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if self.held():
                return True
            time.sleep(0.2)
        print("  not held:", self.i3("-t", "get_binding_state"), self.windows())
        return False

    def close(self) -> None:
        """End everything."""
        for process in reversed(self.running):
            process.kill()
            process.wait()
        self.socket.unlink(missing_ok=True)


def checks(desk: Desk) -> list[tuple[str, bool]]:
    """Every check in order; each starts from a held screen."""
    ready = subprocess.run([HOLD, "--check"], env=desk.env, check=False).returncode
    hold = desk.start(str(HOLD), "--url", URL)
    seen = [("--check says ready", ready == 0), ("takes the screen", desk.wait_held())]
    time.sleep(2)
    out = (desk.scratch / "out").read_text()
    seen.append(("Claude cannot reach out", out == f"asked: /leetcode {URL}\n"))
    desk.keys("super+2", "super+shift+q", "ctrl+w", "alt+F4")
    seen.append(("shortcuts are dead", desk.held()))
    desk.start(sys.executable, "-c", WINDOW, "stranger")
    time.sleep(2)
    aside = desk.windows()["stranger"] == ("held", False)
    seen.append(("a new window goes aside", aside and desk.held()))
    for what in ("reload", "fullscreen disable", "workspace 7", 'mode "default"'):
        desk.i3(what)
        time.sleep(0.2)
        seen.append((f"back after: {what}", desk.wait_held(3)))
    for title in ("LeetCode", "Claude", "LeetCode"):
        desk.i3(f'[title="{title}"] kill')
        time.sleep(0.5)
        seen.append((f"{title} opens again", desk.wait_held()))
    desk.keys("super+ctrl+shift+Escape")
    seen.append(("the chord does nothing while held", desk.wait_held(3)))
    hold.send_signal(signal.SIGTERM)
    seen.append(("lets go on SIGTERM", hold.wait(5) == 0 and not desk.held()))
    seen.append(("nothing is fullscreen", not any(f for _, f in desk.windows().values())))
    desk.i3('[title="LeetCode"] kill')
    second = desk.start(str(HOLD), "--url", URL)
    seen.append(("takes it again", desk.wait_held()))
    if second.stdin is not None:
        second.stdin.close()
    seen.append(("lets go when the lock dies", second.wait(5) == 0 and not desk.held()))
    desk.i3('[title="LeetCode"] kill')
    third = desk.start(str(HOLD), "--url", URL)
    desk.wait_held()
    third.kill()
    third.wait()
    desk.keys("super+ctrl+shift+Escape")
    free = desk.i3("-t", "get_binding_state")["name"] == "default"
    seen.append(("killed: the chord is the way out", free))
    return seen


def main() -> int:
    """Run the checks on a hidden desktop."""
    with tempfile.TemporaryDirectory() as scratch:
        desk = Desk(Path(scratch))
        try:
            seen = checks(desk)
        finally:
            desk.close()
    for name, passed in seen:
        print("ok  " if passed else "FAIL", name)
    return 0 if all(passed for _, passed in seen) else 1


if __name__ == "__main__":
    sys.exit(main())
