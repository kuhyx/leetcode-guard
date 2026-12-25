#!/usr/bin/env python3
"""Write what the Python pool modules answer, for the Dart port's tests.

The part of ``dart_parity.py`` for the live solved-check, the sign-in, the pool
fetch, the twins and the delayed re-solve gate. No network: each answer is
scripted.
"""

from __future__ import annotations

import contextlib
import io
import json
from pathlib import Path
import stat
import sys
import tempfile
from unittest import mock

from dart_parity_study import write_golden

from leetcode_guard import _login
from leetcode_guard._delayed_checks import DelayedChecks, load_delayed_checks
from leetcode_guard._delayed_gate import gate_opened_at
from leetcode_guard._leetcode import GraphQLResult
from leetcode_guard._live_solved import check_solved, parse_status
from leetcode_guard._pool_cache import CachedPool
from leetcode_guard._pool_fetch import fetch_pool
from leetcode_guard._pool_notes import ledger_note, refresh_failed_note, stale_note
from leetcode_guard._pool_verify import live_note, verify_live
from leetcode_guard._problem import Problem
from leetcode_guard._twins import read_twins


def answer(spec: dict[str, object]) -> GraphQLResult:
    """Return the scripted answer ``spec`` describes."""
    return GraphQLResult(
        data=spec.get("data"),
        errors=tuple(spec.get("errors", ())),
        transport_error=spec.get("transport"),
    )


def status(value: object) -> dict[str, object]:
    """Return the answer for a question with ``value`` as its status."""
    return {"data": {"question": {"status": value}}}


STATUSES = {
    "done": status("ac"),
    "done2": status("ac"),
    "tried": status("notac"),
    "fresh": status(None),
    "empty": status(""),
    "number": status(1),
    "bare": {"data": {"question": {}}},
    "gone": {"data": {"question": None}},
    "list": {"data": {"question": []}},
    "nodata": {},
    "rejected": {"errors": ["one", "two"]},
    "offline": {"transport": "network error: refused"},
}


def post(_query: str, variables: dict[str, object]) -> GraphQLResult:
    """Answer the status query for one slug."""
    return answer(STATUSES[variables["titleSlug"]])


def live() -> list[dict[str, object]]:
    """Return what the live check makes of each list of slugs."""
    rows: list[dict[str, object]] = [{"answers": STATUSES}]
    rows += [
        {"data": s.get("data"), "status": parse_status(s.get("data"))}
        for s in STATUSES.values()
    ]
    lists = [
        [],
        *([slug] for slug in STATUSES),
        list(STATUSES),
        ["offline", "gone"],
        ["done", "done2"],
        ["done", "done"],
    ]
    for slugs in lists:
        found = check_solved(post, slugs)
        rows.append(
            {
                "slugs": slugs,
                "solved": sorted(found.solved),
                "counts": [found.checked, found.recognised, found.attempted],
                "complete": found.complete,
                "signedIn": found.signed_in,
                "note": live_note(found),
            }
        )
    ranked_lists = [
        [],
        list(STATUSES),
        ["done", "tried", "done2", "fresh", "offline"],
        ["offline", "gone", "done", "tried"],
        ["done", "done2"],
        ["done", "offline", "done2", "rejected", "tried", "fresh"],
    ]
    for slugs in ranked_lists:
        ranked = [
            Problem(slug, slug, slug, "Easy", 1.0, paid_only=False, status=None)
            for slug in slugs
        ]
        for limit in (0, 1, 2, 3, 20):
            for asking in (True, False):
                kept, found = verify_live(
                    ranked, post=post if asking else None, limit=limit
                )
                rows.append(
                    {
                        "ranked": slugs,
                        "limit": limit,
                        "asking": asking,
                        "kept": [p.title_slug for p in kept],
                        "solved": sorted(found.solved),
                        "counts": [found.checked, found.recognised, found.attempted],
                        "note": live_note(found),
                    }
                )
    return rows


LOGINS = [
    ([], 200, ""),
    (["s\n"], 200, ""),
    (["\n", "c\n"], 200, ""),
    ([" s \n", "  \n"], 200, ""),
    ([" sess \n", "\tcsrf\n"], 200, '{"data":{"question":{"status":"ac"}}}'),
    (["s", "c"], 200, '{"data":{"question":{"status":"notac"}}}'),
    (['a"b\\c', "c"], 200, '{"data":{"question":{"status":"ac"}}}'),
    (["s", "c"], 200, '{"data":{"question":{"status":null}}}'),
    (["s", "c"], 200, '{"data":{"question":null}}'),
    (["s", "c"], 200, '{"errors":[{"message":"one"},{"message":"two"}]}'),
    (["s", "c"], 403, "no"),
]


