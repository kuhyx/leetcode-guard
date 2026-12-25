#!/usr/bin/env python3
"""Write what the Python network modules answer, for the Dart port's tests.

The part of ``dart_parity.py`` for the network verdict, the incident report, the
statements and the progress; that script runs this one. No network: every
lookup, probe and request is a stand-in.
"""

from __future__ import annotations

from functools import partial
import ipaddress
import itertools
import json
import logging
from pathlib import Path
import tempfile
from types import SimpleNamespace

from dart_parity_study import write_golden

from leetcode_guard import (
    _content_memo,
    _netcheck,
    _network_incident,
    _progress,
    _statements,
)
from leetcode_guard._leetcode import GraphQLResult

ODD_ADDRESSES = [
    "",
    "leetcode.com",
    "1.2.3",
    "1.2.3.4.5",
    "01.2.3.4",
    "127.0.0.01",
    "127.1",
    "256.0.0.1",
    " 127.0.0.1",
    "127.0.0.1 ",
    "127.0.0.1%lo",
    "0x7f.0.0.1",
    "10.0.0.-1",
    "10..0.1",
    "1111.1.1.1",
    ":",
    ":::",
    "1::2::3",
    "[::1]",
    "::1%",
    "::1%a%b",
    "::1%eth0",
    "fe80::1%2",
    "2606:4700::1%x",
    "::/0",
    "12345::",
    "g::1",
    "0:0:0:0:0:0:0:1",
    "0000:0000:0000:0000:0000:0000:0000:0001",
    "1:2:3:4:5:6:7",
    "1:2:3:4:5:6:7:8:9",
    "1:2:3:4:5:6:7::",
    "FE80::ABCD",
    "::ffff:7f00:1",
    "::ffff:01.2.3.4",
    "::127.0.0.1",
    "::ffff:0:127.0.0.1",
    "8.8.8.8",
    "104.26.8.101",
    "2606:4700:20::681a:865",
    "64:ff9b::1",
    "fec0::1",
    "ff02::1",
    "224.0.0.1",
    "100.64.0.1",
]


class Lines(logging.Handler):
    """Collects what a module logs."""

    def __init__(self, name: str) -> None:
        super().__init__()
        self.lines: list[str] = []
        logger = logging.getLogger(name)
        logger.addHandler(self)
        logger.propagate = False

    def emit(self, record: logging.LogRecord) -> None:
        self.lines.append(record.getMessage())

    def take(self) -> list[str]:
        lines, self.lines = self.lines, []
        return lines


def _addresses() -> list[str]:
    """Both sides of both ends of every network in Python's tables."""
    found: dict[str, None] = {}
    # The tables are private, but they are exactly what has to be matched.
    for kind, constants in (
        (ipaddress.IPv4Address, ipaddress._IPv4Constants),
        (ipaddress.IPv6Address, ipaddress._IPv6Constants),
    ):
        nets = [
            *constants._private_networks,
            *constants._private_networks_exceptions,
        ]
        for net in nets:
            first, last = int(net[0]), int(net[-1])
            for number in (first - 1, first, last, last + 1):
                if 0 <= number < 2**net.max_prefixlen:
                    address = kind(number)
                    found[str(address)] = None
                    if kind is ipaddress.IPv4Address:
                        found[f"::ffff:{address}"] = None
    return [*found, *ODD_ADDRESSES]


def _netcheck_rows() -> None:
    log = Lines(_netcheck.__name__)
    rows: list[dict[str, object]] = []
    for text in _addresses():
        blackholed = _netcheck._is_blackholed([text])
        rows.append({"address": text, "blackholed": blackholed, "log": log.take()})
    write_golden("net_addresses", rows)

    rows = []
    for anchors, addresses, identity in itertools.product(
        [(True, True, True), (False, False, False), (False, True, False)],
        [
            [],
            ["104.26.8.101"],
            ["104.26.8.101", "2606:4700::1"],
            ["127.0.0.1"],
            ["104.26.8.101", "192.168.1.1"],
            ["nonsense"],
        ],
        [None, True, False],
    ):
        probed: list[str] = []
        asked: list[str] = []

        def connect(host: str, port: int, answers=anchors, seen=probed) -> bool:
            seen.append(f"{host}:{port}")
            return answers[len(seen) - 1]

        def resolve(host: str, answer=addresses, seen=asked):
            seen.append(f"resolve {host}")
            return tuple(answer)

        def identity_ok(answer: bool, seen: list[str]) -> bool:
            seen.append("identity")
            return answer

        found = _netcheck.classify(
            connect=connect,
            resolve=resolve,
            identity_ok=None
            if identity is None
            else partial(identity_ok, identity, asked),
        )
        rows.append(
            {
                "anchors": anchors,
                "resolves": addresses,
                "identity": identity,
                "verdict": found.verdict.value,
                "reason": found.reason,
                "reachable": found.anchors_reachable,
                "addresses": found.addresses,
                "unlocks": found.unlocks,
                "ourFault": found.verdict.is_our_fault,
                "asked": [*probed, *asked],
                "log": log.take(),
            }
        )
    write_golden("net_verdicts", rows)


