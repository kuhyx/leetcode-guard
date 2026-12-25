#!/usr/bin/env python3
"""Write what the Python delayed step and ranking answer, for the Dart tests.

The second part of ``dart_parity_pool2.py``.
"""

from __future__ import annotations

from functools import partial
import json
from pathlib import Path
import random
import tempfile
from unittest import mock

from dart_parity_pool2 import DAY, FILES, entry
from dart_parity_study import write_golden

from leetcode_guard import (
    _constants,
    _curriculum,
    _delayed_checks,
    _delayed_plan,
    _delayed_seen,
    _phase_file,
    _theory,
)
from leetcode_guard._auth import AuthState
from leetcode_guard._curriculum import load_curriculum
from leetcode_guard._delayed_checks import load_delayed_checks
from leetcode_guard._delayed_plan import DelayedPlan, Offer
from leetcode_guard._delayed_sync import delayed_line
from leetcode_guard._leetcode import GraphQLResult
from leetcode_guard._ledger import sign
from leetcode_guard._ledger_io import Ledger, save_ledger
from leetcode_guard._pool_cache import CachedPool, write_cache
from leetcode_guard._pool_delayed import with_requeued, without_held
from leetcode_guard._pool_resolve import SolvedKnowledge, resolve_pool
from leetcode_guard._problem import Problem, parse_problem, rank_pool


NOW = 30 * DAY


def patches(root: Path) -> list[object]:
    """Point every file the delayed step reads into ``root``."""
    return [
        mock.patch.object(_constants, "LEDGER_FILE", root / "ledger.json"),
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
    ]


def sync(home: Path) -> list[dict[str, object]]:
    """Return the line and the record of each run."""
    key = home / "key"
    key.write_bytes(b"secret")
    offered = {"kind": "requeue", "unit": "old", "offered_at": 6.0}
    solved = offered | {"accepted_submission_id": "0", "solved_at": 7.0}
    rows: list[dict[str, object]] = []
    for number, (files, record) in enumerate(
        (
            (FILES, None),
            (FILES, {"a": offered, "b": offered}),
            (FILES, {"a": solved, "b": offered}),
            ({}, None),
        )
    ):
        root = home / f"sync{number}"
        root.mkdir()
        if record is not None:
            files = files | {"seen.json": json.dumps({"checks": record})}
        for path, text in files.items():
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text(text, encoding="utf-8")
        ledger = Ledger()
        for one in (entry("ac:1", "k", "1"), entry("ac:2", "a", "100")):
            ledger.entries[one.entry_id] = sign(one, key_file=key)
        save_ledger(root / "ledger.json", ledger)
        files = files | {"ledger.json": (root / "ledger.json").read_text("utf-8")}
        patched = patches(root)
        for one_patch in patched:
            one_patch.start()
        runs = []
        for _ in range(2):
            line = delayed_line(clock=lambda: 30 * DAY, key_file=key)
            target = root / "seen.json"
            text = target.read_text("utf-8") if target.exists() else None
            runs.append({"line": line, "seen": text})
        for one_patch in patched:
            one_patch.stop()
        rows.append({"files": files, "now": 30 * DAY, "runs": runs})
    return rows


def problem(row: list[object]) -> Problem:
    """Return a problem from ``[slug, difficulty, rate, paid, status]``."""
    slug, difficulty, rate, paid, status = row
    return Problem(
        frontend_id="",
        title=slug,
        title_slug=slug,
        difficulty=difficulty,
        ac_rate=rate,
        paid_only=paid,
        status=status,
        topics=(),
    )


