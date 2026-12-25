#!/usr/bin/env python3
"""Write what the Python coach and post-mortem readers answer, for Dart tests.

Session files are held as base64, so that the Dart reads the same bytes. The
coach package is stubbed: the Dart takes its functions as parameters.
"""

from __future__ import annotations

import base64
import json
import logging
from pathlib import Path
import sys
import tempfile
from typing import Any
from unittest import mock

from dart_parity_study import write_golden
from leetcode_guard import (
    _coach_log,
    _coach_reviews,
    _coach_view,
    _postmortem_progress,
    _postmortem_rows,
    _postmortem_view,
    _tutor_signed,
    _web_postmortems,
)


def line(event: str, **fields: object) -> str:
    """One session line."""
    return json.dumps({"event": event, **fields})


def grade(step: object, value: object, **fields: object) -> str:
    """One grade line."""
    return line("grade", step=step, grade=value, **fields)


START = line("session_start")
FULL = [
    START,
    grade(1, "fail"),
    START,
    line("req", cluster="   "),
    line("req", cluster="arrays"),
    line("req_check", verdict="incomplete"),
    line("code", cluster="other"),
    line("req_check", verdict="pass"),
    line("rung", rung="H2"),
    line("rung", rung="H1"),
    grade(1, "partial", via="chat"),
    grade(1, "pass"),
    grade(1, "pass", forced=True, via="force"),
    grade(2, "fail", forced=True),
    grade(3, "fail", forced=1, via=["a"]),
    grade(4, "pass"),
    line("review", cause="debugging"),
    line("review"),
]
BAD = [
    "",
    "   \t",
    "\x1c",
    "{",
    "[1]",
    "3",
    "null",
    '{"event": "nope"}',
    "{}",
    line("req_check", verdict="yes"),
    line("rung", rung=["H1"]),
    line("rung", rung="H9"),
    grade(True, "pass"),
    grade(1.0, "pass"),
    grade(0, "pass"),
    grade(6, "pass"),
    grade([1], ["pass"]),
    grade(1, "good"),
    grade(1, None),
    line("chat", role="bot"),
    line("chat", role="kuhy"),
    line("session_end", reason=5),
    line("session_end", reason="done"),
    line("review", cause=["debugging"]),
    line("review", cause="tired"),
    '{"event": "req", "x": NaN, "y": -Infinity, "z": "NaN \\" Infinity"}',
    '{"event": "reveal"} x',
    '\ufeff{"event": "reveal"}',
]


def one(*lines: str, name: str = "2026-10-23-two-sum.jsonl") -> dict[str, bytes]:
    """A folder with one session file."""
    return {name: "\n".join(lines).encode()}


def folders() -> list[dict[str, bytes]]:
    """Every folder both readers are asked about."""
    cases: list[dict[str, bytes]] = [
        {},
        one(),
        one(*FULL),
        one(*BAD),
        one(line("code"), line("req"), line("code")),
        one(START),
        one(START, grade(4, "fail"), line("reveal")),
        one(line("req", cluster="\x1c"), line("req", cluster="\ufeff")),
        one(line("req", cluster=7), line("req", cluster="\u3000x")),
    ]
    for separator in ("\r\n", "\r", "\v", "\f", "\x1d", "\x85", "\u2028"):
        cases.append({"a.jsonl": f'{{"event": "req"}}{separator}{FULL[-2]}'.encode()})
    cases.append({"a.jsonl": b"\xef\xbb\xbf" + FULL[-2].encode()})
    cases.append({"a.jsonl": b"\xff\n", "b.jsonl": FULL[-2].encode()})
    cases.append({"a.jsonl": b"\xed\xa0\x80\n" + FULL[-2].encode()})
    names = (
        "2026-10-23-b-c",
        "2026-13-01-x",
        "0000-01-01-x",
        "2026-02-30-x",
        "2026-10-23-",
        "undated",
        "",
        ".hidden",
        "a.",
        "\U0001f600",
        "\ue000",
        "Z",
        "2026-01-01-z",
    )
    cases.append({f"{name}.jsonl": FULL[-2].encode() for name in names})
    cases.append({"a.json": b"", "a.JSONL": b"", "dir.jsonl/x": b""})
    unhashable: list[str] = [
        line("req").replace('"req"', "[1]"),
        line("req_check", verdict={}),
        line("chat", role=[]),
        line("session_end", reason=[]),
        grade(2, []),
    ]
    cases.extend(one(FULL[3], bad) for bad in unhashable)
    return cases


