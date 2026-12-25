#!/usr/bin/env python3
"""Write what the Python rules answer, for the Dart port's tests to match.

``app/test/guard/golden/<module>.json`` holds inputs and Python's answers; the
Dart test of the same module must give the same ones. Run it again after a
change to a ported Python module. It runs the other ``dart_parity_*.py`` too.
"""

from __future__ import annotations

from collections import Counter
from datetime import date, datetime, timedelta, timezone
import json
import os
from pathlib import Path
import random
import subprocess
import sys
import tempfile

import freedays
import sickdays

from leetcode_guard import _constants, _daycost, _focus
from leetcode_guard._debt import compute_debt, debt_line
from leetcode_guard._difficulty import WeightTable, difficulty_row
from leetcode_guard._gate import DayContext, decide
from leetcode_guard._gate_today import decide_today
from leetcode_guard._ledger import LedgerEntry, sign, to_json
from leetcode_guard._ledger_entries import (
    bootstrap_entry,
    charge_entry,
    credit_entry,
    progress_entry,
    seen_entry,
)
from leetcode_guard._ledger_io import Ledger, append, load_ledger
from leetcode_guard._submissions import AcSubmission

GOLDEN = Path(__file__).resolve().parents[1] / "app/test/guard/golden"
FIRST = date(2026, 8, 1)
START = date(2026, 12, 7)
"""A Monday; the random ledgers owe from here."""

NOW = datetime(2026, 12, 24, 12, 30, 1, 250, tzinfo=timezone(timedelta(hours=1)))
HARD = 'za\u017c\u00f3\u0142\u0107 \U0001f600 \x7f\t"/'
"""Everything JSON may write as an escape."""

LEVELS = {"two-sum": "Easy", "lru-cache": "Medium", "n-queens": "Hard"}


def day_cost() -> list[list[object]]:
    """Every day of 300: key, price, price at base 3, penalised, surcharge."""
    rows: list[list[object]] = []
    for n in range(300):
        day = FIRST + timedelta(days=n)
        rows.append(
            [
                _daycost.day_key(day),
                _daycost.day_cost(day),
                _daycost.what_if(3)(day),
                _daycost.pricing_for(day).penalised_cost(day),
                _daycost.surcharge_applies(day),
            ]
        )
    return rows


def signed() -> dict[str, object]:
    """One entry with every hard character, signed, and as the file has it."""
    entry = LedgerEntry(
        entry_id="ac:1",
        kind="credit",
        day="2026-12-24",
        created_at="2026-12-24T10:00:00+01:00",
        amount=1,
        detail={"title_slug": HARD, "a": ""},
    )
    with tempfile.TemporaryDirectory() as folder:
        key = Path(folder) / "key"
        key.write_bytes(b"secret\n")
        row = to_json(sign(entry, key_file=key))
    return {"entry": row, "indented": json.dumps(row, indent=2)}


def _entry(rng: random.Random, n: int, key: Path) -> tuple[list[object], LedgerEntry]:
    """One random entry: how to build it, and the entry itself."""
    kind = rng.choice(["credit"] * 6 + ["charge"] * 2 + ["seen", "progress"])
    day = _daycost.day_key(START + timedelta(days=rng.randrange(12)))
    day = rng.choice([day] * 15 + ["soon"])
    amount = rng.randrange(1, 5) if kind == "charge" else 1
    slug = rng.choice(["", "two-sum", "lru-cache", "n-queens", "new-one"])
    source = rng.choice(["leetcode"] * 4 + ["escape"])
    device = rng.choice(["pc", "pc", "phone"])
    how = rng.choice(["signed"] * 5 + ["forged", "unsigned"])
    entry_id = f"charge:{day}" if kind == "charge" else f"ac:{n}"
    entry = LedgerEntry(
        entry_id=entry_id,
        kind=kind,
        day=day,
        created_at="",
        amount=amount,
        device=device,
        detail={"title_slug": slug, "source": source},
    )
    if how == "signed":
        entry = sign(entry, key_file=key)
    return [entry_id, kind, day, amount, slug, source, device, how], entry


