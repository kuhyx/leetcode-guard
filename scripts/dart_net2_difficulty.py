"""The difficulty-lookup half of ``dart_parity_net2.py``."""

from __future__ import annotations

from dataclasses import asdict
from datetime import UTC, datetime
import json
from typing import TYPE_CHECKING

from dart_net2_common import put, text_of
from dart_parity_study import write_golden

from leetcode_guard import _constants, _difficulty_negative, _difficulty_resolve
from leetcode_guard._leetcode import GraphQLResult

if TYPE_CHECKING:
    from pathlib import Path

NOW = datetime(2026, 12, 24, 11, 30, 1, 250, tzinfo=UTC)

MARK_FILES: list[str | None] = [
    None,
    "junk",
    "[1]",
    "{}",
    '{"a": 1, "b": 2.5, "c": true, "d": "3", "e": null, "f": -1}',
]


def mark_rows(folder: Path) -> None:
    path = folder / "marks.json"
    rows = []
    for text in MARK_FILES:
        put(path, text)
        marks = _difficulty_negative.load_unresolved(path)
        _difficulty_negative.save_unresolved(folder / "again.json", marks)
        rows.append({"file": text, "saved": text_of(folder / "again.json")})
    write_golden("net2_difficulty_marks", rows)
    ages = [-1.0, 0.0, 1.0, 86399.5, 86400.0, 90000.0]
    write_golden(
        "net2_difficulty_backoff",
        [
            [age, _difficulty_negative.is_backed_off({"a": 1e6 - age}, "a", now=1e6)]
            for age in ages
        ],
    )


def problem(slug: str, level: str) -> dict[str, object]:
    return {"titleSlug": slug, "title": slug, "difficulty": level, "acRate": 50}


def level_answer(level: object) -> dict[str, object]:
    return {"data": {"question": {"difficulty": level}}}


ANSWERS: dict[str, dict[str, object]] = {
    "easy": level_answer("Easy"),
    "medium": level_answer("Medium"),
    "hard": level_answer("Hard"),
    "gone": {"data": {"question": None}},
    "odd": level_answer("Extreme"),
    "none": level_answer(None),
    "number": level_answer(2),
    "empty": {"data": {}},
    "down": {"transport": "cannot reach"},
    "refused": {"errors": ["bad", "worse"]},
    "null": {},
}


def reply_to(slug: str) -> GraphQLResult:
    reply = ANSWERS.get(slug, {"data": {"question": None}})
    return GraphQLResult(
        data=reply.get("data"),
        errors=tuple(reply.get("errors", ())),
        transport_error=reply.get("transport"),
    )


def resolve_rows(folder: Path) -> None:
    key = folder / "key"
    key.write_bytes(b"secret")
    ledger = folder / "difficulty.json"
    pool = folder / "pool.json"
    marks = folder / "unresolved.json"
    _constants.DIFFICULTY_FILE = ledger
    _constants.POOL_CACHE_FILE = pool
    _constants.DIFFICULTY_UNRESOLVED_FILE = marks

    def row(slug: str, level: str) -> dict[str, object]:
        put(ledger, None)
        _difficulty_resolve.resolve_difficulties(
            [slug],
            post=lambda _q, _v: GraphQLResult(data={"question": {"difficulty": level}}),
            now=NOW,
            key_file=key,
        )
        return json.loads(ledger.read_text(encoding="utf-8"))["entries"][0]

    put(pool, None)
    put(marks, None)
    trusted = row("kept", "Hard")
    forged = {**row("hard", "Easy"), "hmac": "0" * 64}
    existing = json.dumps({"version": 1, "entries": [forged, trusted]})
    pooled = json.dumps(
        {
            "version": 1,
            "fetched_at": 1.0,
            "complete": True,
            "problems": [problem("pooled", "Medium"), problem("weird", "Unknown")],
        }
    )
    stamp = NOW.timestamp()
    fresh_marks = json.dumps({"gone": stamp - 10, "easy": stamp - 90000, "x": 1.0})
    every = list(ANSWERS)
    # (ledger, pool, marks, slugs, max_fetch)
    cases: list[tuple[str | None, str | None, str | None, list[str], int]] = [
        (None, None, None, [], 5),
        (existing, pooled, fresh_marks, ["kept"], 5),
        (None, pooled, None, ["pooled", "pooled", "easy"], 5),
        (existing, pooled, fresh_marks, ["hard", "kept", "gone", "easy"], 5),
        (None, pooled, None, ["weird"], 5),
        (None, None, None, every, 20),
        (None, None, None, every, 5),
        (None, None, fresh_marks, ["gone", "medium", "hard", "easy"], 1),
        (None, None, None, ["gone", "down"], 0),
        (None, "junk", "junk", ["hard", "down", "refused"], 5),
        (None, pooled, json.dumps({"pooled": stamp}), ["pooled"], 5),
    ]
    rows = []
    for before, pool_text, marks_text, slugs, max_fetch in cases:
        put(ledger, before)
        put(pool, pool_text)
        put(marks, marks_text)
        asked: list[str] = []

        def post(
            _query: str, variables: dict[str, object], asked: list[str] = asked
        ) -> GraphQLResult:
            asked.append(str(variables["titleSlug"]))
            return reply_to(asked[-1])

        result = _difficulty_resolve.resolve_difficulties(
            slugs, post=post, now=NOW, key_file=key, max_fetch=max_fetch
        )
        rows.append(
            {
                "ledger": before,
                "pool": pool_text,
                "marks": marks_text,
                "slugs": slugs,
                "maxFetch": max_fetch,
                "asked": asked,
                "answers": {slug: ANSWERS.get(slug) for slug in asked},
                "result": asdict(result),
                "ledgerAfter": text_of(ledger),
                "marksAfter": text_of(marks),
            }
        )
    write_golden(
        "net2_difficulty_resolve",
        [{"query": _difficulty_resolve.DIFFICULTY_QUERY, "cases": rows}],
    )