def lay(folder: Path, files: dict[str, bytes]) -> None:
    """Put ``files`` under ``folder``."""
    for name, data in files.items():
        (folder / name).parent.mkdir(parents=True, exist_ok=True)
        (folder / name).write_bytes(data)


def coach_rows() -> list[dict[str, object]]:
    """``read_coach`` and ``reviewed_slugs`` over every folder."""
    rows: list[dict[str, object]] = []
    with mock.patch.multiple(
        _coach_log,
        retests_view=lambda _folder: [],
        clusters_view=mock.Mock(side_effect=OSError("no")),
        how_to_view=lambda _folder: {"a": 1},
    ):
        for files in folders():
            with tempfile.TemporaryDirectory() as name:
                folder = Path(name)
                lay(folder, files)
                rows.append(
                    {
                        "files": {
                            path: base64.b64encode(data).decode()
                            for path, data in files.items()
                        },
                        "coach": _coach_log.read_coach(folder),
                        "reviewed": sorted(_coach_reviews.reviewed_slugs(folder)),
                    }
                )
    return rows


LISTED: dict[str, list[dict[str, Any]]] = {
    "trees": [{"slug": "a-b", "id": 4, "title": "A B"}, {"slug": "c", "id": 9}],
    "arrays": [],
}
STATS = {"trees": {"done": 1, "order": 9, "next": "c"}, "arrays": {"done": 0}}
RETESTS = [{"slug": "a-b", "due": "2026-12-24"}, {"slug": "c", "command": "old"}]


def view_rows() -> list[dict[str, object]]:
    """The three blocks over a stubbed coach."""
    progress = _coach_view.coach_progress
    how_to = _coach_view.how_to
    rows: list[dict[str, object]] = []
    for listed in (LISTED, {}):
        stats = STATS if listed else {}
        with (
            mock.patch.object(progress, "load_clusters", lambda: listed),
            mock.patch.object(progress, "cluster_progress", lambda _f: stats),
            mock.patch.object(progress, "due_retests", lambda _f: RETESTS),
            mock.patch.object(how_to, "retest_command", lambda s: f"retest {s}"),
            mock.patch.object(how_to, "block", lambda first: {"first": first}),
        ):
            folder = Path("unused")
            rows.append(
                {
                    "listed": listed,
                    "stats": stats,
                    "retests": RETESTS,
                    "clusters_view": _coach_view.clusters_view(folder),
                    "retests_view": _coach_view.retests_view(folder),
                    "how_to_view": _coach_view.how_to_view(folder),
                }
            )
    return rows


def report(unit: object, at: object, **latest: object) -> str:
    """A post-mortem report with an old and a latest revision."""
    revisions = [{"rev": 1, "at": 1}, "junk", {"rev": 2, "at": at, **latest}]
    doc = {"kind": "postmortem_report", "subject": "s", "unit": unit}
    return json.dumps(doc | {"revisions": revisions})


LONG = "\U0001f600" * 3 + "x" * 450
IDS: list[object] = [1, "2", None, True, False, 1.5, [1], "[1]", "", 3, 4]
CARDS: list[object] = [
    {"change": "edit", "front": "f", "new_front": "", "finding": LONG},
    {"change": "edit", "front": "f", "new_front": "n" * 201},
    {"change": "kept", "front": 7, "used_by": ["a", 2, "b"]},
    {"change": "unchanged", "front": "no"},
    "junk",
]
CARDS += [
    {"change": "suspend", "id": i, "front": str(i), "finding": "own"} for i in IDS
]
REASONS: list[object] = ["r", "", 0, None, [], {}, 5, "x" * 401, "w", False, ["y"]]
FULL_REPORT: dict[str, object] = {
    "one_shot": {"post": [1, 2], "pre": [True, 2]},
    "problems": [
        {"slug": "a", "tries": 2, "minutes": 0, "one_shot": True, "phase": "pre"},
        {"slug": LONG, "tries": -1, "minutes": 1.0, "one_shot": 1, "phase": "no"},
        {"tries": True, "phase": "post", "finding": "é\x7f"},
        {"phase": 3},
        4,
    ],
    "cards": CARDS,
    "new_cards": [{"front": "new", "why": "because"}, {}],
    "applied": {
        "suspended": [{"id": i, "reason": r} for i, r in zip(IDS, REASONS, strict=True)]
    },
}