def _case(rng: random.Random, key: Path) -> dict[str, object]:
    """One random ledger and day, and what the Python gate says of it."""
    today = START + timedelta(days=rng.choice([-1, *range(6, 14)]))
    made = [_entry(rng, n, key) for n in range(rng.randrange(14))]
    key_readable = rng.random() < 0.8
    ledger = Ledger(integrity_ok=key_readable)
    append(ledger, [entry for _, entry in made])
    free, sick = ({START + timedelta(days=rng.randrange(14))} for _ in range(2))
    focus = rng.choice([None] * 6 + ["Game"])
    penalty = rng.random() < 0.3
    levels = LEVELS if rng.random() < 0.7 else None
    debt = compute_debt(
        ledger,
        day=today,
        is_free=free.__contains__,
        is_sick=sick.__contains__,
        start=START,
    )
    verdict = decide(
        ledger,
        day=today,
        now=NOW,
        key_file=key if key_readable else key.parent / "none",
        context=DayContext(
            free_day=today in free,
            debt=debt,
            workday_penalty=penalty,
            sick_day=today in sick,
            focus_day=focus,
            weights=None if levels is None else WeightTable(levels=dict(levels)),
        ),
    )
    balance = verdict.balance
    return {
        "today": _daycost.day_key(today),
        "entries": [row for row, _ in made],
        "keyReadable": key_readable,
        "free": [_daycost.day_key(day) for day in free],
        "sick": [_daycost.day_key(day) for day in sick],
        "focus": focus,
        "penalty": penalty,
        "levels": levels,
        "answer": {
            "state": verdict.state.value,
            "locked": verdict.locked,
            "cost": verdict.cost,
            "needed": verdict.needed,
            "reason": verdict.reason,
            "charge": None if verdict.charge is None else to_json(verdict.charge),
            "balance": [balance.credits, balance.charged, balance.available],
            "discounted": balance.discounted,
            "solves": balance.solves,
            "debt": [debt.owed, debt.repaid, debt.missed_days, debt.outstanding],
            "debtLine": debt_line(debt),
        },
    }


def gate() -> list[dict[str, object]]:
    """Random ledgers with every kind of entry, day and context."""
    rng = random.Random(20261224)
    with tempfile.TemporaryDirectory() as folder:
        key = Path(folder) / "key"
        key.write_bytes(b"secret")
        return [_case(rng, key) for _ in range(120)]


def entries() -> list[dict[str, object]]:
    """One entry of every kind, as its Python maker signs it."""
    solve = AcSubmission("77", "Two Sum", "two-sum", 1766570400, "dart")
    with tempfile.TemporaryDirectory() as folder:
        key = Path(folder) / "key"
        key.write_bytes(b"secret")
        made = [
            credit_entry(solve, day=START, now=NOW, key_file=key),
            seen_entry(solve, day=START, now=NOW, key_file=key),
            bootstrap_entry(day=START, now=NOW, seeded=20, key_file=key),
            charge_entry(START, now=NOW, source="escape", key_file=key),
            charge_entry(START, now=NOW, key_file=key, surcharge=1),
            progress_entry(for_day=START, done=1, target=3, now=NOW, key_file=key),
            difficulty_row(
                "two-sum", "Easy", now=NOW, source="statement", key_file=key
            ),
        ]
    return [to_json(entry) for entry in made]


def live() -> int:
    """Compare both on this PC's real files, 60 days back and 14 ahead.

    The ledger is taken as it stood each morning. Answers 1 on a difference.
    """
    key = Path("/etc/workout-locker/hmac.key")
    today = _daycost.local_today()
    days = [today + timedelta(days=n) for n in range(-60, 15)]
    everything = load_ledger(_constants.LEDGER_FILE, key_file=key)
    differ = 0
    ran = subprocess.run(
        ["dart", "run", "tool/gate_today.dart", *map(_daycost.day_key, days)],
        cwd=GOLDEN.parents[2],
        check=True,
        stdout=subprocess.PIPE,
        text=True,
    )
    answers = [line for line in ran.stdout.splitlines() if line.startswith("[")]
    states: Counter[str] = Counter()
    for day, line in zip(days, answers, strict=True):
        ledger = Ledger(integrity_ok=everything.integrity_ok)
        name = _daycost.day_key(day)
        append(
            ledger,
            [
                entry
                for entry in everything.entries.values()
                if entry.day < name or (entry.day == name and entry.kind != "charge")
            ],
        )
        verdict = decide_today(ledger, day=day, now=datetime.now().astimezone())
        balance, debt = verdict.balance, verdict.debt
        states[verdict.state.value] += 1
        python = [
            name,
            verdict.state.value,
            verdict.cost,
            verdict.needed,
            verdict.reason,
            balance.credits,
            balance.charged,
            balance.solves,
            debt.owed,
            debt.repaid,
            debt.missed_days,
            everything.tampered,
        ]
        if json.loads(line) != python:
            differ += 1
            print(f"Python: {python}\nDart:   {line}")
    print(f"{len(days)} days compared, {differ} differ; {dict(states)}")
    return min(differ, 1)


def _tick(n: int) -> str:
    """The ``n``-th tick of one device's clock."""
    return f"2026-12-01T10:00:{n:02d}.000Z-0000-pc"


def _day_record(day: str, state: object, **more: object) -> dict[str, object]:
    """A shared list's record, its state set at tick 5."""
    keep = {"keep": more.pop("keep")} if "keep" in more else {}
    fields = {"state": [state, _tick(5)], **keep}
    return {"id": day, "fields": fields, "deleted": False, "deleted_hlc": None} | more


def _project(name: str, start: str, end: str, **more: object) -> dict[str, object]:
    """A focus project of the gate, with all that Python wants to see."""
    minutes = {"daily_minutes": 60, "unlock_minutes": 30}
    row = {"id": name, "name": name, "start": start, "end": end} | minutes
    return row | {"replaces": ["leetcode"], "history": []} | more


