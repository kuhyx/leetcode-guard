#!/usr/bin/env python3
"""Write what the Python solve times, report and attempts line answer.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from datetime import UTC, datetime
import json
from pathlib import Path
import random
import re
import tempfile
from unittest import mock

from dart_parity_study import write_golden

from leetcode_guard import (
    _attempt_line,
    _attempt_paths,
    _attempt_report,
    _attempt_slugs,
    _attempt_store,
    _curriculum,
    _flagged_cli,
    _theory,
)
from leetcode_guard._attempt_queries import RecentSubmission

# 2026-12-24 12:00 UTC: near noon, so every zone agrees on the day.
NOON = 1798113600
DAY = 86400
SLUGS = ["two-sum", "bit-trick", "tree-walk", "plain-scan", "zig"]
STAMP = re.compile(r"\d{4}-\d\d-\d\dT[\d:.]+[+-]\d\d:\d\d")


def _day(at: int) -> str:
    return datetime.fromtimestamp(at, tz=UTC).date().isoformat()


def _ledger(rows: list[tuple[str, str, dict[str, str]]]) -> str:
    entries = {
        entry_id: {
            "entry_id": entry_id,
            "kind": kind,
            "day": "2026-12-24",
            "created_at": "2026-12-24T12:00:00+00:00",
            "amount": 1,
            "device": "pc",
            "detail": detail,
        }
        for entry_id, kind, detail in rows
    }
    return json.dumps({"version": 1, "entries": list(entries.values())})


def _attempts(records: list[dict[str, object]]) -> str:
    keyed = {f"{r['day']}|{r['slug']}": r for r in records}
    return json.dumps({"version": 1, "records": keyed})


def _credit(number: int, slug: str, at: object, kind: str = "credit") -> tuple:
    detail = {"title_slug": slug, "submitted_at": str(at)}
    return (f"ac:{number}", kind, detail)


def _random_record(rng: random.Random, slug: str, back: int) -> dict[str, object]:
    start = NOON - back * DAY - rng.randrange(3000)
    beats, at = [], start
    for _ in range(rng.choice([0, 1, 3, 12, 30])):
        at += rng.choice([0, 1, 60, 299, 300, 301, 4000])
        beats.append([at, rng.choice(["description", "editorial", "solutions", "x"])])
    subs = {
        str(rng.randrange(10**6)): {
            "status": rng.choice(["Accepted", "Wrong Answer", "Runtime Error"]),
            "at": start + rng.randrange(2000),
        }
        for _ in range(rng.choice([0, 0, 1, 4]))
    }
    record: dict[str, object] = {
        "day": _day(start),
        "slug": slug,
        "beats": beats,
        "submissions": subs,
    }
    theory = rng.choice([None, "done", "done", "none", "pending"])
    if theory is not None:
        record["theory_at_solve"] = theory
    return record


def report_cases() -> list[tuple[str, str, list[str]]]:
    """Ledger text, attempts text and reviewed slugs."""
    empty = (_ledger([]), _attempts([]), [])
    odd = [
        _credit(1, "", NOON),
        _credit(2, "two-sum", "x"),
        _credit(3, "two-sum", -5),
        _credit(4, "two-sum", ""),
        _credit(5, "zig", NOON, "seen"),
        ("ac:6", "credit", {}),
    ]
    cases = [empty, (_ledger(odd), _attempts([]), [])]
    for seed in range(14):
        rng = random.Random(seed)
        earned = [
            _credit(n, rng.choice(SLUGS), NOON - rng.choice([0, 1, 27, 29]) * DAY)
            for n in range(rng.randrange(1, 9))
        ]
        records = [
            _random_record(rng, rng.choice(SLUGS), rng.choice([0, 1, 27, 29]))
            for _ in range(rng.randrange(14))
        ]
        cases.append((_ledger(earned), _attempts(records), SLUGS[: seed % 3]))
    # Shares that fall exactly between two percents.
    for fast in (1, 3, 5):
        slugs = [f"s{n}" for n in range(8)]
        earned = [_credit(n, slug, NOON) for n, slug in enumerate(slugs)]
        records = [
            {
                "day": _day(NOON),
                "slug": slug,
                "beats": [
                    [NOON - 90 - 300 * k, "editorial"]
                    for k in range(1 if n < fast else 6)
                ],
                "submissions": {},
                "theory_at_solve": "done",
            }
            for n, slug in enumerate(slugs)
        ]
        cases.append((_ledger(earned), _attempts(records), []))
    return cases


def report_rows() -> list[dict[str, object]]:
    """The report, its printed lines and its printed JSON, times left out."""
    rows: list[dict[str, object]] = []
    now = datetime.fromtimestamp(NOON + 3600, tz=UTC)
    for ledger, attempts, cleared in report_cases():
        with tempfile.TemporaryDirectory() as folder:
            book, store = Path(folder, "ledger.json"), Path(folder, "attempts.json")
            book.write_text(ledger)
            store.write_text(attempts)
            with (
                mock.patch.object(_attempt_paths, "ATTEMPTS_FILE", store),
                mock.patch.object(_attempt_report._constants, "LEDGER_FILE", book),
            ):
                report = _attempt_report.load_report(
                    now=now, cleared=frozenset(cleared)
                )
        printed = [_flagged_cli.flagged_line(row) for row in report["flagged"]]
        printed.append(_flagged_cli.summary_line(report))
        rows.append(
            {
                "ledger": ledger,
                "attempts": attempts,
                "cleared": cleared,
                "now": NOON + 3600,
                "json": STAMP.sub("T", json.dumps(report, sort_keys=True, indent=2)),
                "printed": printed,
            }
        )
    return rows


def _problem(slug: object, topic: str) -> dict[str, object]:
    return {
        "titleSlug": slug,
        "difficulty": "Easy",
        "acRate": 50.0,
        "frontendQuestionId": "1",
        "title": "T",
        "paidOnly": False,
        "status": None,
        "topicTags": [{"slug": topic}],
    }


def _pool(problems: object) -> str:
    return json.dumps(
        {"version": 1, "fetched_at": 2.0**31, "complete": True, "problems": problems}
    )


POOL = _pool(
    [
        _problem("bit-trick", "bit"),
        _problem("tree-walk", "tree"),
        _problem("plain-scan", "array"),
        _problem("", "array"),
    ]
)
CURRICULUM = json.dumps(
    {
        "units": [
            {"id": "scans", "tags": ["array"]},
            {
                "id": "bits",
                "tags": ["bit"],
                "tutor": {"subject": "algo", "modules": ["bits"]},
            },
            {
                "id": "trees",
                "tags": ["tree"],
                "tutor": {"subject": "algo", "modules": ["dfs"]},
            },
        ]
    }
)
CARDS = json.dumps(
    {"xor": {"module": "bits", "suspended": False}, "pre": {"module": "dfs"}}
)
TAUGHT = json.dumps({"dev": "d", "eid": "e", "k": "taught", "s": "algo", "c": "xor"})


def slug_rows() -> list[dict[str, object]]:
    """What each pool file holds, as far as a heartbeat cares."""
    texts = [None, "", "[]", "{}", POOL, _pool([]), _pool(3), _pool([1, "a"])]
    rows: list[dict[str, object]] = []
    for text in texts:
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder, "pool_cache.json")
            if text is not None:
                path.write_text(text)
            found = _attempt_slugs.SlugIndex(path).current()
        slugs = None if found is None else sorted(found)
        rows.append({"file": text, "slugs": slugs})
    return rows


def line_cases() -> list[dict[str, object]]:
    """Files, the clock and what the fetch would say."""
    credits = [
        _credit(1, "bit-trick", NOON - 100),
        _credit(2, "tree-walk", NOON - 90),
        _credit(3, "plain-scan", NOON - 80),
        _credit(4, "unheard-of", NOON - 70),
        _credit(5, "bit-trick", NOON - 50),
        _credit(6, "two-sum", NOON - 3 * DAY),
        _credit(7, "zig", "x"),
        ("seed:1", "credit", {"title_slug": "zig", "submitted_at": str(NOON)}),
    ]
    beat = {
        "day": _day(NOON),
        "slug": "two-sum",
        "beats": [[NOON, "description"]],
        "submissions": {},
    }
    rows = [
        ["1", "two-sum", "Wrong Answer", NOON - 5],
        ["2", "bit-trick", "Accepted", NOON],
    ]
    base: dict[str, object] = {
        "ledger": _ledger(credits),
        "pool": POOL,
        "curriculum": CURRICULUM,
        "cards": CARDS,
        "log": TAUGHT + "\n",
        "attempts": _attempts([beat]),
        "now": NOON + 60,
        "rows": rows,
    }
    changes: list[dict[str, object]] = [
        {},
        {"now": NOON + 119},
        {"now": NOON + 120},
        {"rows": None},
        {"rows": []},
        {"rows": rows[:1], "ledger": _ledger([])},
        {"ledger": _ledger(credits[:1])},
        {"attempts": None},
        {"attempts": "broken"},
        {"pool": None},
        {"curriculum": None},
        {"cards": None},
        {"log": None},
        {"now": NOON + 2 * DAY},
    ]
    return [{**base, **change} for change in changes]


def _run_line(case: dict[str, object], root: Path) -> dict[str, object]:
    files = {
        "ledger": root / "ledger.json",
        "pool": root / "pool_cache.json",
        "curriculum": root / "curriculum.json",
        "cards": root / "tutor" / "subjects" / "algo" / "cards.json",
        "log": root / "tutor" / "log.jsonl",
        "attempts": root / "attempts.json",
    }
    for name, path in files.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        if case[name] is not None:
            path.write_text(str(case[name]))
    found = case["rows"]
    recent = None if found is None else [RecentSubmission(*row) for row in found]
    with (
        mock.patch.object(_attempt_paths, "ATTEMPTS_FILE", files["attempts"]),
        mock.patch.object(_attempt_line, "LEDGER_FILE", files["ledger"]),
        mock.patch.object(_attempt_line, "POOL_CACHE_FILE", files["pool"]),
        mock.patch.object(_curriculum, "CURRICULUM_FILE", files["curriculum"]),
        mock.patch.object(_theory, "TUTOR_DATA_DIR", root / "tutor"),
    ):
        said = _attempt_line.attempts_line(
            clock=lambda: float(case["now"]), fetch=lambda: recent
        )
    after = files["attempts"]
    text = after.read_text() if after.exists() else None
    return {**case, "said": said, "after": text}


def line_rows() -> list[dict[str, object]]:
    """Each run's line and the file it leaves."""
    rows: list[dict[str, object]] = []
    for case in line_cases():
        with tempfile.TemporaryDirectory() as folder:
            rows.append(_run_line(case, Path(folder)))
    return rows


def main() -> None:
    """Write the golden files."""
    write_golden("histc_report", report_rows())
    write_golden("histc_slugs", slug_rows())
    write_golden("histc_line", line_rows())


if __name__ == "__main__":
    main()
