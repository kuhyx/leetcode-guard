#!/usr/bin/env python3
"""Write what the escape budgets, ledger counts and caches say, for Dart tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from dataclasses import asdict
from datetime import timedelta
import json
from pathlib import Path
import random
import sys
import tempfile
from unittest import mock

from dart_parity_study import TODAY, write_golden
from gatelock import EscapeDraft, EscapeTracker, _escape
from gatelock.log_integrity import compute_entry_hmac

from leetcode_guard import _escape_flow, _network_incident
from leetcode_guard._ledger import LedgerEntry
from leetcode_guard._ledger_io import Ledger
from leetcode_guard._status_extra import (
    gather_budget,
    gather_cache,
    gather_ledger_stats,
)

NOW = 1_798_113_600.5


def _entry(rng: random.Random, key: Path) -> object:
    """One use in the written history, sometimes unsigned, edited or odd."""
    entry: dict[str, object] = {"date": "2026-12-20", "severity": 1}
    entry["reason"] = rng.choice(["tired", "gorączka", "a \U0001f600"])
    signed = entry | {"hmac": compute_entry_hmac(entry, key_file=key)}
    return rng.choice([signed, signed, entry, signed | {"severity": 2}, 7, {}])


def _history(rng: random.Random, key: Path) -> str | None:
    """The history file of one case."""
    days: list[object] = [
        str(TODAY - timedelta(days=rng.randrange(-1, rng.choice([8, 31, 95]))))
        for _ in range(rng.randrange(5))
    ]
    if rng.random() < 0.3:
        odd = [7, "2026-12-5", "2026-02-31", "soon", "2026-12-24"]
        days += rng.sample(odd, rng.randrange(1, 4))
    entries = [_entry(rng, key) for _ in range(rng.choice([0, 1, 3, 12]))]
    text = json.dumps({"used_days": days, "justifications": entries})
    return rng.choice([text] * 12 + [None, "{", "[]", "{}"])


def _draft(rng: random.Random) -> EscapeDraft:
    """One use, about half of them good."""
    long = rng.choice(["ś" * 120, " " + "\U0001f600" * 120 + "\n"])
    return EscapeDraft(
        reason=rng.choice(["  LeetCode is down ", "zły dzień", "x", " "]),
        onset=rng.choice(["today", "at 9 ", "now", ""]),
        severity=rng.choice([1, 1, 1, 10, 0, 11]),
        description=rng.choice([long, long, long, "short", "é" * 119 + "  "]),
    )


def _budget(tracker: EscapeTracker) -> dict[str, object]:
    """The status of one tracker, with its line."""
    status = gather_budget(tracker, "Hatch")
    return asdict(status) | {"summary": status.summary}


def _escape_case(rng: random.Random, folder: Path) -> dict[str, object]:
    """One history, what it allows, and the file after one more use."""
    key = folder / "key"
    key.write_bytes(b"secret")
    path = folder / "history.json"
    text = _history(rng, key)
    if text is not None:
        path.write_text(text, encoding="utf-8")
    kind = rng.choice(["guard", "network"])
    module = _escape_flow if kind == "guard" else _network_incident
    has_key = rng.random() < 0.9
    tracker = module.build_tracker(path, key_file=key if has_key else folder / "no")
    waited = rng.choice([(0.0, 0.0), (0.0, 200.0), (-1.0, 0.0), (-1.0, 180.0)])
    draft = _draft(rng)
    complaint = tracker.validate(draft)
    row: dict[str, object] = {
        "file": text,
        "policy": kind,
        "key": has_key,
        "tampered": tracker.tampered,
        "before": _budget(tracker),
        "waited": waited,
        "offered": _escape_flow.is_offerable(
            tracker, elapsed_seconds=waited[0], unverifiable_seconds=waited[1]
        ),
        "draft": asdict(draft),
        "complaint": complaint,
    }
    if complaint is None:
        row["saved"] = tracker.record(draft)
        row["after"] = path.read_text(encoding="utf-8")
        row["recent"] = len(tracker.recent_justifications())
        row["budget"] = _budget(tracker)
    return row


def escapes() -> list[dict[str, object]]:
    """Random histories of both ways out."""
    rng = random.Random(20261225)
    rows = []
    with mock.patch.object(_escape, "_today_iso", lambda: str(TODAY)):
        for _ in range(90):
            with tempfile.TemporaryDirectory() as folder:
                rows.append(_escape_case(rng, Path(folder)))
    return rows


def ledgers() -> list[dict[str, object]]:
    """Random ledgers and their counts."""
    rng = random.Random(20261225)
    rows: list[dict[str, object]] = []
    for size in [0, 1, 3, *[rng.randrange(5, 40) for _ in range(20)]]:
        entries = []
        for number in range(size):
            day = str(TODAY - timedelta(days=rng.randrange(-1, 12)))
            entries.append(
                {
                    "entry_id": f"e{number}",
                    "kind": rng.choice(
                        ["credit"] * 4 + ["charge", "seen", "bootstrap"]
                    ),
                    "day": day if rng.random() < 0.95 else "2026-02-31",
                    "amount": rng.randrange(1, 5),
                    "detail": rng.choice([{}, {"title_slug": "a", "lang": "c"}]),
                }
            )
        ledger = Ledger()
        for one in entries:
            entry = LedgerEntry(created_at="", **one)
            ledger.entries[entry.entry_id] = entry
        limit = rng.choice([15, 3])
        stats = gather_ledger_stats(ledger, today=TODAY, limit=limit)
        rows.append({"entries": entries, "limit": limit, "stats": asdict(stats)})
    return rows


def caches() -> list[dict[str, object]]:
    """Cache files of every shape."""
    day = 86_400
    ages = [0, -5.0, day, day // 4, 3 * day // 4, 5 * day // 4, 0.15 * day, 7.77 * day]
    texts: list[str | None] = [None, "{", "[]", "{}", '{"rows": 3, "fetched_at": true}']
    texts += [json.dumps({"rows": [1, 2], "fetched_at": NOW - age}) for age in ages]
    rows: list[dict[str, object]] = []
    with tempfile.TemporaryDirectory() as folder:
        for number, text in enumerate(texts):
            path = Path(folder) / f"{number}.json"
            if text is not None:
                path.write_text(text, encoding="utf-8")
            status = gather_cache(path, "Pool", "rows", now=NOW)
            rows.append({"file": text, **asdict(status), "summary": status.summary})
    return rows


def main() -> int:
    """Write the golden files."""
    write_golden("escapes", escapes())
    write_golden("ledger_stats", ledgers())
    write_golden("caches", caches())
    return 0


if __name__ == "__main__":
    sys.exit(main())
