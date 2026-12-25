#!/usr/bin/env python3
"""Write what the Python submission history does, for the Dart port's tests.

The part of ``dart_parity.py`` for ``_history_*``; that script runs this one.
No network: each answer is a ``GraphQLResult`` given back by a fake post.
"""

from __future__ import annotations

from dataclasses import asdict
import json
from pathlib import Path
import tempfile
from unittest import mock

from dart_parity_study import write_golden

from leetcode_guard import (
    _attempt_paths,
    _history_failure,
    _history_queries,
    _history_store,
    _history_sync,
)
from leetcode_guard._leetcode import GraphQLResult

LONG = "x" * 1994
ASTRAL = "\U0001f600"

DETAILS: list[dict[str, object]] = [
    {},
    {"code": "a = 1"},
    {"code": 5, "compileError": "boom", "codeOutput": '"boom"'},
    {"code": "", "compileError": "", "runtimeError": None, "stdOutput": 3},
    {"totalCorrect": 3, "totalTestcases": 9, "lastTestcase": "[1]"},
    {"totalCorrect": None, "totalTestcases": 9},
    {"totalCorrect": True, "totalTestcases": 9},
    {"totalCorrect": 2.0, "totalTestcases": 9},
    {"totalCorrect": 3, "totalTestcases": 0},
    {"totalCorrect": 3, "totalTestcases": True},
    {"totalCorrect": 3, "totalTestcases": "9"},
    {"totalCorrect": 0, "totalTestcases": -1},
    {"stdOutput": LONG + "123456"},
    {"stdOutput": LONG + "1234567", "expectedOutput": "ok"},
    {"runtimeError": ASTRAL * 2000},
    {"runtimeError": ASTRAL * 2001, "fullCodeOutput": "é\n" * 1500},
]


def row(**over: object) -> dict[str, object]:
    """One list row, with ``over`` put in."""
    return {
        "id": "12",
        "statusDisplay": "Wrong Answer",
        "lang": "python3",
        "timestamp": "1700000000",
        "runtime": "N/A",
        "memory": "17 MB",
    } | over


ITEMS: list[object] = [
    row(),
    row(lang=None, runtime=3, memory=[]),
    row(id=12),
    row(id=""),
    row(id="1a"),
    row(id="²"),
    row(id="12\n"),
    row(statusDisplay=""),
    row(statusDisplay=None),
    row(timestamp=1700000000),
    row(timestamp="-1"),
    row(timestamp="\u0661"),
    {},
    "row",
    None,
]


def listed(submissions: object, **more: object) -> dict[str, object]:
    """An answer of the list question."""
    return {"questionSubmissionList": {"submissions": submissions} | more}


def answers(field: str) -> list[dict[str, object]]:
    """Every way an answer of ``field`` can be unreadable."""
    return [
        {"transport": "timed out"},
        {"errors": ["one", "two"], "data": {field: {}}},
        {"data": None},
        {"data": {}},
        {"data": {field: None}},
        {"data": {field: []}},
    ]


LIST_ANSWERS = [
    *answers("questionSubmissionList"),
    {"data": {"questionSubmissionList": {}}},
    {"data": listed(None)},
    {"data": listed({})},
    {"data": listed([])},
    {"data": listed([row()], hasNext=True)},
    {"data": listed([row()], hasNext=1)},
    {"data": listed(ITEMS, hasNext=False)},
]

DETAIL_ANSWERS = [
    *answers("submissionDetails"),
    *({"data": {"submissionDetails": found}} for found in DETAILS),
]


def result(answer: dict[str, object]) -> GraphQLResult:
    """The client's result for one case."""
    return GraphQLResult(
        data=answer.get("data"),
        errors=tuple(answer.get("errors", ())),
        transport_error=answer.get("transport"),
    )


def queries() -> None:
    """Both questions, over every kind of answer."""
    sent: list[object] = []

    def post(answer: dict[str, object]) -> object:
        def ask(query: str, variables: dict[str, object]) -> GraphQLResult:
            sent[:] = [query, variables]
            return result(answer)

        return ask

    pages = []
    for answer in LIST_ANSWERS:
        page = _history_queries.fetch_page(post(answer), "two-sum", 40)
        shown = None if page is None else asdict(page)
        pages.append({"answer": answer, "sent": list(sent), "page": shown})
    write_golden("history_pages", pages)
    details = []
    for answer in DETAIL_ANSWERS:
        detail = _history_queries.fetch_detail(post(answer), "0012")
        shown = None if detail is None else asdict(detail)
        built = None
        if detail is not None:
            built = _history_failure.build("Wrong Answer", detail.failure)
        details.append(
            {"answer": answer, "sent": list(sent), "detail": shown, "built": built}
        )
    write_golden("history_details", details)