def _incident_rows() -> None:
    log = Lines(_network_incident.__name__)
    rows: list[dict[str, object]] = []
    for verdict, wait in itertools.product(
        _netcheck.NetworkVerdict,
        [0, 1, 59, 60, 119, 300, 600, 1799, 1800, 1801, 19200],
    ):
        asked: list[int] = []

        def compute(wait: int = wait, asked: list[int] = asked) -> int:
            asked.append(wait)
            return wait

        policy = _network_incident.decide_policy(
            _netcheck.NetworkDiagnosis(verdict, "why", 0, ()),
            SimpleNamespace(compute_lockout_seconds=compute),
        )
        rows.append(
            {
                "verdict": verdict.value,
                "lockout": wait,
                "asked": len(asked),
                "unlockNow": policy.unlock_now,
                "requireForm": policy.require_form,
                "wait": policy.wait_seconds,
                "message": policy.message,
                "log": log.take(),
            }
        )
    write_golden("net_policies", rows)

    rows = []
    for verdict, complaint, saved in itertools.product(
        _netcheck.NetworkVerdict, [None, "Too short."], [True, False]
    ):
        asked: list[str] = []

        def validate(_draft, answer=complaint, seen=asked):
            seen.append("validate")
            return answer

        def record(_draft, answer=saved, seen=asked):
            seen.append("record")
            return answer

        answer = _network_incident.record_incident(
            SimpleNamespace(validate=validate, record=record),
            SimpleNamespace(reason="the router died"),
            _netcheck.NetworkDiagnosis(verdict, "why", 0, ()),
        )
        rows.append(
            {
                "verdict": verdict.value,
                "complaint": complaint,
                "saved": saved,
                "answer": answer,
                "asked": asked,
                "log": log.take(),
            }
        )
    write_golden("net_records", rows)

    policy = _network_incident.NETWORK_INCIDENT_POLICY
    write_golden(
        "net_incident_limits",
        [
            {
                "budgets": [
                    policy.budget_per_7_days,
                    policy.budget_per_30_days,
                    policy.budget_per_90_days,
                ],
                "lockout": policy.lockout_seconds,
                "cap": _network_incident.NETWORK_INCIDENT_LOCKOUT_CAP_SECONDS,
                "chars": policy.justification_min_chars,
                "review": policy.history_review_count,
            }
        ],
    )


def _memo_rows() -> None:
    log = Lines(_content_memo.__name__)
    rows: list[dict[str, object]] = []
    with tempfile.TemporaryDirectory() as folder:
        for content in [None, "", "secret", "secret\n", "zażółć", "x" * 5000]:
            path = Path(folder) / "file"
            path.unlink(missing_ok=True)
            if content is not None:
                path.write_text(content, encoding="utf-8")
            of_file = _content_memo.file_digest(path)
            of_key = _content_memo.key_digest(path)
            rows.append(
                {
                    "content": content,
                    "file": of_file,
                    "key": of_key,
                    "log": [line.replace(str(path), "PATH") for line in log.take()],
                }
            )
    write_golden("net_digests", rows)

    memo: _content_memo.ContentMemo[int] = _content_memo.ContentMemo()
    rows = []
    # Past the bound, rewriting an old key, reading a gone one, clearing.
    steps = [("put", n) for n in range(8)]
    steps += [("put", 0), ("put", 8), ("get", 0), ("get", 1), ("put", 9)]
    steps += [("put", 9), ("clear", 0), ("put", 3)]
    for value, (step, number) in enumerate(steps):
        if step == "put":
            memo.put(("k", number), value)
        elif step == "clear":
            memo.clear()
        rows.append(
            {
                "step": step,
                "key": number,
                "value": value,
                "held": [memo.get(("k", n)) for n in range(10)],
            }
        )
    write_golden("net_memo", rows)


_GOOD = {"titleSlug": "two-sum", "content": "<p>zażółć \U0001f600</p>"}

