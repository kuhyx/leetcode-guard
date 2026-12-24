#!/usr/bin/env python3
"""Does the real lock take, keep and give back the exercise screen?

A production ``LeetcodeGuard`` with the real ``ScreenHold`` on a hidden i3 (see
``_hold_desk``): Open, "Back to lock", then every way the two can die. Prints one
line per check and exits 1 if any failed; ``--shots DIR`` keeps screenshots.

    (cd app && dart build cli -t bin/exercise_hold.dart -o build/hold)
    scripts/verify_lock_hold.py
"""

from __future__ import annotations

import logging
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time
from types import SimpleNamespace
from typing import TYPE_CHECKING

from Xlib import X, error
from Xlib import display as xdisplay

from leetcode_guard import _glyphs as g, _lock_learn, _lock_open
from leetcode_guard._auth import AuthState
from leetcode_guard._hold import ScreenHold
from leetcode_guard._leetcode import GraphQLResult
from leetcode_guard._lock import LeetcodeGuard
from leetcode_guard._lock_deps import GuardDeps, GuardSeams
from leetcode_guard._lock_phase import demo_phase
from leetcode_guard._pool_resolve import PoolResolution
from leetcode_guard._submissions import ProbeStatus, SolveProbe
from leetcode_guard.tests._e2e_fakes import ordinary_day
from leetcode_guard.tests._hold_desk import URL, Desk

if TYPE_CHECKING:
    from collections.abc import Callable

PLAIN = "PLAIN-BROWSER"


def _guard(workdir: Path) -> LeetcodeGuard:
    """A real production lock that writes only to ``workdir``."""
    pool = PoolResolution(problems=(), source="cache", notes=())
    signed_out = AuthState(cookies=None, note="Not signed in.")
    return LeetcodeGuard(
        demo_mode=False,
        deps=GuardDeps(
            ledger_path=workdir / "ledger.json",
            escape_path=workdir / "escape.json",
            post=lambda _q, _v: GraphQLResult(data={"recentAcSubmissionList": []}),
            username="kuchy",
            auth=signed_out,
            pool=pool,
            probe=SolveProbe(status=ProbeStatus.OK, submissions=(), reason="none"),
            write_ledger=False,
            seams=GuardSeams(
                incident_path=workdir / "incidents.json",
                wait_turn=False,
                hold=ScreenHold(),
                phase=lambda: demo_phase("theory", pool),
            ),
        ),
    )


def _topmost(guard: LeetcodeGuard) -> str:
    """What the user sees of the lock: the strip, the lock itself or nothing."""
    if guard.strip is None:
        return "lock" if guard.lock.recovery.holds_grab() else "none"
    strip = guard.strip.window
    x = strip.winfo_rootx() + strip.winfo_width() // 2
    y = strip.winfo_rooty() + strip.winfo_height() // 2
    connection = xdisplay.Display()
    try:
        root = connection.screen().root
        ours = connection.create_resource_object("window", strip.winfo_id())
        while (parent := ours.query_tree().parent) != root:
            ours = parent
        there = []
        for window in root.query_tree().children:  # bottom to top
            try:
                box = window.get_geometry()
                shown = window.get_attributes().map_state == X.IsViewable
            except (error.BadDrawable, error.BadWindow) as gone:
                logging.warning("closed since the list was made: %s", gone)
                continue
            if (
                shown
                and box.x <= x < box.x + box.width
                and box.y <= y < box.y + box.height
            ):
                there.append(window)
        return "strip" if there[-1] == ours else "none"
    finally:
        connection.close()


def _press_tab(guard: LeetcodeGuard) -> None:
    """The strip's button for the extra tab, if it is on the screen."""
    rows = guard.strip.window.winfo_children() if guard.strip is not None else []
    for button in (widget for row in rows for widget in row.winfo_children()):
        if button.cget("text") == g.OTHER_TAB and button.winfo_ismapped():
            button.invoke()


def _child(workdir: Path) -> int:
    """The lock: obeys one word per line on stdin, answers one line on stdout."""
    logging.basicConfig(level=logging.WARNING, stream=sys.stderr)
    for target, name, value in ordinary_day():
        setattr(target, name, value)
    opened: list[str] = []
    _lock_open.find_opener = _lock_learn.find_tutor = lambda: "/bin/true"
    _lock_open.launch = lambda url: (
        opened.append(url) or SimpleNamespace(ok=True, reason="", command=())
    )
    guard = _guard(workdir)
    while True:
        guard.root.update()
        if not select.select([sys.stdin], [], [], 0.03)[0]:
            continue
        match sys.stdin.readline().strip():
            case "open":
                guard.open_problem(URL)
            case "learn":
                guard.open_learn("/learn/ts/arrays")
            case "poll":
                guard.repaint(guard.deps.probe)
            case "learnt":
                guard.deps.seams.phase = lambda: demo_phase("solve", guard.deps.pool)
                guard.repaint(guard.deps.probe)
            case "tab":
                _press_tab(guard)
            case "back":
                guard.back_to_lock()
            case "":
                return 0
        watch, hold = guard.leash.watch, guard.deps.seams.hold
        process = hold.process if hold is not None else None
        print(
            guard.session().active, _topmost(guard),
            watch.sight.name if watch is not None else "-",
            process.pid if process is not None else 0,
            PLAIN if opened else "-", flush=True,
        )  # fmt: skip