def stored(*rows: object, **over: object) -> str:
    """The text of a history file."""
    whole = {"slug": "two-sum", "fetched_at": 50, "complete": False}
    return json.dumps(whole | {"next_offset": 20, "submissions": rows} | over)


def kept(sub_id: str, **over: object) -> dict[str, object]:
    """One stored row."""
    return {"id": sub_id, "status": "Wrong Answer", "timestamp": 5} | over


FILES = [
    None,
    "{",
    "[]",
    "{}",
    '{"submissions": {}}',
    stored(),
    stored(fetched_at="50", complete=1, next_offset=-3),
    stored(fetched_at=2.5, complete=True, next_offset=2.0),
    stored(
        kept("1", zeta="\u0142\U0001f600\n", share=1.5, big=1e22),
        kept("2", timestamp=9, status="Accepted"),
        kept("3", timestamp=True),
        kept("4", timestamp="7", code_tries=True, failure_tries="2"),
        kept("5", code_tries=3, failure_tries=2),
        kept("6", code="", failure={"kind": "x"}),
        kept("7", code_tries=2, failure_tries=3),
        kept("1", memory="again"),
        {"id": 8},
        "row",
        kept("9", timestamp=-4, extra=[[], {}, None]),
    ),
]

NEW = _history_queries.HistoryRow("2", "Runtime Error", "cpp", 100, "", "")
MORE = _history_queries.HistoryRow("20", "Accepted", "python3", 5, "4 ms", "1 MB")
GOT = _history_queries.Detail("a = 1", {"runtimeError": "boom"})
NO_CODE = _history_queries.Detail(None, {})


def mirrors(folder: Path) -> list[dict[str, object]]:
    """Each file read, changed step by step and written back."""
    out = []
    path = folder / "two-sum.json"
    for text in FILES:
        path.unlink(missing_ok=True)
        if text is not None:
            path.write_text(text, encoding="utf-8")
        mirror = _history_store.load("two-sum")
        steps: list[dict[str, object]] = [{"step": "load"}]
        steps.append({"step": "merge", "rows": [asdict(NEW), asdict(MORE)]})
        for sub_id, detail in [("2", None), ("20", NO_CODE), ("2", NO_CODE)]:
            shown = None if detail is None else asdict(detail)
            steps.append({"step": "detail", "id": sub_id, "detail": shown})
        steps.append({"step": "detail", "id": "2", "detail": asdict(GOT)})
        for step in steps:
            if step["step"] == "merge":
                mirror.merge((NEW, MORE))
            elif step["step"] == "detail":
                raw = step["detail"]
                detail = None if raw is None else _history_queries.Detail(**raw)
                mirror.set_detail(str(step["id"]), detail)
            _history_store.save(mirror)
            step["state"] = [
                mirror.newest(),
                mirror.owed(),
                mirror.with_failure(),
                mirror.with_code(),
            ]
            step["saved"] = path.read_text(encoding="utf-8")
        out.append({"file": text, "steps": steps})
    return out


SLUGS = ["two-sum", "a", "1-2", "", "-a", "a-", "a--b", "A", "../x", "a\n", "é"]


def store() -> None:
    """The mirror files."""
    with (
        tempfile.TemporaryDirectory() as folder,
        mock.patch.object(_history_store, "HISTORY_DIR", Path(folder)),
    ):
        write_golden("history_mirrors", mirrors(Path(folder)))
    slugs = [{"slug": s, "valid": _history_store.valid_slug(s)} for s in SLUGS]
    write_golden("history_slugs", slugs)


NOW = 1_798_113_600.75


def attempts(**subs: int) -> str:
    """An attempts file with one submission per slug."""
    records = {}
    for number, (name, at) in enumerate(subs.items()):
        slug = name.replace("_", "-")
        records[f"2026-12-24|{slug}"] = {
            "day": "2026-12-24",
            "slug": slug,
            "beats": [],
            "submissions": {str(number): {"status": "Accepted", "at": at}},
        }
    return json.dumps({"version": 1, "records": records})


def ledger(*details: dict[str, object], kind: str = "credit") -> str:
    """A ledger with one entry per detail."""
    rows = [
        {
            "entry_id": str(number),
            "kind": kind,
            "day": "2026-12-24",
            "amount": 1,
            "detail": detail,
        }
        for number, detail in enumerate(details)
    ]
    return json.dumps({"version": 1, "entries": rows})


def solved(slug: object, at: object) -> dict[str, object]:
    """The detail of one credit."""
    return {"title_slug": slug, "submitted_at": at}


def mirror_text(newest: int, **over: object) -> str:
    """A complete mirror with nothing owed."""
    done = {"code": "c", "status": "Accepted", "timestamp": newest, "id": "1"}
    whole = {"complete": True, "next_offset": 0, "fetched_at": 0}
    return json.dumps(whole | {"submissions": [done]} | over)