QUESTIONS = [
    None,
    7,
    [],
    {},
    {"question": None},
    {"question": []},
    {"question": {}},
    *(
        {"question": _GOOD | change}
        for change in (
            {},
            {"title": "Two Sum", "difficulty": "Easy"},
            {"title": None, "difficulty": None},
            {"title": True, "difficulty": False},
            {"title": 7, "difficulty": 2.5},
            {"title": "", "difficulty": ""},
            {"title": 1e22, "difficulty": 1.0},
            {"titleSlug": ""},
            {"titleSlug": 1},
            {"titleSlug": None},
            {"content": None},
            {"content": ""},
            {"content": 5},
        )
    ),
]


def _told(item: _statements.Statement) -> list[str]:
    return [item.title_slug, item.title, item.difficulty, item.content]


def _statement_rows() -> None:
    log = Lines(_statements.__name__)
    rows: list[dict[str, object]] = []
    for data in QUESTIONS:
        item = _statements.parse_statement(data)
        rows.append(
            {
                "data": data,
                "statement": None if item is None else _told(item),
                "log": log.take(),
            }
        )
    write_golden("net_statement_parse", rows)

    good = {"data": {"question": _GOOD}}
    premium = {"data": {"question": _GOOD | {"content": None}}}
    rows = []
    for answers in [
        [],
        [good],
        [good, {"transport": "HTTP 429"}],
        [{"errors": ["a", "b"]}, good],
        [{}, premium, {"data": {}}],
        [{"transport": "", "errors": ["x"]}],
        [{"data": {"question": _GOOD}, "errors": ["partial"]}],
    ]:
        asked: list[object] = []

        def post(_query, variables, answers=answers, seen=asked):
            seen.append(variables["titleSlug"])
            answer = answers[len(seen) - 1]
            return GraphQLResult(
                data=answer.get("data"),
                errors=tuple(answer.get("errors", ())),
                transport_error=answer.get("transport"),
            )

        problems = [SimpleNamespace(title_slug=f"p{n}") for n in range(len(answers))]
        found = _statements.fetch_statements(post, problems)
        rows.append(
            {
                "answers": answers,
                "asked": asked,
                "statements": [_told(item) for item in found.statements],
                "attempted": found.attempted,
                "reason": found.reason,
                "complete": found.complete,
                "log": log.take(),
            }
        )
    write_golden("net_statement_fetch", rows)

    rows = []
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "new" / "statements.json"
        items = [
            _statements.Statement("b", "B \u2028", "Hard", '<a href="x">\n\t</a>'),
            _statements.Statement("a", "zażółć \U0001f600", "", "c"),
        ]
        for stamp, chosen in [(0.0, []), (1766575801.25, items), (1e16, items[:1])]:
            written = _statements.write_statements(path, chosen, fetched_at=stamp)
            rows.append(
                {
                    "fetchedAt": stamp,
                    "statements": [_told(item) for item in chosen],
                    "written": written,
                    "text": path.read_text(encoding="utf-8"),
                    "mode": path.stat().st_mode & 0o777,
                }
            )
    write_golden("net_statement_write", rows)

    row = {"titleSlug": "a", "title": "A", "difficulty": "Easy", "content": "c"}
    texts = [
        None,
        "{",
        "[]",
        "{}",
        *(
            json.dumps({"version": version, "statements": [row]})
            for version in (1, 1.0, True, False, 2, "1", None)
        ),
        json.dumps({"version": 1}),
        json.dumps({"version": 1, "statements": {}}),
        json.dumps(
            {
                "version": 1,
                "statements": [
                    row,
                    None,
                    7,
                    row | {"content": ""},
                    row | {"titleSlug": "b"},
                    row | {"title": "again"},
                ],
            }
        ),
    ]
    rows = []
    with tempfile.TemporaryDirectory() as folder:
        for text in texts:
            path = Path(folder) / "statements.json"
            path.unlink(missing_ok=True)
            if text is not None:
                path.write_text(text, encoding="utf-8")
            found = _statements.read_statements(path)
            log.take()
            rows.append(
                {
                    "file": text,
                    "cached": [[key, *_told(item)] for key, item in found.items()],
                }
            )
    write_golden("net_statement_read", rows)


def _counts(easy: object, medium: object = 2, hard: object = 3) -> list:
    return [
        {"difficulty": "All", "count": 9},
        {"difficulty": "Hard", "count": hard},
        {"difficulty": "Easy", "count": easy},
        {"difficulty": "Medium", "count": medium},
    ]