class FakeResponse:
    """The two things the client reads of a response."""

    def __init__(self, code: int, body: str) -> None:
        """Answer ``code`` with the text ``body``."""
        self.status_code = code
        self.body = body

    def json(self) -> object:
        """Read the body as ``requests`` does."""
        return json.loads(self.body)


def logins() -> list[dict[str, object]]:
    """Return what each login prints and leaves on disk."""
    rows: list[dict[str, object]] = []
    for typed, code, body in LOGINS:
        session = mock.Mock()
        session.post.return_value = FakeResponse(code, body)
        lines = iter(typed)
        out = io.StringIO()
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "sub" / "cookies.json"
            with (
                mock.patch.object(_login, "build_session", return_value=session),
                contextlib.redirect_stdout(out),
            ):
                saved = _login.login(path, timeout=1, reader=lambda: next(lines, ""))
            file = path.read_text(encoding="utf-8") if path.exists() else None
            mode = stat.S_IMODE(path.stat().st_mode) if path.exists() else None
            printed = out.getvalue().replace(str(path), "PATH")
        rows.append(
            {
                "typed": typed,
                "code": code,
                "body": body,
                "saved": saved,
                "printed": printed,
                "file": file,
                "mode": mode,
            }
        )
    return rows


def row(slug: object) -> dict[str, object]:
    """Return one row of the problem list."""
    return {"titleSlug": slug, "acRate": 50.5, "difficulty": "Easy"}


def page(slugs: list[object], total: object = None) -> dict[str, object]:
    """Return the answer carrying one page."""
    listing: dict[str, object] = {"questions": [row(s) for s in slugs]}
    if total is not None:
        listing["total"] = total
    return {"data": {"problemsetQuestionList": listing}}


FETCHES = [
    [page(["a", "b"], 3), page(["c"], 3)],
    [page(["a", "b"], 2)],
    [page(["a", "b"]), page(["c"]), page([])],
    [page(["a", ""], True), page(["b"], 2.0), page([], "9")],
    [page(["a"], 9), page(["b"], 1)],
    [page(["a"], 9), {"transport": "HTTP 500"}],
    [page(["a"], 9), {"errors": ["one", "two"]}],
    [page(["a"], 9), {}],
    [{"data": {}}],
    [{"data": {"problemsetQuestionList": []}}],
    [{"data": {"problemsetQuestionList": {"total": 4, "questions": "no"}}}],
    [page(["a"], 99), page(["b"], 99), page(["c"], 99), page(["d"], 99)],
]


def fetches() -> list[dict[str, object]]:
    """Return what each run of pages is fetched as, and the notes."""
    rows: list[dict[str, object]] = []
    for script in FETCHES:
        answers = iter(script)
        asked: list[object] = []

        def paged(_query: str, variables: dict[str, object]) -> GraphQLResult:
            asked.append(variables)
            return answer(next(answers))

        got = fetch_pool(paged, page_size=2, max_pages=3)
        rows.append(
            {
                "script": script,
                "asked": asked,
                "slugs": [p.title_slug for p in got.problems],
                "total": got.total,
                "complete": got.complete,
                "reason": got.reason,
                "note": refresh_failed_note(got.reason),
            }
        )
    for age in (-90000.0, -1.0, 0.0, 86399.9, 86400.0, 172799.0, 172800.0, 1e6):
        cached = CachedPool((), 1000.0, complete=True)
        rows.append({"age": age, "stale": stale_note(cached, now=1000.0 + age)})
    rows += [{"count": n, "ledger": ledger_note(n)} for n in (0, 1, 2)]
    return rows


def pair(keep: object, hold: object) -> dict[str, object]:
    """Return one twin entry."""
    return {"keep": keep, "hold": hold}


COVERAGE = [
    None,
    "",
    "{",
    "[]",
    "null",
    "{}",
    json.dumps({"m": 1, "n": {"twins": 2}, "o": {"twins": []}, "p": []}),
    json.dumps(
        {
            "z": {
                "twins": [
                    pair("a", "b"),
                    pair("", "b"),
                    pair("a", ""),
                    3,
                    pair(1, "b"),
                    {"keep": "a"},
                    pair("c", "d"),
                ]
            },
            "a": {"twins": [pair("\u0142", "f")], "more": 1},
        }
    ),
]


def twins() -> list[dict[str, object]]:
    """Return the pairs each set of coverage files holds."""
    rows: list[dict[str, object]] = []
    cases = [(["s"], {"s": text}) for text in COVERAGE]
    cases += [
        ([], {}),
        (["b", "a", "b", "gone"], {"a": COVERAGE[-1], "b": COVERAGE[-1]}),
    ]
    for subjects, files in cases:
        with tempfile.TemporaryDirectory() as folder:
            for subject, text in files.items():
                if text is None:
                    continue
                path = Path(folder) / "subjects" / subject / "coverage.json"
                path.parent.mkdir(parents=True)
                path.write_text(text, encoding="utf-8")
            found = read_twins(subjects, Path(folder))
        rows.append(
            {
                "subjects": subjects,
                "files": files,
                "twins": [[t.keep, t.hold, t.module] for t in found],
            }
        )
    return rows


