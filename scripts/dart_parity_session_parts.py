#!/usr/bin/env python3
"""Write what the parts of the Python lock that run by a timer answer.

``dart_parity_session.py`` runs this one too.
"""

from __future__ import annotations

from datetime import date, datetime, timedelta
import sys
from types import SimpleNamespace
from typing import Any
from unittest import mock

from dart_parity_study import write_golden

from leetcode_guard import _lock_carrot, _lock_nudge, _lock_reveal
from leetcode_guard._gate_state import GateState
from leetcode_guard._leetcode import GraphQLResult
from leetcode_guard._lock_tomorrow import tomorrow_note
from leetcode_guard._pool_resolve import PoolResolution
from leetcode_guard._problem import Problem
from leetcode_guard._tomorrow import summary


class Clock:
    """Tk's ``after``: jobs run in the order of their time when told."""

    def __init__(self) -> None:
        """Start at zero with nothing planned."""
        self.now = 0
        self.jobs: list[tuple[int, int, Any]] = []
        self.count = 0

    def after(self, delay: int, body: Any) -> int:
        """Plan ``body`` for ``delay`` ms from now."""
        self.count += 1
        self.jobs.append((self.now + delay, self.count, body))
        return self.count

    def after_cancel(self, number: int) -> None:
        """Drop one planned job."""
        self.jobs = [job for job in self.jobs if job[1] != number]

    def advance(self, by: int) -> None:
        """Let ``by`` ms pass."""
        end = self.now + by
        while due := sorted(job for job in self.jobs if job[0] <= end):
            self.jobs.remove(due[0])
            self.now = due[0][0]
            due[0][2]()
        self.now = end


class Inline:
    """An executor that is done at once."""

    def submit(self, work: Any) -> Any:
        """Run ``work`` and keep what it answers or raises."""
        answer = _lock_reveal.Future()
        try:
            answer.set_result(work())
        except RuntimeError as error:
            _lock_reveal._logger.warning("the scripted check raised: %s", error)
            answer.set_exception(error)
        return answer


def _pool(count: int, delayed: list[int]) -> PoolResolution:
    return PoolResolution(
        problems=tuple(
            Problem(
                frontend_id=str(i),
                title=f"P{i}",
                title_slug=f"p{i}",
                difficulty="Easy",
                ac_rate=50.0,
                paid_only=False,
                status=None,
            )
            for i in range(count)
        ),
        source="cache",
        notes=(),
        delayed=tuple((f"p{i}", 1.0) for i in delayed),
    )


def _reveal_row(case: dict[str, Any]) -> dict[str, object]:
    """Scroll one list through the real mixin and note what it asked."""
    asked: list[str] = []

    def post(_query: str, variables: dict[str, Any]) -> GraphQLResult:
        slug = variables["titleSlug"]
        asked.append(slug)
        if slug == case["raises"]:
            message = "scripted"
            raise RuntimeError(message)
        if case["down"]:
            return GraphQLResult(transport_error="down")
        status = "ac" if slug in case["solved"] else None
        return GraphQLResult(data={"question": {"status": status}})

    clock = Clock()
    guard: Any = _lock_reveal.RevealMixin()
    guard.root = clock
    guard.run_state = SimpleNamespace(closed=False)
    guard.deps = SimpleNamespace(
        pool=_pool(case["count"], case["delayed"]),
        probe=None,
        post=post,
        seams=SimpleNamespace(executor=Inline()),
    )
    paints: list[int] = []

    def build(_probe: object) -> Any:
        slugs = [p.title_slug for p in guard.deps.pool.problems]
        paints.append(len(slugs))
        # A row without a slug is not a problem of the pool.
        lines = [SimpleNamespace(slug=slug) for slug in ("", *slugs)]
        return SimpleNamespace(problems=lines)

    guard.build_model = build
    guard.frames = SimpleNamespace(views={})
    guard.start_reveal()
    guard.model = build(None)
    paints.clear()
    batches: list[list[str]] = []
    for depth in case["depths"]:
        guard.on_reveal(depth)
        clock.advance(10_000)
        batches.append(asked.copy())
        asked.clear()
    return {
        **case,
        "asked": batches,
        "paints": paints,
        "blind": guard.reveal_blind,
        "left": [p.title_slug for p in guard.deps.pool.problems],
    }


