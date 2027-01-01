"""A hidden desktop with a real i3, for the checks of the exercise screen.

Only tutor's ``scripts/e2e_gate_hold.py`` uses it, until tutor is Dart too; the
checks of this repo have ``app/tool/src/hidden_desk.dart``. Xvfb with an access
cookie, like the real desktop, a stand-in page, and a stand-in Claude that tries
to break out.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import sys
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
  echo "asked: ${{@: -1}}"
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
        search = scratch / "search"
        self.env = {
            **os.environ,
            "DISPLAY": display,
            "XAUTHORITY": str(cookie),
            "I3SOCK": str(self.socket),
            "EXERCISE_BROWSER": str(page),
            "EXERCISE_CLAUDE": str(claude),
            "EXERCISE_SEARCH": str(search),
            "XDG_STATE_HOME": str(scratch / "state"),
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
        search.write_text(
            "#!/bin/sh\nexec xterm -class leetcode-search -title Search -e sleep 600\n"
        )
        for script in (page, claude, search):
            script.chmod(0o755)
        (scratch / "conf").write_text(CONFIG.format(socket=self.socket, app=APP))
        self.running: list[subprocess.Popen[Any]] = []
        self.start(
            "Xvfb", display, "-auth", str(cookie), "-screen", "0", "1600x1200x24"
        )
        self._answers("xdotool", "getmouselocation")
        self.start("i3", "-c", str(scratch / "conf"))
        self._answers("i3-msg", "-t", "get_version")

    def _answers(self, *question: str) -> None:
        """Wait for X or i3 to be up: on a busy PC that takes longer than 1 s."""
        end = time.monotonic() + 20
        while subprocess.run(
            question, env=self.env, capture_output=True, check=False
        ).returncode:
            if time.monotonic() > end:
                self.close()
                message = f"the hidden desktop did not start: {question[0]}"
                raise TimeoutError(message)
            time.sleep(0.1)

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
        for process in reversed(self.running[1:]):
            process.kill()
            process.wait()
        self.running[0].terminate()  # killed, X would leave its lock file
        self.running[0].wait()
        self.socket.unlink(missing_ok=True)