def reports() -> list[dict[str, str]]:
    """Folders of post-mortem reports."""
    good = report("u", 5, **FULL_REPORT)
    many = {f"s/{n:02}.json": report(f"{n:02}", 100 - n) for n in range(64)}
    big = {f"s/{n}.json": report(f"{n}", n, **FULL_REPORT) for n in range(4)}
    odd = {
        "s/a.json": "{",
        "s/b.json": "null",
        "s/c.json": json.dumps({"kind": "other"}),
        "s/d.json": report(3, 1),
        "s/e.json": json.dumps(
            {"kind": "postmortem_report", "subject": "s", "unit": "u"}
        ),
        "s/f.json": "\ufeff" + good,
        "s/g.json/x": "",
        "s/h.txt": good,
        "s/lessons.json": good,
        "s/revisions.json": good,
        "dry/a.json": good,
        "failed/a.json": good,
        "tasks/a.json": good,
        "top.json": good,
        "t/y.json": report("\ue000", None, one_shot=[1], applied=1, cards={}),
        "t/z.json": report("\U0001f600", None, applied={"suspended": 1}),
        ".h/a.json": report("a", True, rev="3"),
    }
    return [
        {},
        {"s/u.json": good},
        odd,
        many,
        big,
        {"s/u.json": report("u", 1, problems=[{"phase": []}])},
        {"s/u.json": report("u", 1, problems=[{"phase": {}}]), "s/v.json": good},
    ]


def progresses() -> list[str | None]:
    """Texts of ``progress.json``; ``None`` is no file."""
    full = {
        "state": "running",
        "unit": LONG,
        "rev": 3,
        "stage": "applying",
        "started_at": 5,
        "stage_at": 6.5,
        "finished_at": -1,
        "estimate_s": True,
        "summary": {"refused": 2, "added": 1, "edited": True, "other": 3},
        "error": LONG,
    }
    odd = {"state": "done", "rev": True, "stage": [], "summary": [], "unit": 4}
    return [
        None,
        "{",
        "null",
        "[]",
        "{}",
        json.dumps({"state": "waiting"}),
        json.dumps({"state": ["done"]}),
        json.dumps(full),
        json.dumps(odd),
        '{"state": "failed", "started_at": NaN, "stage_at": 0, "rev": 1.0}',
        "\ufeff" + json.dumps(full),
    ]


def put(root: Path, files: dict[str, str]) -> None:
    """Lay the post-mortem files of one case."""
    lay(root / "postmortems", {n: t.encode() for n, t in files.items()})


def report_rows() -> list[dict[str, object]]:
    """The view, its capped section and the web payload."""
    rows: list[dict[str, object]] = []
    for files in reports():
        with tempfile.TemporaryDirectory() as name:
            put(Path(name), files)
            with mock.patch.object(_tutor_signed, "TUTOR_DIR", Path(name)):
                payload = _web_postmortems.build_postmortems_payload()
                sizes = {
                    str(cap): _postmortem_view.snapshot_postmortems(cap)
                    for cap in (100, 7000, 32 * 1024)
                }
        rows.append({"files": files, "payload": payload, "snapshot": sizes})
    return rows


def progress_rows() -> list[dict[str, object]]:
    """``read_progress`` of every text."""
    rows: list[dict[str, object]] = []
    for text in progresses():
        with tempfile.TemporaryDirectory() as name:
            if text is not None:
                put(Path(name), {"progress.json": text})
            read = _postmortem_progress.read_progress(Path(name))
        rows.append({"text": text, "progress": read})
    return rows


def clip_rows() -> list[dict[str, object]]:
    """``clip`` at its edges, by code point."""
    texts = ["", "abc", "abcd", "\U0001f600" * 3, "\U0001f600" * 4]
    return [{"text": t, "clip": _postmortem_rows.clip(t, 3)} for t in texts]


def main() -> int:
    """Write every golden file of this group."""
    logging.disable()
    write_golden("coach_log", coach_rows())
    write_golden("coach_view", view_rows())
    write_golden("postmortem_reports", report_rows())
    write_golden("postmortem_progress", progress_rows())
    write_golden("postmortem_clip", clip_rows())
    return 0


if __name__ == "__main__":
    sys.exit(main())