def reveals() -> list[dict[str, object]]:
    """Lists scrolled to several depths."""
    base: dict[str, Any] = {
        "count": 40,
        "delayed": [],
        "solved": [],
        "raises": None,
        "down": False,
        "depths": [8, 16, 24, 20, 60],
    }
    changes: list[dict[str, Any]] = [
        {},
        {"count": 5},
        {"count": 0},
        {"solved": ["p15", "p17", "p30"]},
        {"solved": ["p20", "p21"], "delayed": [20], "depths": [30]},
        {"solved": [f"p{i}" for i in range(14, 40)]},
        {"raises": "p16"},
        {"down": True},
    ]
    return [_reveal_row({**base, **change}) for change in changes]


def _nudge_row(rings: list[int], credit: int | None) -> dict[str, object]:
    """Ring the real mixin at some times (ms) and note what follows."""
    clock = Clock()
    seen: list[list[object]] = []
    guard: Any = _lock_nudge.NudgeMixin()

    def after(delay: int, body: Any) -> int:
        # The bell is looked at by hand, so that times are exact.
        return -1 if body == guard.watch_bell else clock.after(delay, body)

    def poke() -> None:
        seen.append([clock.now, "check"])

    guard.root = SimpleNamespace(after=after, after_cancel=clock.after_cancel)
    guard.run_state = SimpleNamespace(closed=False)
    guard.poller = SimpleNamespace(check_now=poke, poke=poke)
    guard.refresh_strip = lambda: seen.append([clock.now, guard.nudge_verifying])
    guard.start_nudges(None)
    ends = [] if credit is None else [credit]
    monotonic = SimpleNamespace(monotonic=lambda: clock.now / 1000)
    with mock.patch.object(_lock_nudge, "time", monotonic):
        for at in sorted([*rings, *ends]):
            clock.advance(at - clock.now)
            if at in ends:
                guard._end_burst()
            else:
                guard.bell.set()
                guard.watch_bell()
        clock.advance(20_000)
    return {"rings": rings, "credit": credit, "seen": seen}


def nudges() -> list[dict[str, object]]:
    """Bursts, dropped rings and a credit in the middle."""
    return [
        _nudge_row([0], None),
        _nudge_row([1000, 1001, 5999, 6000, 6100], None),
        _nudge_row([0, 3000, 5200], 700),
        _nudge_row([0], 4500),
    ]


def carrot_hours() -> list[dict[str, object]]:
    """In which hours the morning session is looked for."""
    first = datetime(2026, 12, 24, 0, 59, 59).astimezone()
    return [
        {
            "hour": hour,
            "look": _lock_carrot.in_carrot_window(first + timedelta(hours=hour)),
        }
        for hour in range(24)
    ]


def tomorrows() -> list[dict[str, object]]:
    """The line on tomorrow for every state, and the note for some days."""
    rows: list[dict[str, object]] = []
    for number, state in enumerate(GateState):
        day = date(2026, 12, 28) + timedelta(days=number)
        decision: Any = SimpleNamespace(
            day=day,
            state=state,
            locked=state
            in {GateState.LOCKED_INSUFFICIENT, GateState.LOCKED_CLOCK_UNTRUSTED},
            reason="because",
            needed=3,
        )
        noon = datetime(day.year, day.month, day.day, 12).astimezone()
        rows.append(
            {
                "state": state.value,
                "day": day.isoformat(),
                "summary": summary(decision),
                "note": tomorrow_note(noon),
            }
        )
    return rows


def main() -> int:
    """Write every golden file of these parts."""
    write_golden("session_nudge", nudges())
    write_golden("session_carrot", carrot_hours())
    write_golden("session_tomorrow", tomorrows())
    write_golden("session_reveal", reveals())
    return 0


if __name__ == "__main__":
    sys.exit(main())
