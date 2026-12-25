#!/usr/bin/env python3
"""Write what the lock's view rules answer, for the Dart port's tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from dataclasses import asdict, astuple
from datetime import date, datetime
import random
import sys
from types import SimpleNamespace
from typing import Any
from unittest import mock

from dart_parity_study import write_golden

from leetcode_guard import (
    _status_unit,
    _view_types,
    _viewmodel,
    _viewmodel_lines,
    _viewmodel_marks,
    _viewmodel_phase,
)
from leetcode_guard._curriculum import Blocks, Curriculum, Theory, Unit
from leetcode_guard._debt import Debt
from leetcode_guard._gate import GateDecision, GateState
from leetcode_guard._pool_resolve import PoolResolution
from leetcode_guard._problem import Problem
from leetcode_guard._review_due import DueRead, DueStatus
from leetcode_guard._submissions import ProbeStatus
from leetcode_guard._viewmodel_source import ViewSource

UNITS = [("arrays", ["array"]), ("stacks", ["stack"]), ("graphs", ["graph"])]
TAGS = ["array", "stack", "graph", "new"]


def _problem(rng: random.Random, n: int) -> dict[str, Any]:
    """One row of the pool query."""
    return {
        "titleSlug": f"p{n}",
        "title": rng.choice([f"Problem {n}", f"Ünï 𝔸 {n}"]),
        "difficulty": rng.choice(["Easy", "Easy", "Medium", "Hard"]),
        "acRate": rng.choice([12.5, 48.5, 49.5, 73.0, 99.9]),
        "paidOnly": rng.random() < 0.15,
        "topicTags": [{"slug": t} for t in rng.sample(TAGS, rng.randrange(3))],
    }


def _parsed(row: dict[str, Any]) -> Problem:
    """The row as Python holds it."""
    return Problem(
        frontend_id="",
        title=row["title"],
        title_slug=row["titleSlug"],
        difficulty=row["difficulty"],
        ac_rate=row["acRate"],
        paid_only=row["paidOnly"],
        status=None,
        topics=tuple(t["slug"] for t in row["topicTags"]),
    )


def _blocks(theory: list[str] | None) -> Blocks | None:
    """The three units with these theory states."""
    if theory is None:
        return None
    units = tuple(Unit(name, frozenset(tags)) for name, tags in UNITS)
    return Blocks(Curriculum(units), tuple(Theory(state) for state in theory))


def _line(line: _viewmodel_lines.ProblemLine) -> list[object]:
    """One row as the Dart test reads it."""
    return [
        line.label,
        line.url,
        line.slug,
        line.mark,
        line.difficulty,
        line.delayed,
    ]


def _rows_case(rng: random.Random) -> dict[str, object]:
    """One pool, narrowed to a unit and formatted."""
    count = rng.choice([0, 3, 8, 20, 30])
    problems = [_problem(rng, n) for n in range(count)]
    states = [state.value for state in Theory]
    theory = rng.choice([None, [rng.choice(states) for _ in UNITS]])
    delayed = [[f"p{n}", 5.0] for n in rng.sample(range(30), rng.choice([0, 0, 2, 16]))]
    asked: dict[str, Any] = {
        "problems": problems,
        "theory": theory,
        "delayed": delayed,
        "unit": rng.choice(["", "arrays", "stacks", "graphs", "gone"]),
        "easy_only": rng.random() < 0.5,
        "solved": [f"p{n}" for n in range(30) if rng.random() < 0.2],
        "limit": rng.choice([0, 2, 8, 40]),
        "narrowed": rng.random() < 0.3,
    }
    pool = PoolResolution(
        problems=tuple(_parsed(row) for row in problems),
        source="cache",
        notes=(),
        blocks=_blocks(theory),
        delayed=tuple((slug, at) for slug, at in delayed),
    )
    own = _viewmodel_lines.unit_problems(
        pool, asked["unit"], easy_only=asked["easy_only"]
    )
    lines, dropped = _viewmodel_lines.format_lines(
        own,
        pool,
        asked["limit"],
        frozenset(asked["solved"]),
        narrowed=asked["narrowed"],
    )
    return asked | {
        "own": [p.title_slug for p in own],
        "same": own is pool.problems,
        "lines": [_line(line) for line in lines],
        "dropped": list(dropped),
    }


def rows() -> list[dict[str, object]]:
    """Random pools, units and solved sets."""
    rng = random.Random(20261225)
    return [_rows_case(rng) for _ in range(80)]


def marks() -> list[dict[str, object]]:
    """The acknowledged solves and the warning notes."""
    answers: list[dict[str, object]] = []
    for count in range(6):
        dropped = [f"Title {n}" for n in range(count)]
        text = _viewmodel_marks.accepted_prefix(tuple(dropped))
        answers.append({"dropped": dropped, "prefix": text})
    for present in (False, True):
        for integrity in (False, True):
            for refused in (0, 3):
                balance = SimpleNamespace(integrity_ok=integrity, discounted=refused)
                notes = _viewmodel_marks.notes_for(
                    SimpleNamespace(balance=balance),
                    SimpleNamespace(auth=SimpleNamespace(present=present)),
                )
                asked = {"signed_in": present, "integrity": integrity}
                answers.append(asked | {"refused": refused, "notes": list(notes)})
    return answers


def fallback() -> list[dict[str, object]]:
    """What a run of repaints logs about a unit without Easy rows."""
    calls = [("a", True), ("a", True), ("b", True), ("a", False), ("a", True)]
    answers: list[dict[str, object]] = []
    _viewmodel_lines.WARNED.clear()
    with mock.patch.object(_viewmodel_lines, "_logger") as logger:
        for unit, empty in calls:
            logger.reset_mock()
            _viewmodel_lines.note_easy_fallback(unit, empty=empty)
            logged = [c.args[0] % c.args[1:] for c in logger.warning.call_args_list]
            answers.append({"unit": unit, "empty": empty, "logged": logged})
    _viewmodel_lines.WARNED.clear()
    return answers


def _view(rng: random.Random) -> dict[str, Any]:
    """What a phase view holds."""
    counts = [None, 0, 3, 12]
    return {
        "unit": rng.choice(["", "arrays"]),
        "phase": rng.choice(["theory", "theory", "solve", "none"]),
        "solved": rng.randrange(4),
        "total": rng.choice([0, 9]),
        "cards_taught": rng.choice(counts),
        "cards_total": rng.choice(counts),
        "lessons_ready": rng.random() < 0.7,
        "learn_target": rng.choice([None, ["algo", "m1"], ["algo", "m1"]]),
        "cards_unreviewed": rng.choice(counts),
        "cards_flagged": rng.choice(counts),
        "step": rng.choice(["learn", "review", "edit"]),
        "fix_card": rng.choice([None, "", "c7"]),
        "rework_target": rng.choice([None, ["algo", "m1"]]),
    }


def _screen(screen: _viewmodel_phase.PhaseScreen) -> dict[str, object]:
    """A screen as the Dart test reads it."""
    row = screen.review
    line = None if row is None else _viewmodel_phase.review_line(row)
    return {
        "phase": screen.phase,
        "unit": screen.unit,
        "card": None if screen.card is None else list(astuple(screen.card)),
        "bar": screen.unit_bar,
        "rework": None if screen.rework is None else list(screen.rework),
        "line": None if line is None else _line(line),
        "count": None if row is None else row.count,
        "unit_list": screen.unit_list,
        "easy_only": screen.easy_only,
        "rows": screen.rows,
    }


def _phase_case(rng: random.Random) -> dict[str, object]:
    """One view and one answer about due cards."""
    view = None if rng.random() < 0.05 else _view(rng)
    due = rng.choice([None, "due", "due", "clear", "unknown"])
    target = rng.choice([None, ["algo", "m2"], ["algo", "m2"]])
    review = None
    if due is not None:
        key = None if target is None else (target[0], target[1])
        review = DueRead(DueStatus(due), 4, key)
    held = None
    if view is not None:
        pairs = {
            name: None if view[name] is None else tuple(view[name])
            for name in ("learn_target", "rework_target")
        }
        held = SimpleNamespace(**(view | pairs), minutes_per_credit=12)
    screen = _viewmodel_phase.build_phase_screen(held, review)
    asked = {"view": view, "due": due, "target": target}
    return asked | {"screen": _screen(screen)}


def phases() -> list[dict[str, object]]:
    """Every screen, and the routes beside them."""
    rng = random.Random(20261225)
    answers = [_phase_case(rng) for _ in range(150)]
    key = ("algo", "m1")
    routes = [
        _viewmodel_phase.rework_route(key, "two-sum"),
        _viewmodel_phase.edit_route("algo", "c1"),
        _viewmodel_phase.review_route(key),
    ]
    checked = ["/review/a/b", "https://leetcode.com/review/", "/learn/a/b"]
    is_review = [_viewmodel_phase.is_review_route(url) for url in checked]
    answers.append({"routes": routes, "checked": checked, "is_review": is_review})
    return answers


def _model_case(rng: random.Random) -> dict[str, object]:
    """One whole repaint."""
    problems = [_problem(rng, n) for n in range(rng.choice([0, 3, 12]))]
    theory = rng.choice([None, ["done", "pending", "none"]])
    view = rng.choice([None, _view(rng)])
    asked: dict[str, Any] = {
        "problems": problems,
        "theory": theory,
        "delayed": rng.choice([[], [["p1", 5.0]]]),
        "view": view,
        "due": rng.choice([None, "due", "clear"]),
        "solved": [f"p{n}" for n in range(12) if rng.random() < 0.6],
        "limit": rng.choice([2, 8]),
        "state": rng.choice([state.value for state in GateState]),
        "day": rng.choice(["2026-12-22", "2026-12-26"]),
        "cost": rng.choice([0, 1, 2]),
        "needed": rng.choice([0, 1, 3, 12]),
        "available": rng.choice([-2, 0, 5]),
        "discounted": rng.choice([0, 3]),
        "integrity": rng.random() < 0.8,
        "owed": rng.choice([0, 7]),
        "repaid": rng.choice([0, 9]),
        "usable": rng.random() < 0.7,
        "at": rng.choice(["2026-12-25T07:05:09", "2026-12-25T23:59:59"]),
        "signed_in": rng.random() < 0.5,
        "escape": rng.random() < 0.5,
    }
    pool = PoolResolution(
        problems=tuple(_parsed(row) for row in problems),
        source="cache",
        notes=(),
        blocks=_blocks(theory),
        delayed=tuple((slug, at) for slug, at in asked["delayed"]),
    )
    held = None
    if view is not None:
        pairs = {
            name: None if view[name] is None else tuple(view[name])
            for name in ("learn_target", "rework_target")
        }
        held = SimpleNamespace(**(view | pairs), minutes_per_credit=12)
    review = None
    if asked["due"] is not None:
        review = DueRead(DueStatus(asked["due"]), 4, ("algo", "m2"))
    source = ViewSource(
        pool=pool,
        auth=SimpleNamespace(present=asked["signed_in"]),
        limit=asked["limit"],
        solved_slugs=frozenset(asked["solved"]),
        phase=held,
        review=review,
    )
    decision = GateDecision(
        state=GateState(asked["state"]),
        day=date.fromisoformat(asked["day"]),
        cost=asked["cost"],
        balance=SimpleNamespace(
            available=asked["available"],
            discounted=asked["discounted"],
            integrity_ok=asked["integrity"],
        ),
        debt=Debt(owed=asked["owed"], repaid=asked["repaid"], missed_days=1),
        needed=asked["needed"],
        charge=None,
        reason="",
    )
    status = ProbeStatus.OK if asked["usable"] else ProbeStatus.UNVERIFIABLE
    model = _viewmodel.build_viewmodel(
        decision,
        source,
        SimpleNamespace(status=status),
        checked_at=datetime.fromisoformat(asked["at"]),
        show_escape=asked["escape"],
    )
    answer = {
        "headline": model.headline,
        "balance": model.balance_line,
        "status": model.status_line,
        "notes": list(model.notes),
        "problems": [_line(line) for line in model.problems],
        "unlocked": model.unlocked,
        "escape": model.show_escape,
        "status_ok": model.status_ok,
        "needed": model.needed,
        "screen": _screen(model.screen),
    }
    return asked | {"model": answer}


def models() -> list[dict[str, object]]:
    """Random repaints with every verdict."""
    rng = random.Random(20261226)
    _viewmodel_lines.WARNED.clear()
    with mock.patch.object(_viewmodel_lines, "_logger"):
        answers = [_model_case(rng) for _ in range(150)]
    _viewmodel_lines.WARNED.clear()
    return answers


def types() -> list[dict[str, object]]:
    """What a new list and unwired hooks hold."""
    listing = _view_types.ProblemList()
    hooks = _view_types.ViewHooks()
    return [
        {
            "list": {
                "lines": list(listing.lines),
                "rework_live": listing.rework_live,
                "shown": listing.shown,
                "fitted": list(listing.fitted),
            },
            "hooks": asdict(hooks),
        }
    ]


def units() -> list[dict[str, object]]:
    """The unit as the snapshot, the terminal and the MCP word it."""
    rng = random.Random(20261227)
    answers: list[dict[str, object]] = []
    for _ in range(60):
        view = _view(rng)
        source = rng.choice(["live", "live", "held", "unknown"])
        view |= {"source": source, "minutes": rng.choice([None, 0, 25])}
        pairs = {
            name: None if view[name] is None else tuple(view[name])
            for name in ("learn_target", "rework_target")
        }
        status = _status_unit.UnitStatus(
            view=SimpleNamespace(**(view | pairs), minutes_per_credit=12),
            source=source,
            minutes=view["minutes"],
            credits_today=rng.randrange(3),
            credits_total=9,
        )
        answers.append(
            {
                "view": view,
                "today": status.credits_today,
                "map": _status_unit.unit_dict(status),
                "lines": _status_unit.unit_lines(status),
                "reason": _status_unit.lead_reason(status),
            }
        )
    return answers


def main() -> int:
    """Write the golden files of the view rules."""
    write_golden("view_rows", rows())
    write_golden("view_marks", marks())
    write_golden("view_fallback", fallback())
    write_golden("view_phase", phases())
    write_golden("view_model", models())
    write_golden("view_types", types())
    write_golden("view_status_unit", units())
    return 0


if __name__ == "__main__":
    sys.exit(main())
