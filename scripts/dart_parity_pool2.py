#!/usr/bin/env python3
"""Write what the Python delayed-check modules answer, for the Dart port's tests.

The part of ``dart_parity.py`` for the offered delayed checks, their record and
their plan.
"""

from __future__ import annotations

from dataclasses import asdict, replace
from functools import partial
import json
from pathlib import Path
import tempfile
from unittest import mock

from dart_parity_study import write_golden

from leetcode_guard import _delayed_plan, _delayed_seen, _theory
from leetcode_guard._curriculum import load_curriculum
from leetcode_guard._delayed_checks import DelayedChecks, load_delayed_checks
from leetcode_guard._delayed_plan import DelayedPlan, Sources, plan, read_plan
from leetcode_guard._delayed_seen import Seen, read_seen, write_seen
from leetcode_guard._delayed_view import Credit, ledger_credits, view_solved
from leetcode_guard._ledger import CREDIT, SEEN, LedgerEntry, sign
from leetcode_guard._ledger_io import Ledger, load_ledger, save_ledger
from leetcode_guard._twins import Twin


def entry(
    ident: str, slug: str | None, at: str | None, kind: str = CREDIT
) -> LedgerEntry:
    """Return an unsigned ledger entry."""
    detail = {} if slug is None else {"title_slug": slug}
    if at is not None:
        detail["submitted_at"] = at
    return LedgerEntry(
        entry_id=ident,
        kind=kind,
        day="2026-12-24",
        created_at="2026-12-24T11:00:00+00:00",
        amount=1,
        detail=detail,
    )


def view(home: Path) -> list[dict[str, object]]:
    """Return the credits of a ledger and what it hides."""
    key = home / "key"
    key.write_bytes(b"secret")
    signed = [
        entry("ac:3", "two-sum", "300"),
        entry("ac:1", "two-sum", "100.5"),
        entry("ac:2", "two-sum", "300.0"),
        entry("ac:4", "add", " 200 "),
        entry("ac:7", "", "1"),
        entry("ac:8", None, "1"),
        entry("seed:9", "add", "1"),
        entry("ac:10", "add", "1", SEEN),
    ]
    # No unreadable time: the Python has no logger for it and raises NameError.
    ledger = Ledger()
    for one in signed:
        ledger.entries[one.entry_id] = sign(one, key_file=key)
    ledger.entries["ac:11"] = entry("ac:11", "forged", "1")
    path = home / "ledger.json"
    save_ledger(path, ledger)
    credits_of = ledger_credits(load_ledger(path, key_file=key))
    rows: list[dict[str, object]] = [
        {
            "ledger": path.read_text(encoding="utf-8"),
            "credits": {k: [asdict(c) for c in v] for k, v in credits_of.items()},
        }
    ]
    solved = frozenset({"a", "b", "c"})
    for delayed, solves in (
        ([], []),
        ([["a", 10.0]], []),
        ([["a", 10.0], ["x", 1.0]], [["a", 9.0]]),
        ([["a", 10.0], ["b", 10.0]], [["a", 10.0], ["c", 20.0]]),
        ([["a", 10.0], ["a", 30.0]], [["a", 20.0]]),
    ):
        shown = view_solved(solved, delayed, solves)
        rows.append(
            {
                "solved": sorted(solved),
                "delayed": delayed,
                "solves": solves,
                "shown": sorted(shown),
            }
        )
    return rows


GOOD = {"kind": "twin", "unit": "arrays", "offered_at": 5}
ROWS = {
    "zz": GOOD,
    "aa": {
        "kind": "requeue",
        "unit": "żółw \U0001f422",
        "offered_at": 1795890804.38,
        "accepted_submission_id": "22",
        "solved_at": 1795999999,
        "extra": 1,
    },
    "bool": GOOD | {"offered_at": True},
    "text": GOOD | {"offered_at": "5"},
    "kind": GOOD | {"kind": "other"},
    "unit": GOOD | {"unit": 3},
    "accepted": GOOD | {"accepted_submission_id": 7},
    "solved": GOOD | {"solved_at": "7"},
    "list": [],
}


def seen(home: Path) -> list[dict[str, object]]:
    """Return what is read of each record file, and how it is written back."""
    texts = [
        None,
        "{",
        "[]",
        "{}",
        '{"checks": []}',
        '{"checks": {}}',
        json.dumps({"version": 1, "checks": ROWS}),
    ]
    rows: list[dict[str, object]] = []
    for number, text in enumerate(texts):
        path = home / f"seen{number}.json"
        if text is not None:
            path.write_text(text, encoding="utf-8")
        found = read_seen(path)
        out = home / "out" / f"seen{number}.json"
        write_seen(found, out)
        rows.append(
            {
                "text": text,
                "read": {k: asdict(v) for k, v in found.items()},
                "written": out.read_text(encoding="utf-8"),
            }
        )
    return rows


def facts(
    at: dict[str, list[float]],
) -> dict[str, tuple[Credit, ...]]:
    """Return credits by slug, their ids made from the slug and the time."""
    return {k: tuple(Credit(f"{k}{t:g}", t) for t in v) for k, v in at.items()}


