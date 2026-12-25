#!/usr/bin/env python3
"""Write what the Python projection answers, for the Dart port's tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from datetime import date, datetime, timedelta
import logging
import os
from pathlib import Path
import sys
from unittest import mock

from dart_parity_study import write_golden

from leetcode_guard import (
    _cli_difficulty,
    _postmortem_cli,
    _projection,
    _projection_text,
    _scenario,
    _scenario_text,
)
from leetcode_guard._daycost import day_cost, what_if
from leetcode_guard._difficulty_resolve import ResolveResult
from leetcode_guard._progress import Progress

NAMES = ("Easy", "Medium", "Hard")
TARGETS = [
    "31.07.2027", " 1.2.2027 ", "001.012.2027", "2027-07-31", "20270731",
    "2027-W30", "2027-W30-7", "2027W301", "2027-W53", "2026-W53-5", "2027W30-1",
    "0000-01-01", "0000-W01", "31.06.2027", "1.1.27", "1..2027", "-1.1.2027",
    "1.100.2027", "", "tomorrow", "2027-7-31", "2027-W00-1", "a.b.c",
]  # fmt: skip
# solved, total, fetched at (local wall clock)
PROGRESS = [
    None,
    ((55, 40, 3), (965, 2000, 900), (2026, 9, 19, 15, 31, 0)),
    ((1, 3, 0), (16, 16, 0), (2026, 1, 2, 3, 4, 59)),
    ((5, 7, 9), (4, 2000, 16), (2027, 7, 1, 0, 0, 0)),
    ((1, 1, 1), (2000, 80, 160), (2027, 7, 1, 12, 0, 0)),
]
# today, target, charged, banked, debt, free offsets, sick offsets, base
PROJECTIONS = [
    ("2026-12-25", "2027-07-31", False, 0, 0, [], [], None),
    ("2026-12-25", "2027-07-31", True, 30, 12, [1, 2, 3], [4, 5], None),
    ("2026-12-25", "2027-01-03", False, 1000, 500, [], [2], None),
    ("2026-12-25", "2027-01-03", False, 4, 1, [0, 1], [1, 2], 3),
    ("2026-12-25", "2026-12-25", True, 0, 3, [], [], None),
    ("2026-12-25", "2026-12-20", False, 0, 3, [], [], None),
    ("2026-09-01", "2026-10-20", False, 0, 7, [], [], None),
    ("2026-09-01", "2026-10-20", False, 0, 7, [], [], 5),
]


def progress_of(spec: tuple[tuple[int, ...], ...] | None) -> Progress | None:
    """The Progress of one ``PROGRESS`` entry."""
    if spec is None:
        return None
    solved, total, stamp = spec
    return Progress(
        solved=dict(zip(NAMES, solved, strict=True)),
        total=dict(zip(NAMES, total, strict=True)),
        fetched_at=datetime(*stamp).astimezone().timestamp(),
    )


def dates() -> list[dict[str, object]]:
    """Targets typed by a person, and the default ones."""
    rows: list[dict[str, object]] = []
    for text in TARGETS:
        day = _projection.parse_target(text)
        rows.append({"parse": text, "day": day and day.isoformat()})
    for today in ("2026-12-25", "2027-07-31", "2027-08-01", "2028-02-29"):
        day = _projection.default_target(date.fromisoformat(today))
        text = _projection.format_target(day)
        rows.append({"today": today, "day": day.isoformat(), "text": text})
    return rows


def projection_row(spec: tuple, progress: tuple | None) -> dict[str, object]:
    """One projection with everything it says."""
    today_text, target, charged, banked, debt, free, sick, base = spec
    today = date.fromisoformat(today_text)
    free_days = {today + timedelta(days=n) for n in free}
    sick_days = {today + timedelta(days=n) for n in sick}
    position = _projection.Position(
        today=today,
        charged_today=charged,
        available=banked,
        debt_outstanding=debt,
        is_sick=sick_days.__contains__,
    )
    standing = progress_of(progress)
    result = _projection.project(
        date.fromisoformat(target),
        position,
        is_free=free_days.__contains__,
        progress=standing,
        cost_of=day_cost if base is None else what_if(base),
    )
    return {
        "spec": spec,
        "progress": progress,
        "firstDay": result.first_day.isoformat(),
        "counts": [result.gated_days, result.free_days, result.sick_days],
        "money": [result.base_cost, result.required, result.rules_demand],
        "debt": [result.repaid_by_rules, result.debt_left_by_rules],
        "projected": result.projected,
        "lines": _projection_text.projection_lines(result, standing),
    }


def projection() -> list[dict[str, object]]:
    """Dates, standings and projections."""
    rows = dates()
    rows.extend(
        {"standing": spec, "lines": _projection_text.progress_lines(progress_of(spec))}
        for spec in PROGRESS
    )
    rows.extend(
        projection_row(spec, progress) for spec in PROJECTIONS for progress in PROGRESS
    )
    return rows


# base price, goal counts
SCENARIOS = [
    (2, {"Easy": 100}),
    (2, {"Easy": 837, "Medium": 100}),
    (3, {"Hard": 10, "Easy": 1}),
    (1, {"Easy": 0}),
    (5, {"Easy": 5000, "Hard": 901}),
    (2, {"Medium": 41}),
]
# today, target, banked, debt, free offsets
CALENDARS = [
    ("2026-12-25", "2027-07-31", 0, 0, []),
    ("2026-12-25", "2027-01-03", 1000, 0, [1, 2]),
    ("2026-12-25", "2026-12-25", 0, 3, [0]),
    ("2026-12-25", "2026-12-28", 0, 0, []),
    ("2026-12-28", "2027-01-02", 0, 4, [3]),
    ("2026-09-01", "2026-09-30", 0, 0, []),
    ("2026-10-01", "2026-10-20", 0, 7, [8]),
    ("2026-12-25", "2027-01-03", 0, 0, list(range(1, 5000))),
]


def scenario_row(calendar: tuple, base: int, counts: dict[str, int]) -> dict:
    """One what-if with everything it says."""
    today_text, target, banked, debt, free = calendar
    today = date.fromisoformat(today_text)
    free_days = {today + timedelta(days=n) for n in free}
    progress = progress_of(PROGRESS[1])
    assert progress is not None
    position = _projection.Position(
        today=today,
        charged_today=False,
        available=banked,
        debt_outstanding=debt,
        is_sick=lambda _: False,
    )
    projected = _projection.project(
        date.fromisoformat(target),
        position,
        is_free=free_days.__contains__,
        progress=progress,
        cost_of=what_if(base),
    )
    goal = _scenario.Goal(counts=counts)
    result = _scenario.build_scenario(
        base, goal, progress, projected, is_free=free_days.__contains__
    )
    price = result.exact_price
    return {
        "calendar": calendar,
        "base": base,
        "goal": counts,
        "progress": PROGRESS[1],
        "needed": result.needed,
        "forced": result.forced,
        "price": None if price is None else [price.numerator, price.denominator],
        "minimal": result.minimal_price,
        "days": [
            day and day.isoformat()
            for day in (result.lands_on, result.minimal_lands_on)
        ],
        "prices": _scenario_text.prices_line(base),
        "lines": _scenario_text.scenario_lines(result, goal, progress),
    }


def scenarios() -> list[dict[str, object]]:
    """Every goal on every calendar, and prices that are exact ties."""
    rows = [
        scenario_row(calendar, base, counts)
        for calendar in CALENDARS
        for base, counts in SCENARIOS
    ]
    # Tue-Thu eighths: the price's second decimal is then a tie.
    rows.extend(
        scenario_row(("2026-12-25", "2026-12-30", 0, 0, []), 2, {"Easy": 55 + short})
        for short in range(1, 40)
    )
    return rows


# credited problems, those still unknown after the run, the run's counts
BACKFILLS = [
    (0, 0, (0, 0, 0, 0, 0, 0)),
    (7, 2, (3, 1, 2, 1, 1, 0)),
    (40, 30, (1, 25, 9, 4, 20, 6)),
]
# stdout, stderr, exit code
TUTOR_RUNS = [
    ("", "", 0),
    ("report\n", "", 0),
    ("pending\n\n  ", "warn \t\n", 75),
    ("a\r\nb\rc", "d\r\n", 1),
    ("out ", "x" * 1990 + "\U0001f600" * 20 + "end\n", 3),
]
ENVIRONMENTS = [
    {},
    {"LCG_TUTOR_PYTHON": "", "LCG_TUTOR_DIR": ""},
    {"LCG_TUTOR_PYTHON": "/opt/py", "LCG_TUTOR_DIR": "/opt/tutor"},
]


def backfill_row(credited: int, unknown: int, counts: tuple) -> dict[str, object]:
    """What the backfill command prints for one outcome of the resolver."""
    slugs = [f"p{n}" for n in range(credited)]
    table = mock.Mock()
    table.level = lambda slug: None if slug in slugs[:unknown] else "Easy"
    said: list[str] = []
    patches = {
        "load_ledger": mock.Mock(),
        "build_client": mock.Mock(),
        "credited_slugs": mock.Mock(return_value=slugs),
        "resolve_difficulties": mock.Mock(return_value=ResolveResult(*counts)),
        "load_weights": mock.Mock(return_value=table),
    }
    with (
        mock.patch.multiple(_cli_difficulty, **patches),
        mock.patch("builtins.print", said.append),
    ):
        code = _cli_difficulty.cmd_backfill_difficulty(max_fetch=5)
    return {
        "backfill": [credited, unknown, list(counts)],
        "code": code,
        "lines": said,
    }


def command_line() -> list[dict[str, object]]:
    """The two commands: what they print and what they run."""
    rows = [backfill_row(*case) for case in BACKFILLS]
    for env in ENVIRONMENTS:
        with mock.patch.dict(os.environ, {"HOME": "/home/someone", **env}, clear=True):
            argv, cwd = _postmortem_cli.tutor_command("arrays")
        rows.append({"env": env, "argv": argv, "cwd": str(cwd)})
    for out, err, status in TUTOR_RUNS:
        script = 'printf %s "$1"; printf %s "$2" >&2; exit "$3"'
        argv = ["/bin/sh", "-c", script, "sh", out, err, str(status)]
        with mock.patch.dict(os.environ, {"LC_ALL": "C.UTF-8"}):
            code, output = _postmortem_cli.run_tutor(argv, Path("/"))
        rows.append({"run": [out, err, status], "code": code, "output": output})
    return rows


def main() -> int:
    """Write every golden file of the group."""
    logging.disable(logging.CRITICAL)
    write_golden("projection", projection())
    write_golden("scenario", scenarios())
    write_golden("proj_cli", command_line())
    return 0


if __name__ == "__main__":
    sys.exit(main())
