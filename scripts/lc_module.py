#!/usr/bin/env python3
r"""Build tutor modules for LeetCode tasks the unit's module did not teach.

kuhy, 2026-12-20: LC 225/232/20 "require a separate module in tutor ... I
don't get them at all just from finishing the stack-queue module", then "make
it into an action I can repeat". The /lc-module skill writes each module's
title and summary and picks its pages; this script does the rest:

1. backs up the tutor subject, inserts the modules after ``--after``
   (``requires`` it, same depth) and pins each to its pages (``pinned.json``);
2. maps them in the unit's ``tutor.modules`` (``curriculum.json``), so the
   unit is back in THEORY until the tutor marks them done;
3. stops the lock (timer + service) while the tutor drafts the cards, and
4. starts ``rearm`` detached: it starts the lock again the moment every new
   module has cards (kuhy: "lock it once it is done, not earlier or later").
   A module that failed, or that the tutor never began to draft within
   ``IDLE_S``, will get no cards: the lock comes back then too, so a
   suspension never outlives its reason.

    lc_module.py add --unit stack-queue --after stack-queue \\
        --module <id> <title> <summary> <url> [<url>...]  [--module ...]
    lc_module.py rearm <subject> <id>...   (the detached half)
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import sys
import time


def say(*parts: object) -> None:
    """One timestamped line on stdout (the rearm log)."""
    sys.stdout.write(" ".join([time.strftime("%FT%T"), *map(str, parts)]) + "\n")
    sys.stdout.flush()


REPO = Path(__file__).resolve().parent.parent
CURRICULUM = REPO / "leetcode_guard" / "curriculum.json"
TUTOR_PY = Path.home() / "src/tutor/.venv/bin/python"
TUTOR_DATA = Path.home() / ".local/share/tutor"
STATE = Path.home() / ".local/state/leetcode-guard"
UNITS = ("leetcode-guard.timer", "leetcode-guard.service")
SYSTEMCTL = "/usr/bin/systemctl"
MAX_TITLE, MAX_SUMMARY = 80, 300  # the tutor's records.MAX_TITLE / MAX_SUMMARY
MODULE_FIELDS = 4  # ID TITLE SUMMARY URL...
IDLE_S = 15 * 60
POLL_S = 10

# Runs in the tutor's venv: its plan store and lock, never a hand-edited file.
_INSERT = r"""
import json, sys
from tutor.curriculum.context import Context
from tutor.curriculum.records import Module
from tutor.curriculum.subject_store import LOCK, Change
from tutor.store import data_dir
subject, after, mods = json.loads(sys.argv[1])
ctx = Context(data_dir())
with LOCK:
    meta, plan = ctx.subjects.need_meta(subject), ctx.subjects.plan(subject)
    ids = [m.id for m in plan.modules]
    clash = [m["id"] for m in mods if m["id"] in ids]
    if clash:
        sys.exit(f"already in the plan: {clash}")
    base = plan.module(after)
    if base is None:
        sys.exit(f"no module {after!r} in {subject}")
    at = ids.index(after) + 1
    for i, m in enumerate(mods):
        plan.modules.insert(at + i, Module(id=m["id"], title=m["title"],
            summary=m["summary"], requires=[after], depth=base.depth))
    plan.history.append({"rev": plan.rev, "at": ctx.clock(),
        "comment": "lc_module: " + ", ".join(m["id"] for m in mods)
        + f" after {after}"})
    if meta.status in {"completed", "review_only"}:
        meta.status = "active"
    ctx.subjects.commit(subject, meta, Change(plan=plan))
print("inserted", [m["id"] for m in mods])
if base.status != "mastered":  # rules.unlocked: every requires is mastered
    print(f"note: {after} is {base.status}, not mastered: they draft only "
          "once it is (the re-arm returns the lock after its idle limit)")
