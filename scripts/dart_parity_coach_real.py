#!/usr/bin/env python3
"""Write what the coach package answers, for the test of its Dart twin.

``leetcode_coach.progress`` and ``how_to`` run over session folders that are
written here, against the package's real cluster file. That file goes into the
golden data too, so the Dart test needs no checkout of ``utils``.
"""

from __future__ import annotations

import base64
import datetime as dt
import json
from pathlib import Path
import random
import sys
import tempfile
from unittest import mock

from dart_parity_coach import lay
from dart_parity_study import write_golden
from leetcode_coach import how_to, progress

TODAY = dt.date(2026, 12, 24)
KINDS = ("code", "postmortem", "retest", "review", "req", "grade")


def session(day: dt.date, slug: str, *events: str) -> tuple[str, bytes]:
    """The name and the text of one session file."""
    lines = [json.dumps({"event": event, "ts": "x"}) for event in events]
    return f"{day.isoformat()}-{slug}.jsonl", "\n".join(lines).encode()


def ago(days: int) -> dt.date:
    """The day ``days`` before the day the coach is asked."""
    return TODAY - dt.timedelta(days=days)


def written() -> list[dict[str, bytes]]:
    """The folders that stand for one rule each."""
    solve = ("code", "postmortem")
    cases = [
        {},
        dict([session(ago(3), "3sum", *solve)]),
        dict([session(ago(2), "3sum", *solve)]),
        dict([session(ago(9), "3sum", "code")]),
        dict([session(ago(9), "3sum", "postmortem")]),
        dict([session(ago(9), "3sum", "review")]),
        # The two halves of a solve on two days; a re-test that solves again.
        dict([session(ago(9), "3sum", "code"), session(ago(5), "3sum", *solve)]),
        dict([session(ago(20), "3sum", *solve), session(ago(1), "3sum", *solve)]),
        dict([session(ago(9), "3sum", *solve, "retest")]),
        dict([session(ago(10), "3sum", *solve, "retest")]),
        dict([session(ago(90), "3sum", *solve, "retest", "retest")]),
        dict([session(ago(4), slug, *solve) for slug in ("b", "a", "3sum", "Z")]),
        dict([session(ago(4), slug, "review") for slug in ("\U0001f600", "\ue000")]),
    ]
    review = session(ago(5), "x", "review")[1]
    names = ("undated", "", "2026-02-30-x", "2026-12-01-", "2026-12-01-ok", ".a")
    cases.append({f"{name}.jsonl": review for name in names})
    cases.append({"2026-12-01-x.json": review, "2026-12-01-x.jsonl/y": b""})
    junk = (
        b'{\n[1]\n3\nnull\n\n \t\n{"event": 5}\n{"even": "code"}\n{"x": NaN, "event": '
    )
    cases.append({"2026-12-01-x.jsonl": junk + b'"code"}\r' + review})
    cases.append({"2026-12-01-x.jsonl": b"\xff\n" + review})
    cases.append({"2026-12-01-x.jsonl": b"\xef\xbb\xbf" + review + b"\n" + review})
    return cases


def drawn(count: int) -> list[dict[str, bytes]]:
    """Folders with random sessions of the real problems, and of one more."""
    rng = random.Random(8)
    slugs = [p["slug"] for c in progress.load_clusters().values() for p in c]
    cases = []
    for _ in range(count):
        some = [*rng.sample(slugs, 6), "not-in-a-cluster"]
        files = [
            session(
                ago(rng.randrange(-2, 25)),
                rng.choice(some),
                *rng.choices(KINDS, k=rng.randrange(6)),
            )
            for _ in range(rng.randrange(25))
        ]
        cases.append(dict(files))
    return cases


def rows() -> list[dict[str, object]]:
    """What the coach says about every folder."""
    answers: list[dict[str, object]] = []
    for files in [*written(), *drawn(60)]:
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            lay(folder, files)
            answers.append(
                {
                    "files": {
                        path: base64.b64encode(data).decode()
                        for path, data in files.items()
                    },
                    "progress": progress.cluster_progress(folder),
                    "due": progress.due_retests(folder),
                }
            )
    return answers


def main() -> int:
    """Write the golden files of the coach's own answers."""
    clusters = json.loads(progress.CLUSTERS_PATH.read_text(encoding="utf-8"))
    with mock.patch.object(progress, "local_today", lambda: TODAY):
        write_golden("coach_real", rows())
    write_golden(
        "coach_words",
        [
            {
                "file": clusters,
                "listed": progress.load_clusters(),
                "how_to": [how_to.block(None), how_to.block("two-pointers")],
                "retest": how_to.retest_command("3sum"),
            }
        ],
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
