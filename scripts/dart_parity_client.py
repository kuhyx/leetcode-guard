#!/usr/bin/env python3
"""Write what the Python LeetCode client answers, for the Dart port's tests.

The part of ``dart_parity.py`` for the sign-in, the questions and how an
answer is sorted; that script runs this one. No network: each answer is a
status and a body that a fake session gives back.
"""

from __future__ import annotations

from dataclasses import astuple
from functools import partial
import json
from pathlib import Path
import sys
import tempfile
from unittest import mock

from dart_parity_study import write_golden

from leetcode_guard import _queries
from leetcode_guard._auth import load_cookies, rejected_state
from leetcode_guard._leetcode import looks_like_leetcode, post_graphql
from leetcode_guard._submissions import fetch_recent_ac

COOKIE_FILES = [
    None,
    "",
    "{",
    "[]",
    "{}",
    '{"LEETCODE_SESSION": "s"}',
    '{"LEETCODE_SESSION": "s", "csrftoken": ""}',
    '{"LEETCODE_SESSION": 1, "csrftoken": "c"}',
    '{"LEETCODE_SESSION": "s", "csrftoken": "c", "more": 1}',
]

ANSWERS = [
    (200, '{"data": {"allQuestionsCount": [{"difficulty": "All"}]}}'),
    (200, '{"data": {"allQuestionsCount": null}}'),
    (200, '{"data": {}}'),
    (200, '{"data": null}'),
    (200, '{"data": []}'),
    (200, "{}"),
    (200, "[]"),
    (200, "7"),
    (200, "null"),
    (200, ""),
    (200, "<html>Welcome to the hotel</html>"),
    (200, '{"errors": [], "data": {"a": 1}}'),
    (200, '{"errors": null, "data": {"a": "\\u0142"}}'),
    (200, '{"errors": {"message": "no list"}, "data": {"a": 1}}'),
    (200, '{"errors": [{"message": "That user does not exist."}], "data": {}}'),
    (200, '{"errors": [{"message": "one"}, {"message": 2}, "three"]}'),
    (201, '{"data": {"a": 1}}'),
    (403, "Just a moment..."),
    (429, '{"data": {"a": 1}}'),
    (500, ""),
]


class FakeResponse:
    """The two things the client reads of a response."""

    def __init__(self, status: int, body: str) -> None:
        """Answer ``status`` with the text ``body``."""
        self.status_code = status
        self.body = body

    def json(self) -> object:
        """Read the body as ``requests`` does."""
        return json.loads(self.body)


def cookies() -> list[dict[str, object]]:
    """What each cookie file means, and the sentence about it."""
    rows: list[dict[str, object]] = []
    for text in COOKIE_FILES:
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "cookies.json"
            if text is not None:
                path.write_text(text, encoding="utf-8")
            state = load_cookies(path)
            pair = None if state.cookies is None else astuple(state.cookies)
            note = state.note.replace(str(path), "PATH")
        rows.append({"file": text, "cookies": pair, "note": note})
    return [*rows, {"rejected": rejected_state().note}]


def questions() -> list[dict[str, object]]:
    """Each document with what it is asked with."""
    asked: list[tuple[str, object]] = [
        (_queries.POOL_QUERY, _queries.pool_variables(skip=100, limit=50)),
        (_queries.RECENT_AC_QUERY, _queries.recent_ac_variables("kuhy")),
        (_queries.STATEMENT_QUERY, _queries.statement_variables("two-sum")),
        (_queries.STATUS_QUERY, _queries.status_variables("two-sum")),
        (_queries.PROGRESS_QUERY, _queries.progress_variables("kuhy")),
        (_queries.IDENTITY_QUERY, {}),
        (_queries.SOLVED_COUNTS_HEAD, {}),
    ]
    return [{"query": query, "variables": given} for query, given in asked]


def answers() -> list[dict[str, object]]:
    """How each answer is sorted, and whether it is LeetCode's."""
    rows: list[dict[str, object]] = []
    for status, body in ANSWERS:
        session = mock.Mock()
        session.post.return_value = FakeResponse(status, body)
        read = post_graphql(session, "query", {})
        rows.append(
            {
                "status": status,
                "body": body,
                "data": read.data,
                "errors": read.errors,
                "transport": read.transport_error,
                "ok": read.ok,
                "genuine": looks_like_leetcode(session),
            }
        )
    return rows


def _rows() -> list[object]:
    """Submission lists, good and bad."""
    good = {"id": "7", "title": "Two Sum", "titleSlug": "two-sum", "lang": "cpp"}
    return [
        None,
        [],
        {},
        "x",
        3,
        2.5,
        True,
        [good | {"timestamp": "1798150000"}],
        [good | {"timestamp": 1798150000}, {"id": 8, "titleSlug": "a", "timestamp": 1}],
        [good | {"timestamp": odd} for odd in (True, None, "0x10", "", "1.5", 1.5)],
        [1, None, {"id": 1}, {"titleSlug": "a"}, {"id": 1, "titleSlug": ""}],
        [good, good | {"timestamp": " 5 "}],
    ]


def probes() -> list[dict[str, object]]:
    """What each answer says about the solves."""
    field = "recentAcSubmissionList"
    given = [(200, json.dumps({"data": {field: rows}})) for rows in _rows()]
    rows: list[dict[str, object]] = []
    for status, body in [*ANSWERS, *given]:
        session = mock.Mock()
        session.post.return_value = FakeResponse(status, body)
        read = fetch_recent_ac(partial(post_graphql, session), "kuhy")
        solves = [astuple(one) for one in read.submissions]
        row = {"status": status, "body": body, "usable": read.usable}
        rows.append(row | {"solves": solves, "reason": read.reason})
    return rows


def main() -> int:
    """Write the golden files of the client."""
    write_golden("client_cookies", cookies())
    write_golden("client_questions", questions())
    write_golden("client_answers", answers())
    write_golden("client_probes", probes())
    return 0


if __name__ == "__main__":
    sys.exit(main())