def ranking() -> list[dict[str, object]]:
    """Return the order of many small pools, with and without a key."""
    dice = random.Random(7)
    rows: list[dict[str, object]] = []
    for number in range(60):
        easy = ("Easy",) if number % 2 else ()
        pool = [
            [
                f"p{i}",
                dice.choice((*easy, "Medium", "Hard", "Odd")),
                dice.choice((0.0, 40.5, 60.0)),
                dice.random() < 0.15,
                dice.choice((None, None, "ac", "notac")),
            ]
            for i in range(dice.randrange(9))
        ]
        keys = {
            row[0]: [dice.randrange(2), dice.randrange(2), dice.randrange(3)]
            for row in pool
        }
        solved = [row[0] for row in pool if dice.random() < 0.2]
        held = [row[0] for row in pool if dice.random() < 0.15]
        requeued = [row[0] for row in pool if dice.random() < 0.4]
        offers = [[slug, "requeue", float(i)] for i, slug in enumerate(requeued)]
        offers += [["twin", "twin", 1.0], ["p0", "twin", 2.0]]
        plan = DelayedPlan(
            offers=tuple(Offer(s, k, "u", at) for s, k, at in offers),
            held=frozenset(held),
        )
        for keyed in (False, True):
            key = (lambda p, table=keys: tuple(table[p.title_slug])) if keyed else None
            problems = [problem(row) for row in pool]
            ranked = rank_pool(problems, solved_slugs=frozenset(solved), block=key)
            kept = without_held(ranked, plan)
            back, shown = with_requeued(kept, problems, plan, key)
            rows.append(
                {
                    "pool": pool,
                    "keys": keys if keyed else None,
                    "solved": solved,
                    "held": held,
                    "offers": offers,
                    "ranked": [p.title_slug for p in ranked],
                    "kept": [p.title_slug for p in kept],
                    "back": [p.title_slug for p in back],
                    "shown": [list(pair) for pair in shown],
                }
            )
    return rows


PROBLEMS = [
    ["two-sum", "Easy", 50.0, "array"],
    ["k", "Easy", 60.0, "string"],
    ["a", "Easy", 40.0, "array"],
    ["h", "Easy", 90.0, "dp"],
    ["rev", "Easy", 60.0, "string"],
    ["climb", "Easy", 70.0, "dp"],
    ["b", "Medium", 40.0, "string"],
    ["merge", "Medium", 40.0, "array"],
    ["word", "Hard", 30.0, "dp"],
]


def listing(rows: list[list[object]]) -> list[dict[str, object]]:
    """Return the rows of the problem list LeetCode sends."""
    return [
        {
            "titleSlug": slug,
            "difficulty": difficulty,
            "acRate": rate,
            "title": slug.title(),
            "frontendQuestionId": str(number),
            "paidOnly": False,
            "status": None,
            "topicTags": [{"slug": tag}],
        }
        for number, (slug, difficulty, rate, tag) in enumerate(rows)
    ]


ORDER_FILES = FILES | {
    "curriculum.json": json.dumps(
        {
            "units": [
                {
                    "id": "u1",
                    "tags": ["string"],
                    "tutor": {"subject": "s", "modules": ["n"]},
                },
                {
                    "id": "u2",
                    "tags": ["array"],
                    "tutor": {"subject": "s", "modules": ["m"]},
                },
                {"id": "u3", "tags": ["dp"]},
            ]
        }
    ),
    "tutor/log.jsonl": FILES["tutor/log.jsonl"] + '{"k":"taught","s":"s","c":"c2"}\n',
    "tutor/subjects/s/cards.json": '{"c2":{"module":"m"},"c3":{"module":"n"}}',
}


def poster(spec: dict[str, object]) -> object:
    """Return the network ``spec`` describes: the list pages, then statuses."""
    if spec is None:
        return None

    def post(_query: str, variables: dict[str, object]) -> GraphQLResult:
        slug = variables.get("titleSlug")
        if slug is not None:
            if spec.get("offline"):
                return GraphQLResult(None, (), "network error: refused")
            status = "ac" if slug in spec.get("ac", []) else None
            return GraphQLResult({"question": {"status": status}}, (), None)
        page = spec["pages"][min(variables["skip"], len(spec["pages"]) - 1)]
        if page is None:
            return GraphQLResult(None, (), "network error: refused")
        return GraphQLResult({"problemsetQuestionList": page}, (), None)

    return post


def cache_text(
    key: Path, age: float, *, complete: bool, signed: bool, rows: list[list[object]]
) -> str:
    """Return a cache file written ``age`` seconds before ``NOW``."""
    target = key.parent / "made.json"
    pool = CachedPool(
        problems=tuple(parse_problem(row) for row in listing(rows)),
        fetched_at=NOW - age,
        complete=complete,
    )
    write_cache(target, pool, key_file=key)
    text = target.read_text("utf-8")
    return text if signed else text.replace('"hmac": "', '"hmac": "0')