class Lock:
    """The child process on the hidden desktop."""

    def __init__(self, desk: Desk, name: str) -> None:
        """Start it with its own home, lock registry and files."""
        workdir = desk.scratch / name
        (workdir / "run").mkdir(parents=True, mode=0o700)
        env = {
            **desk.env,
            "I3SOCK": "/the/real/desktop",  # what a hidden lock inherits
            "GATELOCK_RUNTIME_DIR": str(workdir / "run"),
        }
        self.log = (desk.scratch / f"{name}.log").open("w", encoding="utf-8")
        self.process = subprocess.Popen(
            [sys.executable, __file__, "--child", str(workdir)],
            env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=self.log, text=True, bufsize=1,
        )  # fmt: skip
        desk.running.append(self.process)

    def ask(self, word: str = "look") -> list[str]:
        """Say one word; the answer is (studying, topmost, sight, hold pid, plain)."""
        assert self.process.stdin is not None
        assert self.process.stdout is not None
        self.process.stdin.write(word + "\n")
        return self.process.stdout.readline().split()


def _until(condition: Callable[[], bool], seconds: float = 6) -> bool:
    """Whether ``condition()`` came true within ``seconds``."""
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if condition():
            return True
        time.sleep(0.2)
    return False


def _front(desk: Desk) -> list[str]:
    """The windows that cover the screen."""
    return sorted(name for name, (_, full) in desk.windows().items() if full)


def _free(desk: Desk) -> bool:
    """I3's shortcuts work again and nothing covers the screen."""
    mode = desk.i3("-t", "get_binding_state")["name"]
    return mode == "default" and not any(full for _, full in desk.windows().values())


def tutor_checks(desk: Desk) -> list[tuple[str, bool]]:
    """The learn button holds the tutor until the module is learnt."""
    tutor = desk.scratch / "tutor"
    tutor.write_text("#!/bin/sh\nexec xterm -class tutor -title Tutor -e sleep 600\n")
    tutor.chmod(0o755)
    desk.env["EXERCISE_TUTOR"] = str(tutor)
    lock = Lock(desk, "third")
    lock.ask("learn")
    held = {"Tutor": ("exercise", True)}
    seen = [("learn holds the tutor", _until(lambda: desk.windows() == held, 12))]
    seen.append(("the tutor is on task", _until(lambda: lock.ask()[2] == "ON_TASK")))
    lock.ask("poll")
    time.sleep(1)
    seen.append(("a poll with cards left changes nothing", desk.windows() == held))
    answer = lock.ask("learnt")
    seen.append(("learnt: the lock is back", answer[:2] == ["False", "lock"]))
    seen.append(("... and i3 is free", _until(lambda: _free(desk))))
    return seen


def checks(desk: Desk, shots: Path | None) -> list[tuple[str, bool]]:
    """Every check in order."""

    def shot(name: str) -> None:
        if shots is not None:
            target = str(shots / f"{name}.png")
            subprocess.run(
                ["import", "-window", "root", target], env=desk.env, check=True
            )

    lock = Lock(desk, "first")
    seen = [("the lock covers the screen", lock.ask()[1] == "lock")]
    lock.ask("open")
    seen.append(("Open holds the page and Claude", desk.wait_held()))
    seen.append(("the strip is above them", _until(lambda: lock.ask()[1] == "strip")))
    seen.append(("the page is on task", _until(lambda: lock.ask()[2] == "ON_TASK")))
    desk.i3('[class="leetcode-coach"] focus')
    seen.append(("Claude is seen as Claude", _until(lambda: lock.ask()[2] == "BESIDE")))
    shot("held")
    lock.ask("tab")
    seen.append(("the strip's button opens the extra tab", _until(lambda: _front(desk) == ["Claude", "Search"])))  # fmt: skip
    seen.append(("... which is not time away", _until(lambda: lock.ask()[2] == "BESIDE")))  # fmt: skip
    shot("tab")
    lock.ask("tab")
    seen.append(("... and LeetCode back", _until(desk.held)))
    lock.ask("back")
    seen.append(("Back to lock frees i3", _until(lambda: _free(desk))))
    answer = lock.ask()
    seen.append(("... and the lock covers it", answer[:2] == ["False", "lock"]))
    shot("back")
    desk.i3('[title="LeetCode"] kill')

    answer = lock.ask("open")
    seen.append(("a second Open holds again", desk.wait_held()))
    os.kill(int(lock.ask()[3]), 9)
    seen.append(
        ("hold killed: the plain browser", _until(lambda: lock.ask()[4] == PLAIN))
    )
    seen.append(("... still study mode, i3 free",
                 lock.ask()[0] == "True" and desk.i3("-t", "get_binding_state")["name"] == "default"))  # fmt: skip
    lock.process.kill()
    lock.process.wait()
    desk.i3('[title="LeetCode"] kill')
    desk.i3('[class="leetcode-coach"] kill')

    second = Lock(desk, "second")
    second.ask("open")
    held = desk.wait_held()
    second.process.kill()
    second.process.wait()
    seen.append(
        ("lock killed: the PC comes back", held and _until(lambda: _free(desk)))
    )
    return seen


def main() -> int:
    """Run the checks on a hidden desktop."""
    if sys.argv[1:2] == ["--child"]:
        return _child(Path(sys.argv[2]))
    shots = Path(sys.argv[2]) if sys.argv[1:2] == ["--shots"] else None
    with tempfile.TemporaryDirectory() as scratch:
        desk = Desk(Path(scratch))
        try:
            seen = checks(desk, shots)
            desk.i3('[title="LeetCode"] kill')
            desk.i3('[class="leetcode-coach"] kill')
            seen += tutor_checks(desk)
        finally:
            desk.close()
            for log in Path(scratch).glob("*.log"):
                print(log.name, log.read_text(encoding="utf-8")[-1500:])
    for name, passed in seen:
        print("ok  " if passed else "FAIL", name)
    return 0 if all(passed for _, passed in seen) else 1


if __name__ == "__main__":
    sys.exit(main())
