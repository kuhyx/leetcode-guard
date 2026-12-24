#!/usr/bin/env python3
"""Does the exercise screen hold on a real i3, and does it let go?

Xvfb (with an access cookie, like the real desktop) + i3 + the built
``exercise_hold``, a stand-in page and a stand-in Claude that tries to break
out. Prints one line per check and exits 1 if any failed. Never the live display.

    (cd app && dart build cli -t bin/exercise_hold.dart -o build/hold)
    scripts/verify_exercise_hold.py
"""

from __future__ import annotations

from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
from typing import Any

from leetcode_guard.tests._hold_desk import HOLD, URL, WINDOW, Desk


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
    seen += tab_checks(desk)
    desk.keys("super+ctrl+shift+Escape")
    seen.append(("the chord does nothing while held", desk.wait_held(3)))
    hold.send_signal(signal.SIGTERM)
    seen.append(("lets go on SIGTERM", hold.wait(5) == 0 and not desk.held()))
    seen.append(
        ("nothing is fullscreen", not any(f for _, f in desk.windows().values()))
    )
    desk.i3('[title="LeetCode"] kill')
    second = desk.start(str(HOLD), "--url", URL)
    seen.append(("takes it again", desk.wait_held()))
    desk.keys("ctrl+t")
    time.sleep(3)
    behind = desk.windows().get("1.") == ("held", False)
    if second.stdin is not None:
        second.stdin.close()
    seen.append(("lets go when the lock dies", second.wait(5) == 0 and not desk.held()))
    time.sleep(1)
    now = desk.windows()
    back = behind and now["1."] == ("exercise", False) and "Search" not in now
    seen.append(("... the page is in sight again, the extra tab is gone", back))
    desk.i3('[title="LeetCode"] kill')
    third = desk.start(str(HOLD), "--url", URL)
    desk.wait_held()
    third.kill()
    third.wait()
    desk.keys("super+ctrl+shift+Escape")
    free = desk.i3("-t", "get_binding_state")["name"] == "default"
    seen.append(("killed: the chord is the way out", free))
    return seen


def tutor_checks(desk: Desk) -> list[tuple[str, bool]]:
    """``--tutor``: a tutor that is already open takes the route.

    The stand-in's first window closes itself after a second, as the real one
    does then; every later one stays.
    """
    tutor, count = desk.scratch / "tutor", desk.scratch / "started"
    tutor.write_text(
        f"#!/bin/sh\necho $2 >>{count}\n[ $(wc -l <{count}) = 1 ] && s=1 || s=600\n"
        "exec xterm -class tutor -title New -e sleep $s\n"
    )
    tutor.chmod(0o755)
    desk.env["EXERCISE_TUTOR"] = str(tutor)
    desk.i3("workspace 1")
    desk.start("xterm", "-class", "tutor", "-title", "Old", "-e", "sleep", "600")
    time.sleep(1)
    hold = desk.start(str(HOLD), "--tutor", "/learn/ts/arrays")
    time.sleep(4)
    routes = count.read_text().split()
    held = {"Old": ("exercise", True)}
    seen = [("the open tutor takes the screen", _tutor(desk) == held)]
    seen.append(("... and got the route once", routes == ["/learn/ts/arrays"]))
    desk.keys("super+2", "super+shift+q", "ctrl+w", "alt+F4")
    seen.append(("... and shortcuts are dead", _tutor(desk) == held))
    desk.i3('[title="Old"] kill')
    time.sleep(3)
    seen.append(
        ("a closed tutor opens again", _tutor(desk) == {"New": ("exercise", True)})
    )
    if hold.stdin is not None:
        hold.stdin.close()
    free = hold.wait(5) == 0 and _tutor(desk) == {"New": ("exercise", False)}
    seen.append(("the lock dies: the tutor stays, the PC is free", free))
    return seen


def tab_checks(desk: Desk) -> list[tuple[str, bool]]:
    """Ctrl+T turns between LeetCode and the extra tab, left of Claude."""
    seen = [("the page is left of Claude", _left(desk) == "1.")]
    for front, back in (("Search", "1."), ("1.", "Search"), ("Search", "1.")):
        desk.keys("ctrl+t")
        time.sleep(3)
        now = desk.windows()
        passed = (
            [now.get(name) for name in (front, "Claude", back)]
            == [("exercise", True), ("exercise", True), ("held", False)]
        ) and _left(desk) == front
        seen.append((f"Ctrl+T: {front} in front", passed))
        if not passed:
            print("  not turned:", now, _left(desk))
    desk.i3('[title="Search"] kill')
    time.sleep(1)
    back_again = desk.wait_held(3) and _left(desk) == "1."
    return [*seen, ("the extra tab is closed: LeetCode is back", back_again)]


def _left(desk: Desk) -> str:
    """First word of the title at the left edge of the held screen."""
    found: list[tuple[int, str]] = []

    def walk(node: dict[str, Any], *, held: bool) -> None:
        held = held or (node["type"], node["name"]) == ("workspace", "exercise")
        if held and node.get("window"):
            found.append((node["rect"]["x"], node["name"].split()[0]))
        for child in node["nodes"]:
            walk(child, held=held)

    walk(desk.i3("-t", "get_tree"), held=False)
    return min(found)[1]


def _tutor(desk: Desk) -> dict[str, tuple[str, bool]]:
    """Where the tutor windows are."""
    found = desk.windows()
    return {name: found[name] for name in ("Old", "New") if name in found}


def main() -> int:
    """Run the checks on a hidden desktop."""
    with tempfile.TemporaryDirectory() as scratch:
        desk = Desk(Path(scratch))
        try:
            seen = [*checks(desk), *tutor_checks(desk)]
        finally:
            desk.close()
    for name, passed in seen:
        print("ok  " if passed else "FAIL", name)
    return 0 if all(passed for _, passed in seen) else 1


if __name__ == "__main__":
    sys.exit(main())