"""


def check_modules(mods: list[dict]) -> None:
    """Refuse what the tutor would: titles <= 80, summaries <= 300, https pages."""
    for m in mods:
        if len(m["title"]) > MAX_TITLE or len(m["summary"]) > MAX_SUMMARY:
            msg = f"{m['id']}: title <= {MAX_TITLE}, summary <= {MAX_SUMMARY} chars"
            raise SystemExit(msg)
        if not m["urls"] or not all(u.startswith("https://") for u in m["urls"]):
            msg = f"{m['id']}: give at least one https:// page"
            raise SystemExit(msg)


def map_unit(path: Path, unit: str, ids: list[str]) -> str:
    """Add ``ids`` to ``unit``'s tutor modules in ``path``; the unit's subject."""
    doc = json.loads(path.read_text(encoding="utf-8"))
    row = next((u for u in doc["units"] if u["id"] == unit), None)
    if row is None or not row.get("tutor"):
        msg = f"no unit {unit!r} with a tutor subject in {path.name}"
        raise SystemExit(msg)
    have = row["tutor"]["modules"]
    have += [i for i in ids if i not in have]
    text = json.dumps(doc, indent=2, ensure_ascii=False) + "\n"
    path.write_text(text, encoding="utf-8")
    return row["tutor"]["subject"]


def pin(path: Path, mods: list[dict]) -> None:
    """Merge each module's pages into the subject's ``pinned.json``."""
    pins = json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}
    pins.update({m["id"]: m["urls"] for m in mods})
    path.write_text(json.dumps(pins, indent=1) + "\n", encoding="utf-8")


def verdict(plan: dict, ids: list[str], idle_s: float) -> str:
    """``wait``, ``ready`` (all have cards) or ``stuck`` (some never will)."""
    mods = {m["id"]: m for m in plan["modules"] if m["id"] in ids}
    if len(mods) < len(ids):
        return "stuck"
    done = [
        m["status"] in {"ready", "mastered"} and m.get("cards", 0) > 0
        for m in mods.values()
    ]
    if all(done):
        return "ready"
    if any(m["status"] == "generating" for m in mods.values()):
        return "wait"
    failed = any(m["status"] == "failed" for m in mods.values())
    return "stuck" if failed or idle_s >= IDLE_S else "wait"


def rearm(subject: str, ids: list[str]) -> int:
    """Start the lock once ``ids`` have cards (or never will); 0 iff all have."""
    plan_path = TUTOR_DATA / "subjects" / subject / "plan.json"
    start, last = time.monotonic(), ""
    while True:
        plan = json.loads(plan_path.read_text(encoding="utf-8"))
        state = " ".join(
            f"{m['id']}={m['status']}/{m.get('cards', 0)}"
            for m in plan["modules"]
            if m["id"] in ids
        )
        if state != last:
            say(state)
            last = state
        found = verdict(plan, ids, time.monotonic() - start)
        if found != "wait":
            break
        time.sleep(POLL_S)
    say(found, "-> starting the lock")
    subprocess.run([SYSTEMCTL, "--user", "start", *UNITS], check=False)
    active = subprocess.run(
        [SYSTEMCTL, "--user", "is-active", UNITS[0]],
        capture_output=True,
        text=True,
        check=False,
    ).stdout.strip()
    say(f"timer={active}")
    return 0 if active == "active" and found == "ready" else 1


def add(args: argparse.Namespace) -> int:
    """Insert, pin and map the modules, stop the lock, start ``rearm``."""
    mods = [
        {"id": m[0], "title": m[1], "summary": m[2], "urls": m[3:]} for m in args.module
    ]
    check_modules(mods)
    ids = [m["id"] for m in mods]
    subject = map_unit(CURRICULUM, args.unit, ids)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    sdir = TUTOR_DATA / "subjects" / subject
    backup = TUTOR_DATA / "backups" / f"lc-module-{stamp}"
    backup.mkdir(parents=True)
    for name in ("plan.json", "meta.json", "pinned.json"):
        if (sdir / name).is_file():
            (backup / name).write_bytes((sdir / name).read_bytes())
    rows = [{k: m[k] for k in ("id", "title", "summary")} for m in mods]
    payload = json.dumps([subject, args.after, rows])
    subprocess.run([str(TUTOR_PY), "-c", _INSERT, payload], check=True)
    pin(sdir / "pinned.json", mods)
    subprocess.run([SYSTEMCTL, "--user", "stop", *UNITS], check=True)
    log = STATE / f"lc-module-{stamp}.log"
    with log.open("ab") as out:
        subprocess.Popen(
            [sys.executable, __file__, "rearm", subject, *ids],
            stdin=subprocess.DEVNULL,
            stdout=out,
            stderr=out,
            start_new_session=True,
        )
    say(f"mapped {ids} in {args.unit}; lock stopped; backup {backup}; log {log}")
    return 0


def main(argv: list[str]) -> int:
    """``add`` or ``rearm``."""
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("add")
    a.add_argument("--unit", required=True)
    a.add_argument("--after", required=True, help="the module they follow and require")
    a.add_argument(
        "--module",
        nargs="+",
        action="append",
        required=True,
        metavar="ID TITLE SUMMARY URL",
        help="repeat per module",
    )
    r = sub.add_parser("rearm")
    r.add_argument("subject")
    r.add_argument("ids", nargs="+")
    args = parser.parse_args(argv)
    if args.cmd == "rearm":
        return rearm(args.subject, args.ids)
    if any(len(m) < MODULE_FIELDS for m in args.module):
        parser.error("--module needs ID TITLE SUMMARY and at least one URL")
    return add(args)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