CHECKS = {
    "unit": "u",
    "subject": "s",
    "module": "m",
    "slugs": ["a", "b"],
    "gate_cards": ["c1"],
}


def checks() -> list[dict[str, object]]:
    """Return how each delayed-checks file is read."""
    texts = [
        None,
        "",
        "{",
        "[]",
        "7",
        "{}",
        json.dumps(CHECKS),
        json.dumps(CHECKS | {"version": 9}),
    ]
    for name in ("unit", "subject", "module"):
        texts += [json.dumps(CHECKS | {name: odd}) for odd in ("", 1, None)]
    for name in ("slugs", "gate_cards"):
        texts += [
            json.dumps(CHECKS | {name: odd})
            for odd in (None, [], "a", ["a", ""], ["a", 1], ["a", "a"])
        ]
    rows: list[dict[str, object]] = []
    for text in texts:
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "delayed_checks.json"
            if text is not None:
                path.write_text(text, encoding="utf-8")
            got = load_delayed_checks(path)
        rows.append(
            {
                "file": text,
                "checks": None
                if got is None
                else [
                    got.unit,
                    got.subject,
                    got.module,
                    list(got.slugs),
                    list(got.gate_cards),
                ],
            }
        )
    return rows


def review(card: object, rev: object, at: object, **more: object) -> str:
    """Return one line of the tutor's log."""
    event = {"k": "review", "s": "s", "c": card, "rev": rev, "at": at}
    return json.dumps(event | more)


CARDS = json.dumps({"c1": {"rev": 2}, "c2": {}})
LOG = "\n".join(
    [
        review("c1", 1, 1000),
        review("c1", 2, 5000),
        review("c1", 3, 4500.5),
        review("c2", 1, 7000),
        review("c2", 1, 9000),
    ]
)


def gates() -> list[dict[str, object]]:
    """Return when the gate opened for each pair of files."""
    good = [review("c1", 2, 4000), review("c2", 1, 3000)]
    odd = [
        "",
        "  \t\r\x0b\x0c",
        "{",
        "[]",
        "3",
        "\ufeff" + review("c2", 1, 1),
        review("c2", 1, 1, k="other"),
        review("c2", 1, 1, s="t"),
        review(2, 1, 1),
        review("c2", True, 1),
        review("c2", 1.0, 1),
        review("c2", "1", 1),
        review("c2", 1, True),
        review("c2", 1, "1"),
        review("c2", 1, None),
        review("c9", 1, 1),
    ]
    files: list[tuple[str | None, str | None]] = [
        (CARDS, LOG),
        (CARDS, "\n".join(good + odd) + "\n"),
        (CARDS, "\r\n".join(good)),
        (CARDS, ""),
        (CARDS, None),
        (None, LOG),
        (None, None),
        ("{", LOG),
        ("[]", LOG),
        ("null", LOG),
        ("{}", LOG),
        (CARDS, good[0]),
        (CARDS, good[1]),
        (CARDS, "\n".join([review("c1", 2, -5000), review("c2", 1, -1)])),
    ]
    cards: list[object] = [
        1,
        {"suspended": True},
        {"suspended": "true"},
        {"rev": None},
        {"rev": True},
        {"rev": 1.0},
        {"rev": "1"},
        {"rev": 3},
        {"rev": 0},
    ]
    files += [(json.dumps({"c1": {"rev": 2}, "c2": c}), LOG) for c in cards]
    checks = DelayedChecks("u", "s", "m", ("a",), ("c1", "c2"))
    rows: list[dict[str, object]] = []
    for card_text, log_text in files:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "subjects" / "s").mkdir(parents=True)
            if card_text is not None:
                (root / "subjects" / "s" / "cards.json").write_text(
                    card_text, encoding="utf-8"
                )
            if log_text is not None:
                (root / "log.jsonl").write_bytes(log_text.encode("utf-8"))
            opened = gate_opened_at(checks, root)
        rows.append({"cards": card_text, "log": log_text, "opened": opened})
    return rows


def main() -> int:
    """Write every golden file of the pool modules."""
    write_golden("pool_live", live())
    write_golden("pool_login", logins())
    write_golden("pool_fetch", fetches())
    write_golden("pool_twins", twins())
    write_golden("pool_checks", checks())
    write_golden("pool_gate", gates())
    return 0


if __name__ == "__main__":
    sys.exit(main())