def off_days() -> list[dict[str, object]]:
    """Every shape of the shared day lists, and which gates each day stops."""
    free = [
        _day_record("2026-12-01", "free"),
        _day_record("2026-12-02", "free", deleted=True, deleted_hlc=_tick(9)),
        _day_record("2026-12-03", "taken"),
        {"id": "2026-12-04", "fields": {}, "deleted": False},
    ]
    keeps = [
        [["leetcode"], _tick(6)],
        [["alarm", "someone-else"], _tick(5)],
        [["leetcode"], _tick(4)],
        ["leetcode", _tick(6)],
        [["leetcode", 7], _tick(6)],
        [None, _tick(6)],
    ]
    sick = [
        _day_record("2026-12-01", "sick"),
        _day_record("2026-12-02", "sick", deleted=True),
        _day_record("2026-12-03", "well", keep=keeps[0]),
        *(
            _day_record(f"2026-12-{day:02d}", "sick", keep=keep)
            for day, keep in enumerate(keeps, start=4)
        ),
    ]
    old = {"daily_minutes": 60, "unlock_minutes": 30}
    history = [
        {"until": "2026-12-04", **old},
        {"until": "2026-12-05", "replaces": ["tutor"], **old},
    ]
    projects = [
        _project("One", "2026-12-03", "2026-12-06", history=history),
        _project("Ended", "2026-12-07", "2026-12-30", ended_on="2026-12-08"),
        _project("Tutor only", "2026-12-09", "2026-12-09", replaces=["tutor"]),
        _project("Twice", "2026-12-10", "2026-12-11"),
        _project("Twice too", "2026-12-11", "2026-12-12"),
    ]
    free_days = {str(row["id"]): row for row in free}
    good: dict[str, object] = {
        "free": free_days,
        "sick": {str(row["id"]): row for row in sick},
        "focus": {"projects": projects},
    }
    late: dict[str, dict[str, object]] = {
        "2026-12-12": {"id": "2026-12-12", "fields": {"state": "free"}}
    }
    bad_projects: list[object] = [
        "One",
        {"name": "No dates"},
        _project("No day", "2026-12-03", "soon"),
        _project("Past", "2026-12-03", "2026-12-06", history=[{"until": "x"}]),
        _project("Past", "2026-12-03", "2026-12-06", history=["2026-12-04"]),
    ]
    cases: list[dict[str, object]] = [
        good,
        {},
        {"free": free_days | late, "sick": [], "focus": {"projects": {}}},
        {"focus": {}},
    ]
    cases += [{"focus": {"projects": [projects[0], row]}} for row in bad_projects]
    return [_off_answers(case) for case in cases]


def _off_answers(case: dict[str, object]) -> dict[str, object]:
    """What the Python packages say of the first half of December."""
    names = {"free": "free_days", "sick": "sick_days", "focus": "projects"}
    with tempfile.TemporaryDirectory() as folder:
        paths = {kind: Path(folder) / f"{name}.json" for kind, name in names.items()}
        for kind, content in case.items():
            paths[kind].write_text(json.dumps(content), encoding="utf-8")
        os.environ["FOCUS_PROJECT_DATA"] = folder
        answers = []
        for n in range(1, 14):
            day = date(2026, 12, n)
            down = [
                sickdays.stands_down(locker, day, log_path=paths["sick"])
                for locker in (sickdays.LOCKER_LEETCODE, sickdays.LOCKER_ALARM)
            ]
            free = freedays.is_free_day(day, log_path=paths["free"])
            answers.append([str(day), free, *down, _focus.label(_focus.GATE, day)])
        del os.environ["FOCUS_PROJECT_DATA"]
    return {**case, "answers": answers}


def main() -> int:
    """Write every golden file, or compare on the real files (``--live``)."""
    if "--live" in sys.argv[1:]:
        return live()
    GOLDEN.mkdir(parents=True, exist_ok=True)
    text = json.dumps(day_cost(), separators=(",", ":")).replace("],[", "],\n[")
    (GOLDEN / "day_cost.json").write_text(text + "\n", encoding="utf-8")
    for name, rows in (
        ("gate", gate()),
        ("entries", entries()),
        ("off_days", off_days()),
    ):
        text = "[" + ",\n".join(json.dumps(row) for row in rows) + "]\n"
        (GOLDEN / f"{name}.json").write_text(text, encoding="utf-8")
    (GOLDEN / "signed.json").write_text(json.dumps(signed()) + "\n", encoding="utf-8")
    return 0


def study() -> int:
    """Do the same for the study rules, which have scripts of their own."""
    live_script = Path(__file__).with_name("dart_parity_live.py")
    scripts = sorted(set(live_script.parent.glob("dart_parity_*.py")) - {live_script})
    if "--live" in sys.argv[1:]:
        scripts = [live_script]
    codes = []
    for script in scripts:
        ran = subprocess.run([sys.executable, str(script)], check=False)
        codes.append(ran.returncode)
    return max(codes)


if __name__ == "__main__":
    sys.exit(max(main(), study()))
