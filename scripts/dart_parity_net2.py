#!/usr/bin/env python3
"""Write what the Python profile and difficulty-lookup modules answer.

For the Dart port's tests. No network: every request is a stand-in, and every
file lives in a temporary folder that never shows in the output.
"""

from __future__ import annotations

from datetime import date
import json
import logging
from pathlib import Path
import tempfile
from types import SimpleNamespace

from dart_net2_common import Lines, put, text_of
from dart_net2_difficulty import mark_rows, resolve_rows
from dart_parity_study import write_golden

from leetcode_guard import _profile, _profile_cache, _profile_query
from leetcode_guard._leetcode import GraphQLResult


def pairs(counts: dict[str, int] | None) -> list[list[object]] | None:
    return None if counts is None else [[k, v] for k, v in counts.items()]


def shown(profile: _profile.Profile | None) -> dict[str, object] | None:
    if profile is None:
        return None
    return {
        "solved": pairs(profile.solved),
        "total": pairs(profile.total),
        "calendar": pairs(profile.calendar),
        "acceptance": profile.acceptance_rate,
        "fetchedAt": profile.fetched_at,
        "credits": profile.credit_count,
    }


def counts(easy: int, medium: int, hard: int, key: str = "count") -> list[object]:
    names = ("All", "Easy", "Medium", "Hard")
    values = (easy + medium + hard, easy, medium, hard)
    return [{"difficulty": n, key: v} for n, v in zip(names, values, strict=True)]


def submissions(total: object) -> list[object]:
    return [
        {"difficulty": "Easy", "count": 1, "submissions": 5},
        {"difficulty": "All", "count": 2, "submissions": total},
    ]


def answer(
    *, accepted: object = 213, tried: object = 846, calendar: object = None
) -> dict[str, object]:
    return {
        "allQuestionsCount": counts(972, 2131, 984),
        "matchedUser": {
            "submitStatsGlobal": {
                "acSubmissionNum": [
                    {**row, "submissions": accepted} for row in counts(142, 0, 0)
                ],
                "totalSubmissionNum": [
                    {**row, "submissions": tried} for row in counts(142, 0, 0)
                ],
            },
            "userCalendar": calendar,
        },
    }


def calendar_of(payload: object) -> dict[str, object]:
    return {"submissionCalendar": payload}


CALENDARS: list[object] = [
    None,
    [],
    "text",
    {},
    calendar_of(None),
    calendar_of(7),
    calendar_of("not json"),
    calendar_of("[1]"),
    calendar_of("{}"),
    calendar_of({}),
    calendar_of('{"1792627200": 3, "1792713600": 0}'),
    calendar_of({"1792713600": 2, "1792627200": 3}),
    calendar_of('{"1792627200": 3, "1792627201": 4, "007": 1}'),
    calendar_of('{"253402300799": 1}'),
    calendar_of('{"-5": 1}'),
    calendar_of('{"1.5": 1}'),
    calendar_of('{"": 1}'),
    calendar_of('{" 5": 1}'),
    calendar_of('{"5": -1}'),
    calendar_of('{"5": 1.0}'),
    calendar_of('{"5": true}'),
    calendar_of('{"5": "1"}'),
    calendar_of('{"5": 1, "x": 1}'),
]

DATAS: list[object] = [
    None,
    [],
    {},
    answer(),
    answer(calendar=calendar_of('{"1792627200": 3}')),
    answer(accepted=0, tried=0),
    answer(accepted=0, tried=4),
    answer(accepted=None),
    answer(tried=True),
    answer(accepted=-1),
    answer(tried="846"),
    {**answer(), "matchedUser": None},
    {**answer(), "allQuestionsCount": []},
    {
        "allQuestionsCount": counts(1, 2, 3),
        "matchedUser": {
            "submitStatsGlobal": {"acSubmissionNum": counts(1, 0, 0)},
        },
    },
    {
        "allQuestionsCount": counts(1, 2, 3),
        "matchedUser": {
            "submitStatsGlobal": {
                "acSubmissionNum": [*counts(1, 0, 0), "junk"],
                "totalSubmissionNum": {"All": 1},
            },
        },
    },
    {
        "allQuestionsCount": counts(1, 2, 3),
        "matchedUser": {
            "submitStatsGlobal": {
                "acSubmissionNum": [*counts(1, 0, 0), *submissions(1)],
                "totalSubmissionNum": submissions(8),
            },
        },
    },
]


