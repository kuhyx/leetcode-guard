"""Drive the real Python locks without Tk, one step at a time.

``dart_session_lock.py`` runs this in its empty HOME.
"""

from __future__ import annotations

from datetime import datetime, timedelta
from pathlib import Path
import tempfile
import time
from types import SimpleNamespace
from typing import Any

from leetcode_guard import _lock_poll, _lock_reveal
from leetcode_guard._auth import AuthState
from leetcode_guard._escape_flow import build_tracker
from leetcode_guard._ledger_io import load_ledger, share
from leetcode_guard._lock import LeetcodeGuard
from leetcode_guard._lock_evening import EveningGuard
from leetcode_guard._lock_state import EscapeKit, OutageState
from leetcode_guard._lock_tomorrow import TomorrowGuard
from leetcode_guard._netcheck import NetworkDiagnosis, NetworkVerdict
from leetcode_guard._network_incident import build_tracker as build_incidents
from leetcode_guard._poll_worker import prepare
from leetcode_guard._poller import PollState
from leetcode_guard._pool_resolve import PoolResolution
from leetcode_guard._problem import Problem


class Clock:
    """``root.after`` and ``time.monotonic`` that move when told."""

    def __init__(self) -> None:
        """Start at nothing."""
        self.now = 0.0
        self.jobs: list[tuple[float, Any]] = []

    def after(self, ms: int, body: Any) -> None:
        """Keep ``body`` for later."""
        self.jobs.append((self.now + ms / 1000, body))

    def monotonic(self) -> float:
        """The seconds that have passed."""
        return self.now

    def advance(self, seconds: float) -> None:
        """Run what falls due, in the order of its time."""
        end = self.now + seconds
        while True:
            due = [job for job in self.jobs if job[0] <= end]
            if not due:
                break
            job = min(due, key=lambda one: one[0])
            self.jobs.remove(job)
            self.now = job[0]
            job[1]()
        self.now = end


class Hatch:
    """A form that only says whether it is open."""

    def __init__(self, kind: str, shown: list[str]) -> None:
        """Remember where to note the showing."""
        self.kind, self.shown, self.open = kind, shown, False

    def show(self, _parent: object) -> None:
        """Open it."""
        self.open = True
        self.shown.append(self.kind)


class Frames:
    """One output."""

    views: dict[str, Any] = {}

    def __iter__(self) -> Any:
        """That output."""
        return iter([object()])


def _pool() -> PoolResolution:
    problems = tuple(
        Problem(str(n), f"T {name}", f"slug-{name}", "Easy", 50.0, False, None)
        for n, name in enumerate(("one", "two", "three", "x"), 1)
    )
    return PoolResolution(problems, "cache", ())