def shape(found: DelayedPlan) -> dict[str, object]:
    """Return ``found`` as plain values."""
    return {
        "offers": [asdict(o) for o in found.offers],
        "held": sorted(found.held),
        "solves": [asdict(s) for s in found.solves],
        "unrecorded": [o.slug for o in found.unrecorded],
        "delayed": [list(pair) for pair in found.delayed],
        "requeued": list(found.requeued),
    }


CHECKS = {
    "unit": "arrays",
    "subject": "algo",
    "module": "m",
    "slugs": ["a", "b"],
    "gate_cards": ["c1"],
}
TWINS = [["k", "a", "m1"], ["k", "h", "m1"], ["n", "h", "m2"], ["k2", "j", "m3"]]
DAY = 86400.0


def plans() -> list[dict[str, object]]:
    """Return the pure plan of a spread of cases."""
    rows: list[dict[str, object]] = []
    credit_cases: list[dict[str, list[float]]] = [
        {},
        {"k": [0.0]},
        {"k": [0.0, 9 * DAY], "a": [50.0], "n": [DAY]},
        {"k": [3 * DAY], "a": [9 * DAY], "h": [8 * DAY], "j": [1.0]},
        {"k": [0.0], "h": [1.0], "b": [100.0, 200.0]},
    ]
    records = [
        {},
        {"a": Seen("requeue", "arrays", 60.0)},
        {"a": Seen("requeue", "arrays", 10.0, "1", 20.0), "h": Seen("twin", "m", 1.0)},
        {"b": Seen("requeue", "arrays", 150.0)},
    ]
    for gate_at in (None, 100.0):
        for credit_at in credit_cases:
            for number, seen_as in enumerate(records):
                for now in (7 * DAY - 1, 7 * DAY, 20 * DAY):
                    checks = None if number == 1 and gate_at is None else CHECKS
                    solved = frozenset(credit_at) | ({"j"} if number else set())
                    sources = Sources(
                        checks=None
                        if checks is None
                        else DelayedChecks("arrays", "algo", "m", ("a", "b"), ("c1",)),
                        gate_at=gate_at,
                        twins=[Twin(*t) for t in TWINS],
                    )
                    found = plan(
                        sources,
                        credits=facts(credit_at),
                        seen=seen_as,
                        solved=solved,
                        now=now,
                    )
                    rows.append(
                        {
                            "checks": checks,
                            "gate_at": gate_at,
                            "twins": TWINS,
                            "credits": credit_at,
                            "seen": {k: asdict(v) for k, v in seen_as.items()},
                            "solved": sorted(solved),
                            "now": now,
                            "plan": shape(found),
                        }
                    )
    return rows


FILES = {
    "checks.json": json.dumps(CHECKS),
    "curriculum.json": json.dumps(
        {
            "units": [
                {"id": "u", "tags": ["T"], "tutor": {"subject": "s", "modules": ["m"]}},
                {"id": "v", "tags": []},
            ]
        }
    ),
    "tutor/log.jsonl": '{"k":"review","s":"algo","c":"c1","rev":2,"at":5000}\n',
    "tutor/subjects/algo/cards.json": '{"c1":{"rev":2}}',
    "tutor/subjects/algo/coverage.json": '{"m":{"twins":[{"keep":"k","hold":"h"}]}}',
    "tutor/subjects/s/coverage.json": '{"n":{"twins":[{"keep":"z","hold":"y"}]}}',
}


def reads(home: Path) -> list[dict[str, object]]:
    """Return the plan made from real files, and from ones that fail."""
    rows: list[dict[str, object]] = []
    for name, files in (
        ("full", FILES),
        ("none", {}),
        ("bad", FILES | {"checks.json": "{"}),
    ):
        root = home / name
        for path, text in files.items():
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text(text, encoding="utf-8")
        ledger = Ledger()
        ledger.entries["ac:1"] = replace(entry("ac:1", "k", "1"), verified=True)
        with (
            mock.patch.object(
                _delayed_plan,
                "load_delayed_checks",
                partial(load_delayed_checks, root / "checks.json"),
            ),
            mock.patch.object(
                _delayed_plan,
                "load_curriculum",
                partial(load_curriculum, root / "curriculum.json"),
            ),
            mock.patch.object(_theory, "TUTOR_DATA_DIR", root / "tutor"),
            mock.patch.object(_delayed_seen, "DELAYED_SEEN_FILE", root / "seen.json"),
        ):
            found = read_plan(ledger, frozenset({"k"}), now=30 * DAY)
        rows.append({"files": files, "plan": shape(found)})
    return rows


def main() -> None:
    """Write every golden file of this script."""
    with tempfile.TemporaryDirectory() as folder:
        home = Path(folder)
        write_golden("delayed_view", view(home))
        write_golden("delayed_seen", seen(home))
        write_golden("delayed_plan", plans())
        write_golden("delayed_read", reads(home))


if __name__ == "__main__":
    main()