def parse_rows() -> None:
    write_golden(
        "net2_profile_query",
        [
            {
                "query": _profile_query.PROFILE_QUERY,
                "variables": _profile_query.profile_variables("kuhy"),
            }
        ],
    )
    write_golden(
        "net2_profile_parse",
        [
            {
                "data": data,
                "profile": shown(
                    _profile.parse_profile(data, fetched_at=12.5, credit_count=3)
                ),
            }
            for data in DATAS
        ],
    )
    write_golden(
        "net2_profile_calendar",
        [
            {"raw": raw, "days": pairs(_profile.parse_calendar(raw))}
            for raw in CALENDARS
        ],
    )
    ratios = [(a, t) for t in range(1, 90) for a in range(0, t + 1, 1 + t // 20)]
    ratios += [(a, 800) for a in range(0, 801, 2)] + [(a, 2000) for a in range(5, 200)]
    write_golden(
        "net2_profile_rates",
        [
            [
                a,
                t,
                _profile._acceptance(
                    answer(accepted=a, tried=t)["matchedUser"]["submitStatsGlobal"]
                ),
            ]
            for a, t in ratios
        ],
    )


def streak_rows() -> None:
    days = [
        {},
        {"2026-10-20": 0},
        {"2026-10-23": 1},
        {"2026-10-22": 1, "2026-10-21": 2},
        {"2026-10-21": 1, "2026-10-20": 1},
        {
            "2026-03-01": 1,
            "2026-02-28": 1,
            "2026-02-27": 1,
            "2026-10-23": 4,
            "2026-10-22": 0,
            "2026-10-21": 1,
        },
        {"2025-12-31": 1, "2026-01-01": 1},
    ]
    today = date(2026, 10, 23)
    write_golden(
        "net2_profile_streaks",
        [
            {"calendar": one, "today": str(today), "runs": _profile.streaks(one, today)}
            for one in days
        ],
    )


def cache_file(**changes: object) -> str:
    good: dict[str, object] = {
        "version": 1,
        "fetched_at": 1000.0,
        "credits": 2,
        "solved": {"Hard": 3, "Easy": 1, "Medium": 2, "All": 6},
        "total": {"Easy": 10, "Medium": 20, "Hard": 30},
        "calendar": {"2026-10-22": 3},
        "acceptance_rate": 25.2,
    }
    return json.dumps({**good, **changes})


CACHES: list[str | None] = [
    None,
    "not json",
    "[1]",
    "null",
    cache_file(),
    cache_file(version=True),
    cache_file(version=1.0),
    cache_file(version=2),
    cache_file(version="1"),
    cache_file(fetched_at=1000),
    cache_file(fetched_at=True),
    cache_file(fetched_at="1000"),
    cache_file(credits=2.0),
    cache_file(credits=True),
    cache_file(acceptance_rate=None),
    cache_file(acceptance_rate=25),
    cache_file(solved=None),
    cache_file(solved={"Easy": 1, "Medium": 2}),
    cache_file(total={"Easy": 1, "Medium": 2, "Hard": True}),
    cache_file(total=[1, 2, 3]),
    cache_file(calendar=None),
    cache_file(calendar={}),
    cache_file(calendar=[]),
    cache_file(calendar={"2026-10-22": 1.5}),
    cache_file(calendar={"2026-10-22": False}),
]


def cache_rows(folder: Path) -> None:
    lines = Lines("leetcode_guard._profile_cache")
    path = folder / "profile_cache.json"
    reads = []
    for text in CACHES:
        put(path, text)
        reads.append(
            {"file": text, "profile": shown(_profile_cache.read_profile_cache(path))}
        )
    write_golden("net2_profile_cache_read", reads)

    good = {"data": answer(calendar=calendar_of('{"1792627200": 3}'))}
    cases: list[tuple[str | None, float, int, dict[str, object]]] = [
        (None, 1000.5, 2, good),
        (cache_file(), 1000.0, 2, good),
        (cache_file(), 1899.9, 2, good),
        (cache_file(), 1900.0, 2, good),
        (cache_file(), 999.0, 2, good),
        (cache_file(), 1001.0, 3, good),
        (cache_file(), 5000.0, 2, {"transport": "HTTP 500"}),
        (cache_file(), 5000.0, 2, {"errors": ["That user does not exist.", "no"]}),
        (cache_file(), 5000.0, 2, {}),
        (None, 5000.0, 2, {"data": {"matchedUser": None}}),
        (cache_file(), 5000.0, 2, {"errors": ["half"], "data": answer()}),
        (None, 7000.25, 0, {"data": answer(accepted=0, tried=0)}),
    ]
    progress = folder / "progress_cache.json"
    _profile_cache.PROGRESS_CACHE_FILE = progress
    rows = []
    for text, now, credits, reply in cases:
        put(path, text)
        put(progress, None)
        lines.lines.clear()
        asked: list[object] = []

        def post(
            query: str,
            variables: dict[str, object],
            reply: dict[str, object] = reply,
            asked: list[object] = asked,
        ) -> GraphQLResult:
            asked.append(variables)
            return GraphQLResult(
                data=reply.get("data"),
                errors=tuple(reply.get("errors", ())),
                transport_error=reply.get("transport"),
            )

        client = SimpleNamespace(post=post, username="kuhy")
        found = _profile_cache.refresh_profile(
            now=now, credit_count=credits, build=lambda: client, cache_path=path
        )
        rows.append(
            {
                "cache": text,
                "now": now,
                "credits": credits,
                "answer": reply,
                "asked": asked,
                "profile": shown(found),
                "file": text_of(path),
                "progress": text_of(progress),
                "log": list(lines.lines),
            }
        )
    write_golden("net2_profile_refresh", rows)


def main() -> None:
    for name in (
        "_profile",
        "_difficulty_negative",
        "_difficulty_resolve",
        "_ledger_io",
        "_pool_cache",
    ):
        Lines(f"leetcode_guard.{name}")
    parse_rows()
    streak_rows()
    with tempfile.TemporaryDirectory() as name:
        cache_rows(Path(name))
        mark_rows(Path(name))
        resolve_rows(Path(name))


if __name__ == "__main__":
    main()