class Run:
    """One lock and what it did at each step."""

    def __init__(
        self,
        folder: Path,
        clock: Clock,
        *,
        kind: str,
        start: str,
        now: datetime,
        probe_of: Any,
    ) -> None:
        """Build the guard of ``kind`` over ``start`` as the ledger."""
        key, path = folder / "key", folder / "ledger.json"
        key.write_bytes(b"secret")
        path.write_text(start, encoding="utf-8")
        share(path)
        self.clock, self.path, self.kind = clock, path, kind
        self.probe_of, self.shown = probe_of, []
        self.verdict = NetworkVerdict.ONLINE
        tomorrow = kind == "tomorrow"
        classes = {"evening": EveningGuard, "tomorrow": TomorrowGuard}
        cls = classes.get(kind, LeetcodeGuard)
        guard: Any = cls.__new__(cls)
        guard.deps = SimpleNamespace(
            write_ledger=not tomorrow,
            ledger_path=path,
            key_file=key,
            auth=AuthState(None, ""),
            pool=_pool(),
            probe=probe_of(None),
            moment=lambda: now + timedelta(seconds=clock.now),
            seams=SimpleNamespace(preview=tomorrow, diagnose=self._diagnose),
        )
        guard.run_state = SimpleNamespace(
            demo=tomorrow,
            closed=False,
            started=0.0,
            poll_interval=30000,
            phases=SimpleNamespace(
                view=None,
                review=None,
                refresh=lambda: False,
                apply=lambda _read: False,
                read_now=lambda: None,
            ),
        )
        guard.ledger = load_ledger(path, key_file=key)
        guard.escape = EscapeKit(
            tracker=build_tracker(folder / "escape.json", key_file=key),
            incidents=build_incidents(folder / "incidents.json", key_file=key),
            hatch=Hatch("cannot-grind", self.shown),
            incident_hatch=Hatch("network-incident", self.shown),
        )
        guard.outage = OutageState()
        guard.burst_jobs = []
        guard.frames = Frames()
        guard.root = clock
        guard.lock = SimpleNamespace(close=lambda: None)
        guard._last_probe = guard.deps.probe
        guard._decided = None
        guard._end_study = lambda: True
        guard.refresh_strip = lambda: None
        guard.on_reveal = lambda _depth: None
        guard.model = guard.build_model(guard.deps.probe)
        guard.poller = SimpleNamespace(state=PollState(), last_was_poke=False)
        self.guard = guard
        self.steps: list[dict[str, object]] = []
        self.note(["start"])

    def _diagnose(self) -> NetworkDiagnosis:
        return NetworkDiagnosis(self.verdict, "why", 0, ())

    def step(self, op: list[Any]) -> None:
        """Do one thing to the lock and note what followed."""
        guard, name = self.guard, op[0]
        if name == "poll":
            guard.check = lambda: self.probe_of(op[1])
            guard.deliver_poll_result(guard.poll_work())
            self.clock.advance(0)
        elif name == "wait":
            self.clock.advance(op[1])
        elif name == "diagnose":
            self.verdict = NetworkVerdict[op[1]]
        elif name == "escape":
            guard.open_escape()
        elif name == "grant":
            incident = guard.escape.incident_hatch.open
            guard.escape.incident_hatch.open = guard.escape.hatch.open = False
            if incident:
                guard.on_incident_recorded("because")
            else:
                guard.on_escape_granted("because")
        elif name == "credit":
            guard.on_evening_credit()
        elif name == "external":
            # Another process (the harvester) credits the same file.
            other: Any = LeetcodeGuard.__new__(LeetcodeGuard)
            other.deps = SimpleNamespace(
                write_ledger=True,
                ledger_path=self.path,
                key_file=guard.deps.key_file,
                moment=guard.deps.moment,
                seams=SimpleNamespace(preview=False),
            )
            other.run_state = SimpleNamespace(demo=False, phases=guard.run_state.phases)
            other.ledger = load_ledger(self.path, key_file=guard.deps.key_file)
            prepare(other, self.probe_of(op[1]))
        self.note(op)

    def note(self, op: list[Any]) -> None:
        """What can be seen after ``op``."""
        guard = self.guard
        model = guard.model
        self.steps.append(
            {
                "op": op,
                "ledger": self.path.read_text(encoding="utf-8"),
                "unlocked": model.unlocked,
                "escape": model.show_escape,
                "notes": list(model.notes),
                "slugs": [line.slug for line in model.problems],
                "closed": guard.run_state.closed,
                "blind": guard.poller.state.consecutive_unverifiable,
                "forms": list(self.shown),
            }
        )


def runs(start: str, now: datetime, probe_of: Any) -> list[dict[str, object]]:
    """Every way out, as Python walks it."""
    blind = [["poll", None]] * 6
    solves = [
        ["poll", ["old"]],
        ["poll", ["one", "old"]],
        ["poll", ["two", "one", "old"]],
        ["poll", ["three", "two", "one", "old"]],
        ["wait", 3],
    ]
    cases: list[tuple[str, str, list[list[Any]]]] = [
        ("solve", "production", solves),
        ("outage", "production", [["diagnose", "REMOTE_OUTAGE"], *blind, ["wait", 3]]),
        (
            "incident",
            "production",
            [
                ["diagnose", "LOCAL_OFFLINE"],
                *blind,
                ["wait", 300],
                ["poll", None],
                ["escape"],
                ["grant"],
                ["wait", 3],
            ],
        ),
        (
            "escape",
            "production",
            [["poll", ["old"]], ["escape"], ["grant"], ["wait", 3]],
        ),
        (
            "back online",
            "production",
            [["diagnose", "ONLINE"], *blind, ["poll", ["old"]]],
        ),
        ("evening paid", "evening", [*solves[:4], ["credit"], ["wait", 3]]),
        (
            "evening held",
            "evening",
            [
                ["diagnose", "REMOTE_OUTAGE"],
                *blind,
                ["credit"],
                *solves,
            ],
        ),
        (
            "tomorrow",
            "tomorrow",
            [
                ["poll", ["old"]],
                ["external", ["one", "old"]],
                ["poll", ["one", "old"]],
                ["external", ["three", "two", "one", "old"]],
                ["poll", ["three", "two", "one", "old"]],
                ["wait", 3],
            ],
        ),
    ]
    rows: list[dict[str, object]] = []
    real = time.monotonic
    _lock_poll.apply_viewmodel = lambda _views, _model: None
    _lock_reveal.apply_viewmodel = lambda _views, _model: None
    _lock_reveal.return_when_learnt = lambda _host: None
    for name, kind, ops in cases:
        with tempfile.TemporaryDirectory() as folder:
            clock = Clock()
            time.monotonic = clock.monotonic
            try:
                run = Run(
                    Path(folder),
                    clock,
                    kind=kind,
                    start=start,
                    now=now,
                    probe_of=probe_of,
                )
                for op in ops:
                    run.step(op)
            finally:
                time.monotonic = real
        rows.append({"name": name, "kind": kind, "steps": run.steps})
    return rows