def scenarios(key: Path) -> list[dict[str, object]]:
    """Return every run to make."""
    full = {"total": len(PROBLEMS), "questions": listing(PROBLEMS)}
    part = {"total": 99, "questions": listing(PROBLEMS[:4])}
    made = partial(cache_text, key, rows=PROBLEMS[1:])
    caches = [
        None,
        made(60.0, complete=True, signed=True),
        made(8 * DAY, complete=True, signed=True),
        made(60.0, complete=True, signed=False),
        made(7200.0, complete=False, signed=True),
        made(-60.0, complete=True, signed=True),
        "{",
    ]
    posts = [
        None,
        {"pages": [full]},
        {"pages": [part, None], "ac": ["k"]},
        {"pages": [None], "offline": True},
    ]
    base = {"files": ORDER_FILES, "solved": [], "limit": 14, "ledger": False}
    runs = [base | {"cache": c, "post": p} for c in caches for p in posts]
    good = caches[1]
    everything = [row[0] for row in PROBLEMS if row[1] == "Easy"]
    for solved in ([], ["two-sum", "k"], everything, [r[0] for r in PROBLEMS]):
        for limit in (1, 3, 14):
            runs += [
                base
                | {
                    "cache": good,
                    "post": post,
                    "solved": solved,
                    "limit": limit,
                    "ledger": True,
                }
                for post in (None, {"pages": [full], "ac": ["two-sum", "rev"]})
            ]
    for files in ({}, FILES, ORDER_FILES | {"curriculum.json": "{"}):
        runs.append(base | {"cache": good, "post": None, "files": files})
    return runs


def resolve(home: Path) -> list[dict[str, object]]:
    """Return what each run resolves to."""
    key = home / "key"
    key.write_bytes(b"secret")
    rows: list[dict[str, object]] = []
    for number, run in enumerate(scenarios(key)):
        root = home / f"resolve{number}"
        root.mkdir()
        files = dict(run["files"])
        if run["cache"] is not None:
            files["pool.json"] = run["cache"]
        for path, text in files.items():
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text(text, encoding="utf-8")
        ledger = Ledger()
        for one in (entry("ac:1", "k", "1"), entry("ac:2", "a", "1")):
            ledger.entries[one.entry_id] = sign(one, key_file=key)
        save_ledger(root / "ledger.json", ledger)
        knowledge = SolvedKnowledge(
            auth=AuthState(cookies=None, note="auth note"),
            slugs=frozenset(run["solved"]),
            verify_limit=run["limit"],
            key_file=key,
            ledger=ledger if run["ledger"] else None,
        )
        with (
            mock.patch.object(_curriculum, "CURRICULUM_FILE", root / "curriculum.json"),
            mock.patch.object(
                _delayed_checks, "DELAYED_CHECKS_FILE", root / "checks.json"
            ),
            mock.patch.object(_theory, "TUTOR_DATA_DIR", root / "tutor"),
            mock.patch.object(_phase_file, "PHASE_FILE", root / "phase.json"),
            mock.patch.object(_delayed_seen, "DELAYED_SEEN_FILE", root / "seen.json"),
        ):
            found = resolve_pool(
                poster(run["post"]), root / "pool.json", now=NOW, solved=knowledge
            )
        cache = root / "pool.json"
        rows.append(
            run
            | {
                "files": files,
                "ledger_text": (root / "ledger.json").read_text("utf-8"),
                "problems": [p.title_slug for p in found.problems],
                "source": found.source,
                "notes": list(found.notes),
                "blocks": found.blocks is not None,
                "delayed": [list(pair) for pair in found.delayed],
                "windows": [
                    [p.title_slug for p in found.window(n)] for n in (0, 1, 2, 4, 20)
                ],
                "written": cache.read_text("utf-8") if cache.exists() else None,
            }
        )
    return rows


def main() -> None:
    """Write every golden file of this script."""
    with tempfile.TemporaryDirectory() as folder:
        write_golden("delayed_sync", sync(Path(folder)))
    write_golden("pool_rank", ranking())
    with tempfile.TemporaryDirectory() as folder:
        write_golden("pool_resolve", resolve(Path(folder)))


if __name__ == "__main__":
    main()
