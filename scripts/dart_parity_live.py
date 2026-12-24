#!/usr/bin/env python3
"""Compare Python's and Dart's theory rules on copies of this PC's real files.

The part of ``dart_parity.py --live`` for the phase and the tutor's credits.
Each of the last 60 days is polled again, with the modules finished by then and
without the credits it paid, in a home of its own for each language. The real
files are only read.
"""

from __future__ import annotations

from collections import Counter
from dataclasses import astuple
from datetime import datetime, timedelta
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from dart_parity_study import GOLDEN
from dart_parity_theory import TutorHome

from leetcode_guard import _constants, _review_due, _theory, _tutor_held
from leetcode_guard._curriculum import SHIPPED_CURRICULUM_FILE, load_curriculum
from leetcode_guard._daycost import day_key
from leetcode_guard._ledger_io import load_ledger
from leetcode_guard._theory_credit import (
    minutes_into_credit,
    poll_theory,
    theory_credits,
)
from leetcode_guard._tutor_signed import TUTOR_DIR

KEY = Path("/etc/workout-locker/hmac.key")
DAYS = 60
GUARD = _constants.LEDGER_FILE.parent
WRITTEN = ("guard_ledger", "theory_phase", "unit_finish")
"""The files a poll writes, by their name in a ``TutorHome``."""


def _tutor_files() -> list[str]:
    """The tutor's files the rules read, below its folder."""
    names = ["ledger", "module_state", "review_due", "module_held"]
    found = [f"{name}.json" for name in names]
    found += ["log.jsonl", "postmortems/revisions.json"]
    cards = TUTOR_DIR.glob("subjects/*/cards.json")
    found += [str(path.relative_to(TUTOR_DIR)) for path in cards]
    return [name for name in found if (TUTOR_DIR / name).is_file()]


def _ledger_before(day: str) -> str:
    """The real ledger without what the tutor's minutes and cards paid on ``day``."""
    document = json.loads(_constants.LEDGER_FILE.read_text(encoding="utf-8"))
    document["entries"] = [
        row
        for row in document["entries"]
        if row["day"] < day
        or (row["day"] == day and row["detail"].get("source") != "tutor-theory")
    ]
    return json.dumps(document)


def _states_before(now: datetime) -> str:
    """The tutor's rows of the modules finished, or taken back, before ``now``."""
    path = TUTOR_DIR / "module_state.json"
    document = json.loads(path.read_text(encoding="utf-8"))
    rows = document["entries"]
    seconds = now.timestamp()
    document["entries"] = [row for row in rows if row["detail"]["at"] <= seconds]
    return json.dumps(document)


def _copy(source: Path, target: Path) -> None:
    """Copy one file, making its folder."""
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)


def _homes(base: Path, now: datetime, guard: list[str]) -> tuple[TutorHome, Path]:
    """The same files twice: all in one folder, and as below a real home."""
    day = day_key(now.date())
    flat, real = base / day / "python", base / day / "dart"
    share = real / ".local/share"
    flat.mkdir(parents=True)
    home = TutorHome(flat)
    home.key = KEY
    shutil.copyfile(SHIPPED_CURRICULUM_FILE, home.path("curriculum"))
    for name in _tutor_files():
        _copy(TUTOR_DIR / name, flat / name)
        _copy(TUTOR_DIR / name, share / "tutor" / name)
    states = _states_before(now)
    for path in (home.path("module_state"), share / "tutor/module_state.json"):
        path.write_text(states, encoding="utf-8")
    for name in guard:
        source = GUARD / f"{name}.json"
        if source.is_file():
            _copy(source, home.path(name))
            _copy(source, share / "leetcode_guard" / source.name)
    ledger = _ledger_before(day)
    home.path("guard_ledger").write_text(ledger, encoding="utf-8")
    (share / "leetcode_guard/ledger.json").write_text(ledger, encoding="utf-8")
    return home, real


def _answers(home: TutorHome, now: datetime) -> dict[str, object]:
    """What Python makes of ``home``, as ``tool/theory_look.dart`` prints it."""
    day, path = now.date(), home.path("guard_ledger")
    ledger = load_ledger(path, key_file=KEY)
    seen = poll_theory(ledger, path, day=day, now=now, key_file=KEY)
    state, units = seen.state, load_curriculum()
    if units is None:
        raise RuntimeError("the shipped unit file is missing")
    taught = [unit for unit in units.units if unit.subject]
    at = int(now.timestamp() * 1000)
    due = [
        _review_due.check_due(
            [(unit.subject, module) for module in unit.modules], at, key_file=KEY
        )
        for unit in taught
    ]
    held = [(_tutor_held.read_held(home.folder, unit.subject), unit) for unit in taught]
    return {
        "day": day_key(day),
        "state": None if state is None else astuple(state),
        "minutes": seen.minutes,
        "minted": [entry.entry_id for entry in seen.minted],
        "into": None
        if state is None
        else minutes_into_credit(ledger, state, seen.minutes, day=day),
        "credits": theory_credits(ledger, day=day),
        "due": [[read.status.value, read.count, read.target or []] for read in due],
        "theory": [one.name.lower() for one in _theory.unit_theory(units)],
        "cards": [
            _theory.module_cards(unit.subject, list(unit.modules)) for unit in taught
        ],
        "held": [
            None
            if one is None
            else [
                {name: _tutor_held.step_for(module) for name, module in one.items()},
                _tutor_held.held_counts(one, list(unit.modules)),
            ]
            for one, unit in held
        ],
        "files": [home.text(name) for name in WRITTEN],
    }


def main() -> int:
    """Poll every day in both; answers 1 on a difference."""
    late = datetime.now().astimezone()
    python, looks = [], []
    with tempfile.TemporaryDirectory() as folder:
        for back in range(DAYS, -1, -1):
            now = late - timedelta(days=back)
            # The phase file says since when today's unit is taught, so it is
            # not one of a day before.
            guard = ["pool_cache", "unit_finish", *["theory_phase"][back:]]
            home, real = _homes(Path(folder), now, guard)
            with home.patched():
                python.append(json.loads(json.dumps(_answers(home, now))))
            looks.append(f"{real}={int(now.timestamp() * 1_000_000)}")
        ran = subprocess.run(
            ["dart", "run", "tool/theory_look.dart", *looks],
            cwd=GOLDEN.parents[2],
            check=True,
            stdout=subprocess.PIPE,
            text=True,
            env=os.environ,
        )
    dart = [json.loads(line) for line in ran.stdout.splitlines() if line[:1] == "{"]
    differ = 0
    phases: Counter[str] = Counter()
    for mine, other in zip(python, dart, strict=True):
        phases[str(mine["state"] and mine["state"][1])] += 1
        for name, value in mine.items():
            if value != other[name]:
                differ += 1
                print(f"{mine['day']} {name}:\n  {value}\n  {other[name]}"[:900])
    minted = sum(len(day["minted"]) for day in python)
    print(f"{len(python)} days polled, {differ} differ; {minted} credits; {phases}")
    return int(differ > 0)


if __name__ == "__main__":
    sys.exit(main())
