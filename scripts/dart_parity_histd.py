#!/usr/bin/env python3
"""Write what the Python harvest, solved-today and progress modules do.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from datetime import UTC, date, datetime, timedelta, timezone
import json
import logging
from pathlib import Path
import sys
import tempfile
from typing import TYPE_CHECKING

from dart_parity_study import write_golden
from gatelock.log_integrity import compute_entry_hmac

from leetcode_guard import _constants, _harvest, _ledger_io
from leetcode_guard._balance import Balance
from leetcode_guard._debt import NO_DEBT
from leetcode_guard._difficulty import load_weights
from leetcode_guard._earned_today import strip_counts
from leetcode_guard._gate import GateDecision
from leetcode_guard._gate_progress import apply_progress, earned_today
from leetcode_guard._gate_state import GateState
from leetcode_guard._submissions import AcSubmission, ProbeStatus, SolveProbe
from leetcode_guard.solved_today import solved_today

if TYPE_CHECKING:
    from collections.abc import Iterator

# The key and the moment of app/test/guard/golden.dart.
KEY = b"secret"
NOW = datetime(2026, 12, 24, 11, 30, 1, 250, tzinfo=UTC)
TODAY = date(2026, 12, 24)
# Entries are stamped in local time, so both zones the tests run in.
OFFSETS = (0, 60)

SOLVES = [
    ["101", "Two Sum", "two-sum", 1798111000, "python3"],
    ["102", "Żółć 😀", "add-two-numbers", 1798112000, "c++"],
    ["103", "", "", 0, ""],
]


def _probe(subs: list[list[object]] | None) -> SolveProbe:
    if subs is None:
        return SolveProbe(ProbeStatus.UNVERIFIABLE, (), "cannot reach LeetCode: x")
    listed = tuple(AcSubmission(*sub) for sub in subs)
    return SolveProbe(ProbeStatus.OK, listed, "")


def _step(
    path: Path, key: Path, step: dict[str, object], now: datetime
) -> dict[str, object]:
    ledger = _ledger_io.load_ledger(path, key_file=key)
    probe = _probe(step.get("subs"))
    day = date.fromisoformat(step.get("day", TODAY.isoformat()))
    out: dict[str, object] = {"needs": _harvest.needs_seeding(ledger)}
    blocked = step.get("blocked", False)
    if blocked:
        path.parent.chmod(0o500)
    try:
        if step["op"] == "seed":
            stamp = _harvest.SeedStamp(day=day, now=now, key_file=key)
            count = _harvest.seed_ledger(ledger, probe, stamp=stamp, path=path)
            out["count"] = None if count < 0 else count
        else:
            result = _harvest.harvest(ledger, probe, day=day, now=now, key_file=key)
            out["ids"] = [entry.entry_id for entry in result.new_credits]
            out["known"] = result.already_known
            out["usable"] = result.status is ProbeStatus.OK
            out["reason"] = result.reason
            out["gained"] = result.gained
            out["wrote"] = _harvest.commit_harvest(ledger, result, path)
    finally:
        path.parent.chmod(0o700)
    out["file"] = path.read_text(encoding="utf-8") if path.exists() else None
    return out


def harvest_rows() -> list[dict[str, object]]:
    """Runs of seed and harvest, one after another on one ledger file."""
    seed = {"op": "seed", "subs": SOLVES[:2]}
    new = {"op": "harvest", "subs": SOLVES}
    dup = [SOLVES[0], SOLVES[0], SOLVES[2]]
    runs: list[list[dict[str, object]]] = [
        [{"op": "seed", "subs": None}, seed, new, new],
        [{"op": "seed", "subs": []}, {"op": "harvest", "subs": []}],
        [{"op": "seed", "subs": dup}, new],
        [{"op": "harvest", "subs": None}],
        [{"op": "harvest", "subs": dup}, {**new, "day": "2026-12-25"}],
        # A write that fails leaves the file; the next run credits once.
        [seed, {**new, "blocked": True}, new, new],
        [{**seed, "blocked": True}, seed],
    ]
    return [_run(steps, offset) for offset in OFFSETS for steps in runs]


def _run(steps: list[dict[str, object]], offset: int) -> dict[str, object]:
    now = NOW.astimezone(timezone(timedelta(minutes=offset)))
    with tempfile.TemporaryDirectory() as folder:
        key = Path(folder) / "key"
        key.write_bytes(KEY)
        path = Path(folder) / "data" / "ledger.json"
        path.parent.mkdir()
        out = [_step(path, key, one, now) for one in steps]
    return {"offset": offset, "steps": steps, "out": out}


def _row(kind: object, *, key: Path, **change: object) -> dict[str, object]:
    row: dict[str, object] = {
        "entry_id": "ac:1",
        "kind": kind,
        "day": "2026-12-24",
        "amount": 1,
        "detail": {},
    }
    row.update(change)
    signature = compute_entry_hmac(row, key_file=key)
    return {**row, "hmac": signature}


def _ledgers(key: Path) -> list[object]:
    """Ledger files: the text, or None for no file."""

    def credit(**change: object) -> dict[str, object]:
        return _row("credit", key=key, **change)

    def charge(source: object, **change: object) -> dict[str, object]:
        return _row("charge", key=key, detail={"source": source}, **change)

    # 2026-12-24 00:00 UTC, and the moment itself.
    midnight, end = 1798070400, 1798111801
    stamps: list[object] = [midnight - 3601, midnight - 3600, midnight - 1]
    stamps += [midnight, end, end + 1, str(midnight), f" {midnight}.5 "]
    stamps += ["1_798_070_400", "1.7980704e9", "+1798070400", "1798070400."]
    stamps += ["nan", "-inf", "Infinity", "soon", "", "1__0", "0x10", "1798070400L"]
    stamps += [True, [], {}, None, 1798070400.25, ".5"]
    cases: list[list[object]] = [
        [credit(detail={"submitted_at": stamp})] for stamp in stamps
    ]
    cases += [[credit(detail={"submitted_at": "x"}, day="2026-12-23")]]
    cases += [[credit(detail=value)] for value in (None, 1, "x", [])]
    cases += [[credit(day=value)] for value in (1, None, "2026-12-23")]
    cases += [[charge("leetcode")], [charge("escape")], [charge(1)]]
    cases += [[charge("leetcode", day="2026-12-23")], [_row("charge", key=key)]]
    cases += [[_row("charge", key=key, detail=None)]]
    cases += [[_row(kind, key=key) for kind in ("seen", "bootstrap", None, 1)]]
    forged = {**credit(), "amount": 9}
    cases += [[forged], [{**credit(), "hmac": 1}], [{"kind": "credit"}]]
    cases += [[forged, credit(), credit(note="é😀", ratio=1.5), charge("leetcode")]]
    cases += [[1, None, "x", [], {}]]
    texts: list[object] = [json.dumps({"entries": rows}) for rows in cases]
    texts += [None, "", "{", "[]", "{}", '{"entries": {}}', "1", "DIRECTORY"]
    return texts


def solved_rows() -> list[dict[str, object]]:
    """Each ledger file and key, read in both zones."""
    rows: list[dict[str, object]] = []
    with tempfile.TemporaryDirectory() as folder:
        key = Path(folder) / "key"
        key.write_bytes(KEY)
        ledgers = [(text, "secret") for text in _ledgers(key)]
        one = json.dumps({"entries": [_row("credit", key=key)]})
        ledgers += [(one, value) for value in (" secret\n", "", " \n", None)]
        ledgers += [(one, "other")]
        for offset in OFFSETS:
            now = NOW.astimezone(timezone(timedelta(minutes=offset)))
            for number, (text, secret) in enumerate(ledgers):
                rows.append(
                    {"offset": offset, "text": text, "key": secret}
                    | _solved(Path(folder) / f"{offset}-{number}", text, secret, now)
                )
    return rows


def _solved(
    folder: Path, text: object, secret: str | None, now: datetime
) -> dict[str, object]:
    folder.mkdir()
    path, key = folder / "ledger.json", folder / "key"
    if secret is not None:
        key.write_text(secret, encoding="utf-8")
    if text == "DIRECTORY":
        path.mkdir()
    elif text is not None:
        path.write_text(str(text), encoding="utf-8")
    answer = solved_today(now=now, ledger_path=path, key_file=key)
    reason = answer.reason.replace(str(path), "LEDGER").replace(str(key), "KEY")
    return {
        "checked": answer.checked,
        "solved": answer.solved,
        "count": answer.count,
        # The system's own words for a failure differ.
        "reason": reason.split(":")[0],
        "settled": answer.settled_by_credit,
    }


def _progress_files(key: Path) -> dict[str, list[object]]:
    """Ledger and difficulty rows for the progress cases."""

    def row(kind: str, **change: object) -> dict[str, object]:
        # The ledger checks the signature over every field.
        full: dict[str, object] = {"created_at": "x", "device": "pc"}
        return _row(kind, key=key, **(full | change))

    def credit(number: int, slug: str, **change: object) -> dict[str, object]:
        detail = {"title_slug": slug, "source": "leetcode"}
        base: dict[str, object] = {"entry_id": f"ac:{number}", "detail": detail}
        return row("credit", **(base | change))

    def level(slug: str, word: str) -> dict[str, object]:
        detail = {"title_slug": slug, "difficulty": word, "source": "pool"}
        return row(
            "difficulty",
            entry_id=f"difficulty:{slug}",
            amount=0,
            detail=detail,
        )

    mixed = [
        credit(1, "easy"),
        credit(2, "medium"),
        credit(3, "hard", amount=2),
        credit(4, "unlisted"),
        credit(5, ""),
        credit(6, "hard", day="2026-12-23"),
        credit(7, "hard", detail={"title_slug": "hard", "source": "tutor-theory"}),
        credit(8, "hard", entry_id="theory-done:u1", detail={"source": "x"}),
        {**credit(9, "hard"), "amount": 9},
        row("seen", entry_id="ac:10", detail={"title_slug": "hard"}),
    ]
    levels = [
        level("easy", "Easy"),
        level("medium", "Medium"),
        level("hard", "Hard"),
        {**level("unlisted", "Easy"), "detail": {"title_slug": "unlisted"}},
    ]
    return {"mixed": mixed, "levels": levels, "none": []}


def _decision(state: GateState, available: int, needed: int) -> GateDecision:
    balance = Balance(
        credits=available,
        charged=0,
        available=available,
        discounted=0,
        tampered=0,
        integrity_ok=True,
        unparsable=0,
    )
    return GateDecision(
        state=state,
        day=TODAY,
        cost=needed,
        balance=balance,
        debt=NO_DEBT,
        needed=needed,
        charge=None,
        reason="",
    )


def _progress(
    folder: Path, case: dict[str, object], now: datetime
) -> dict[str, object]:
    path, key = folder / "data" / "ledger.json", folder / "key"
    path.parent.mkdir(parents=True)
    if case["key"] is not None:
        key.write_text(str(case["key"]), encoding="utf-8")
    if case["ledger"] is not None:
        path.write_text(str(case["ledger"]), encoding="utf-8")
    _constants.DIFFICULTY_FILE = folder / "difficulty.json"
    if case["levels"] is not None:
        _constants.DIFFICULTY_FILE.write_text(str(case["levels"]), encoding="utf-8")
    state = next(one for one in GateState if one.value == case["state"])
    decision = _decision(state, int(str(case["available"])), int(str(case["needed"])))
    ledger = _ledger_io.load_ledger(path, key_file=key)
    weights = load_weights(key_file=key)
    hollow, filled = strip_counts(ledger, decision, key_file=key)
    wrote = []
    # A blocked write, then two that may go through.
    for blocked in case["blocked"], False, False:
        fresh = _ledger_io.load_ledger(path, key_file=key)
        if blocked:
            path.parent.chmod(0o500)
        try:
            wrote.append(apply_progress(fresh, decision, path, now=now, key_file=key))
        finally:
            path.parent.chmod(0o700)
    return {
        "earned": earned_today(ledger, day=TODAY, weights=weights),
        "plain": earned_today(ledger, day=TODAY, weights=None),
        "hollow": hollow,
        "filled": filled,
        "wrote": wrote,
        "file": path.read_text(encoding="utf-8") if path.exists() else None,
    }


def progress_rows() -> Iterator[dict[str, object]]:
    """Each state, count, ledger and key, in both zones."""
    with tempfile.TemporaryDirectory() as folder:
        key = Path(folder) / "key"
        key.write_bytes(KEY)
        files = _progress_files(key)
        texts = {name: json.dumps({"entries": rows}) for name, rows in files.items()}
        base: dict[str, object] = {
            "key": "secret",
            "ledger": texts["mixed"],
            "levels": texts["levels"],
            "state": GateState.LOCKED_INSUFFICIENT.value,
            "available": 2,
            "needed": 3,
            "blocked": False,
        }
        changes: list[dict[str, object]] = [{"state": one.value} for one in GateState]
        changes += [{"available": value} for value in (-4, 0, 40)]
        changes += [{"needed": 0}, {"levels": None}, {"levels": "{"}]
        changes += [{"key": None}, {"key": "other"}, {"blocked": True}]
        changes += [{"ledger": None}, {"ledger": "{"}]
        changes += [{"ledger": texts["none"], "available": value} for value in (-1, 1)]
        cases = [base | change for change in changes]
        for offset in OFFSETS:
            now = NOW.astimezone(timezone(timedelta(minutes=offset)))
            for number, case in enumerate(cases):
                home = Path(folder) / f"{offset}-{number}"
                rows = {"offset": offset} | case
                yield rows | {"out": _progress(home, case, now)}


def main() -> int:
    """Write the golden files of this group."""
    logging.disable(logging.CRITICAL)
    write_golden("harvest", harvest_rows())
    write_golden("solved_today", solved_rows())
    write_golden("gate_progress", list(progress_rows()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