def page(*ids: int, more: bool = False, status: str = "Accepted") -> dict[str, object]:
    """One page listing ``ids``."""
    rows = [row(id=str(i), statusDisplay=status, timestamp=str(1000 + i)) for i in ids]
    return listed(rows, hasNext=more)


UNREAD = (2, 6)
OWING = {"id": "7", "status": "Wrong Answer", "timestamp": 3}
SCENES: list[dict[str, object]] = [
    {},
    {"attempts": "{", "ledger": "{"},
    {"attempts": attempts(two_sum=100), "page": None},
    {"attempts": attempts(two_sum=100), "page": page(3, 2, 1, more=True)},
    {"attempts": attempts(two_sum=100), "page": page(*range(9), status="x")},
    {"attempts": attempts(a=100, b=100, c=50), "page": page()},
    {"ledger": ledger(solved("two-sum", "100"), solved("x", 200)), "page": page(1)},
    {
        "ledger": ledger(
            solved("../x", "100"),
            solved("a", "-1"),
            solved("b", ""),
            solved("c", "1.5"),
            {"submitted_at": "100"},
        )
    },
    {"ledger": ledger(solved("two-sum", "100"), kind="charge")},
    {
        "attempts": attempts(two_sum=100),
        "ledger": ledger(solved("two-sum", "500")),
        "mirrors": {"two-sum": mirror_text(200)},
        "page": page(1),
    },
    {
        "attempts": attempts(two_sum=100),
        "mirrors": {"two-sum": mirror_text(100)},
    },
    {
        "attempts": attempts(two_sum=100),
        "mirrors": {"two-sum": mirror_text(1, fetched_at=100)},
    },
    {
        "attempts": attempts(a=100, b=90, c=80),
        "mirrors": {
            "a": mirror_text(100, submissions=[OWING], fetched_at=100),
            "b": mirror_text(90, complete=False, next_offset=40),
            "c": mirror_text(80, complete=False),
        },
        "page": page(8, more=True),
    },
    {
        "attempts": attempts(a=100),
        "mirrors": {"a": mirror_text(100, submissions=[OWING])},
    },
    {
        "attempts": attempts(a=100),
        "mirrors": {"a": mirror_text(100, complete=False, next_offset=40)},
        "page": page(8),
    },
    {
        "attempts": attempts(a=500),
        "mirrors": {"a": mirror_text(100, complete=True)},
        "page": page(8, 9, more=True),
    },
    {
        "attempts": attempts(a=500),
        "mirrors": {"a": mirror_text(100, complete=False, next_offset=60)},
        "page": page(8, 9, more=True),
    },
    {
        "attempts": attempts(a=500),
        "mirrors": {"a": mirror_text(100)},
        "page": page(1, 9, more=True),
    },
]


def run(home: Path, scene: dict[str, object]) -> dict[str, object]:
    """One harvester run over the files of ``scene``."""
    history = home / "history"
    history.mkdir(parents=True)
    for name in ("attempts", "ledger"):
        if name in scene:
            (home / f"{name}.json").write_text(str(scene[name]), encoding="utf-8")
    for slug, text in dict(scene.get("mirrors", {})).items():
        (history / f"{slug}.json").write_text(text, encoding="utf-8")
    sent: list[object] = []

    def post(_query: str, variables: dict[str, object]) -> GraphQLResult:
        sent.append(variables)
        if "questionSlug" in variables:
            data = scene.get("page")
        else:
            data = {"submissionDetails": {"code": "a", "runtimeError": "boom"}}
            if variables["submissionId"] in UNREAD:
                data = None
        return GraphQLResult(data=data, errors=(), transport_error=None)

    with (
        mock.patch.object(_history_store, "HISTORY_DIR", history),
        mock.patch.object(_attempt_paths, "ATTEMPTS_FILE", home / "attempts.json"),
        mock.patch.object(_history_sync, "LEDGER_FILE", home / "ledger.json"),
    ):
        line = _history_sync.history_line(
            clock=lambda: NOW,
            fetch_page=lambda s, o: _history_queries.fetch_page(post, s, o),
            fetch_detail=lambda i: _history_queries.fetch_detail(post, i),
            key_file=home / "no.key",
        )
    saved = {p.name: p.read_text(encoding="utf-8") for p in history.iterdir()}
    return {"scene": scene, "line": line, "sent": sent, "saved": saved}


def sync() -> None:
    """The harvester's line, scene by scene."""
    rows = []
    for scene in SCENES:
        with tempfile.TemporaryDirectory() as folder:
            rows.append(run(Path(folder), scene))
    write_golden("history_sync", rows)


if __name__ == "__main__":
    queries()
    store()
    sync()