def _payload(total: object, solved: object) -> dict[str, object]:
    return {
        "allQuestionsCount": total,
        "matchedUser": {"submitStatsGlobal": {"acSubmissionNum": solved}},
    }


PAYLOADS = [
    None,
    [],
    {},
    _payload(_counts(100), _counts(1)),
    _payload(_counts(1), _counts(100, 50, 9)),
    _payload(_counts(-1), _counts(-5)),
    _payload(_counts(0), [*_counts(1), {"difficulty": "Easy", "count": 7}]),
    _payload([None, 5, "x", *_counts(4)], _counts(1)),
    *(_payload(_counts(100), _counts(bad)) for bad in (True, 1.0, "1", None, [1])),
    _payload(_counts(100), _counts(1)[:3]),
    _payload(_counts(100)[1:3], _counts(1)),
    _payload(None, _counts(1)),
    _payload({}, _counts(1)),
    _payload(_counts(1), [{"count": 1}, {"difficulty": ["Easy"], "count": 1}]),
    {"allQuestionsCount": _counts(1), "matchedUser": None},
    {"allQuestionsCount": _counts(1), "matchedUser": []},
    {"allQuestionsCount": _counts(1), "matchedUser": {}},
    {
        "allQuestionsCount": _counts(1),
        "matchedUser": {"submitStatsGlobal": None},
    },
]


def _shown(found: _progress.Progress | None) -> dict[str, object] | None:
    if found is None:
        return None
    return {
        "solved": list(found.solved.items()),
        "total": list(found.total.items()),
        "fetchedAt": found.fetched_at,
        "solvedAll": found.solved_all,
        "totalAll": found.total_all,
        "remaining": [found.remaining(n) for n in _progress.DIFFICULTIES],
    }


def _progress_rows() -> None:
    log = Lines(_progress.__name__)
    write_golden(
        "net_progress_parse",
        [
            {
                "data": data,
                "progress": _shown(_progress.parse_progress(data, fetched_at=12.5)),
            }
            for data in PAYLOADS
        ],
    )

    good = {"solved": {"Hard": 1, "Easy": 2, "Medium": 3, "All": 6}}
    good |= {"total": {"Easy": 9, "Medium": 9, "Hard": 9}}
    good |= {"version": 1, "fetched_at": 5}
    changes: list[dict[str, object]] = [
        {},
        {"fetched_at": 1766575801.25},
        *({"version": v} for v in (1.0, True, False, 2, "1", None)),
        *({"fetched_at": v} for v in (True, "5", None)),
        *({"solved": v} for v in (None, [], {}, {"Easy": 1, "Medium": 1})),
        {"total": {"Easy": 1.0, "Medium": 1, "Hard": 1}},
        {"total": {"Easy": True, "Medium": 1, "Hard": 1}},
        {"total": {"Easy": -1, "Medium": 1, "Hard": 1}},
    ]
    texts = [None, "{", "[]", "{}", *(json.dumps(good | c) for c in changes)]
    rows: list[dict[str, object]] = []
    with tempfile.TemporaryDirectory() as folder:
        for text in texts:
            path = Path(folder) / "progress.json"
            path.unlink(missing_ok=True)
            if text is not None:
                path.write_text(text, encoding="utf-8")
            rows.append(
                {
                    "file": text,
                    "progress": _shown(_progress.read_progress_cache(path)),
                }
            )
    write_golden("net_progress_read", rows)

    log.take()
    rows = []
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "new" / "progress.json"
        # Each row starts from the file the one before left.
        for answer in [
            {"transport": "HTTP 429"},
            {"data": PAYLOADS[3]},
            {"errors": ["a", "b"]},
            {},
            {"data": {}},
            {"data": PAYLOADS[4]},
            {"transport": "", "errors": []},
        ]:
            asked: list[object] = []

            def post(_query, variables, answer=answer, seen=asked):
                seen.append(variables)
                return GraphQLResult(
                    data=answer.get("data"),
                    errors=tuple(answer.get("errors", ())),
                    transport_error=answer.get("transport"),
                )

            found = _progress.refresh_progress(post, "kuhy", path, now=7.5)
            rows.append(
                {
                    "answer": answer,
                    "asked": asked,
                    "progress": _shown(found),
                    "file": path.read_text(encoding="utf-8") if path.exists() else None,
                    "log": log.take(),
                }
            )
    write_golden("net_progress_refresh", rows)


def main() -> None:
    """Write every golden file of this group."""
    _netcheck_rows()
    _incident_rows()
    _memo_rows()
    _statement_rows()
    _progress_rows()


if __name__ == "__main__":
    main()
