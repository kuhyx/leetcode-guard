"""Whole presses through the Python study mode, as a list of what it did.

Used by ``dart_parity_studymode.py``; the Dart test replays the same actions.
"""

from __future__ import annotations

from contextlib import contextmanager
from datetime import datetime
from types import SimpleNamespace
from typing import TYPE_CHECKING
from unittest import mock

from leetcode_guard import _lock_learn, _lock_open, _lock_study, _study_restart
from leetcode_guard._review_due import DueRead, DueStatus
from leetcode_guard._tutor_task import return_when_learnt
from leetcode_guard._viewmodel_phase import PhaseScreen, ReviewRow

if TYPE_CHECKING:
    from collections.abc import Iterator

DEFAULTS: dict[str, object] = {
    "demo": False,
    "remembers": True,
    "hold": False,
    "ready": True,
    "holdStarts": True,
    "opener": True,
    "tutor": "here",
    "openOk": True,
    "tutorOk": True,
    "suspendOk": True,
    "resumeOk": True,
    "screen": ["solve", "u", False, ["alg", "m1"]],
    "due": None,
}
URL = "https://leetcode.com/problems/two-sum/"
ROUTE = "/learn/alg/m1"
REVIEW = "/review/alg/m1"


def _child() -> SimpleNamespace:
    child = SimpleNamespace(status=None)
    child.poll = lambda: child.status
    return child


class _Hold:
    """The hold, saying what it is asked."""

    def __init__(self, cfg: dict[str, object], events: list[str]) -> None:
        self.cfg, self.events = cfg, events
        self.process: SimpleNamespace | None = None
        self.last: SimpleNamespace | None = None
        """The child of the latest start: its watch outlives :meth:`stop`."""
        self.task: object = None

    @property
    def active(self) -> bool:
        """Running and not ended."""
        return self.process is not None and self.process.poll() is None

    def ready(self) -> bool:
        """As configured."""
        self.events.append("ready")
        return bool(self.cfg["ready"])

    def start(self, url: str) -> SimpleNamespace | None:
        """Hold a page."""
        self.events.append(f"hold url {url}")
        self.process = _child() if self.cfg["holdStarts"] else None
        self.task = None
        self.last = self.process or self.last
        return self.process

    def start_tutor(self, route: str, task: object) -> SimpleNamespace | None:
        """Hold the tutor."""
        self.events.append(f"hold tutor {route}")
        self.process = _child() if self.cfg["holdStarts"] else None
        self.task = task if self.process else None
        self.last = self.process or self.last
        return self.process

    def stop(self) -> None:
        """Let go."""
        self.events.append("hold stop")
        self.process, self.task = None, None

    def give_up(self) -> None:
        """Let go for good."""
        self.events.append("hold giveUp")
        self.process, self.task = None, None


class _Session:
    """The screen being down or not."""

    def __init__(self, cfg: dict[str, object], events: list[str]) -> None:
        self.cfg, self.events = cfg, events
        self.active, self.generation = False, 0

    def suspend(self, *, held: bool = False) -> SimpleNamespace:
        """Take the lock down."""
        self.events.append("suspend held" if held else "suspend")
        if self.cfg["suspendOk"]:
            self.active, self.generation = True, self.generation + 1
        return SimpleNamespace(ok=self.cfg["suspendOk"], reason="r")

    def free_vt(self) -> None:
        """The second suspend, without the hold."""
        self.events.append("suspend")

    def resume(self) -> SimpleNamespace:
        """Put the lock back."""
        self.events.append("resume")
        self.active = False
        return SimpleNamespace(ok=self.cfg["resumeOk"])


class _Host(_lock_study.StudyMixin):
    """The lock around the mixin."""

    def __init__(self, cfg: dict[str, object]) -> None:
        self.cfg = cfg
        self.events: list[str] = []
        self.pending: list[object] = []
        self.launched: SimpleNamespace | None = None
        self.hold = _Hold(cfg, self.events) if cfg["hold"] else None
        self._study = _Session(cfg, self.events)
        self.remembers_study = bool(cfg["remembers"])
        self.deps = SimpleNamespace(
            seams=SimpleNamespace(hold=self.hold),
            key_file=None,
            moment=lambda: datetime(2026, 12, 25, 12).astimezone(),
        )
        self.run_state = SimpleNamespace(
            demo=cfg["demo"], config=None, phases=SimpleNamespace(review=None)
        )
        self.frames = SimpleNamespace(views={})
        self.leash = SimpleNamespace(start=lambda: None, stop=lambda: None)
        root = SimpleNamespace(after=lambda _ms, run: self.pending.append(run))
        self.lock = SimpleNamespace(root=root, grab_input=self._grab)
        self.fall_open_review = lambda: self.events.append("fallOpen")
        self.show(cfg["screen"], cfg["due"])

    def show(self, screen: list[object], due: str | None) -> None:
        """Change what the lock shows."""
        phase, unit, review, rework = screen
        self.model = SimpleNamespace(
            screen=PhaseScreen(
                phase=phase,
                unit=unit,
                review=ReviewRow(REVIEW, 2) if review else None,
                rework=None if rework is None else tuple(rework),
            )
        )
        self.run_state.phases.review = None if due is None else DueRead(DueStatus[due])

    def _grab(self) -> None:
        self.events.append("resume")

    def _say(self, message: str, *, url: str = "") -> None:
        self.events.append(f"say {message.split(' (')[0]} {url}".rstrip())

    def primary_rect(self) -> object:
        """There is a screen."""
        return object()

    def strip_text(self) -> None:
        """Not compared here."""

    def run_pending(self) -> None:
        """One round of the watches."""
        batch, self.pending[:] = self.pending[:], []
        for run in batch:
            run()

    def act(self, action: list[object]) -> object:
        """Do one thing a user, a program or the lock does."""
        name, *args = action
        if name == "open":
            self.open_problem(args[0])
        elif name == "learn":
            return self.open_learn(args[0])
        elif name == "rework":
            self.open_rework(args[0])
        elif name == "back":
            return self._end_study()
        elif name == "holdEnds":
            self.hold.last.status = args[0]
            self.run_pending()
        elif name == "exits":
            self.launched.status = args[0]
            self.run_pending()
        elif name == "restart":
            return _study_restart.resume_study(self)
        elif name == "wind":
            _study_restart.wind_down_study(self)
        elif name == "screen":
            self.show(args[0], args[1])
        elif name == "learnt":
            return_when_learnt(self)
        return None


@contextmanager
def _world(host: _Host) -> Iterator[None]:
    """The programs, the strip and the marker, recorded in place of done."""
    cfg, events = host.cfg, host.events

    def launch(url: str) -> SimpleNamespace:
        events.append(f"open {url}")
        return SimpleNamespace(ok=cfg["openOk"], reason="nope")

    def launch_tutor(route: str) -> SimpleNamespace:
        events.append(f"tutor {route}")
        host.launched = _child()
        return SimpleNamespace(ok=cfg["tutorOk"], reason="nope", process=host.launched)

    def build_strip(*_args: object, **_kwargs: object) -> SimpleNamespace:
        events.append("strip up")
        return SimpleNamespace(
            schedule=lambda _supply: None,
            tick=lambda _text: None,
            destroy=lambda: events.append("strip down"),
        )

    with (
        mock.patch.object(_lock_open, "find_opener", lambda: cfg["opener"] or None),
        mock.patch.object(_lock_open, "launch", launch),
        mock.patch.object(_lock_learn, "launch_tutor", launch_tutor),
        mock.patch.object(
            _lock_learn, "find_tutor", lambda: "t" if cfg["tutor"] == "here" else None
        ),
        mock.patch.object(
            _lock_learn, "tutor_elsewhere", lambda: cfg["tutor"] == "elsewhere"
        ),
        mock.patch.object(
            _lock_learn,
            "mark_learn_unavailable",
            lambda _views, _config: events.append("learnUnavailable"),
        ),
        mock.patch.object(_lock_study, "build_strip", build_strip),
        mock.patch.object(
            _study_restart,
            "write_marker",
            lambda day: events.append(f"marker {day.isoformat()}"),
        ),
        mock.patch.object(
            _study_restart, "clear_marker", lambda: events.append("marker clear")
        ),
    ):
        yield


def _scenarios() -> list[tuple[dict[str, object], list[list[object]]]]:
    opened, back = ["open", URL], ["back"]
    theory = ["theory", "u", False, None]
    plain: list[tuple[dict[str, object], list[list[object]]]] = []
    for change in (
        {},
        {"demo": True},
        {"remembers": False},
        {"opener": False},
        {"suspendOk": False},
        {"openOk": False},
        {"resumeOk": False},
        {"hold": True},
        {"hold": True, "demo": True},
        {"hold": True, "ready": False},
        {"hold": True, "holdStarts": False},
        {"hold": True, "holdStarts": False, "openOk": False, "tutorOk": False},
        {"hold": True, "suspendOk": False},
    ):
        plain.append((change, [opened, opened, back, back, opened, ["wind"]]))
        plain.append((change, [["learn", ROUTE], back]))
        plain.append((change, [["open", REVIEW], back]))
        plain.append((change, [["restart"], ["wind"]]))
    for tutor in ("elsewhere", "none"):
        plain.append(({"tutor": tutor}, [["learn", ROUTE], ["open", REVIEW]]))
    for change in ({}, {"tutorOk": False}):
        for route in (ROUTE, REVIEW):
            plain.append((change, [["learn", route], ["exits", 3]]))
            plain.append((change, [["learn", route], back, ["exits", 3]]))
            plain.append(
                (change, [["learn", route], back, ["learn", ROUTE], ["exits", 3]])
            )
    plain.append(({}, [["learn", ROUTE], ["exits", 0]]))
    plain.append(({}, [["rework", "two-sum"], back, ["rework", ""]]))
    plain.append(({"screen": theory}, [["rework", "two-sum"]]))
    held = {"hold": True}
    for change in (held, {**held, "openOk": False}):
        plain.append((change, [opened, ["holdEnds", 1], back]))
        plain.append((change, [opened, back, ["holdEnds", 1]]))
    plain.append((held, [opened, ["holdEnds", 0]]))
    plain.append(({**held, "tutorOk": False}, [["learn", ROUTE], ["holdEnds", 1]]))
    plain.append((held, [["learn", ROUTE], ["holdEnds", 1], ["exits", 2]]))
    for screen, due in (
        (theory, None),
        (["theory", "v", False, None], None),
        (["solve", "u", False, None], None),
        (["none", "", False, None], None),
    ):
        change = {**held, "screen": theory}
        plain.append((change, [["learn", ROUTE], ["screen", screen, due], ["learnt"]]))
    for due in ("CLEAR", "DUE", "UNKNOWN", None):
        change = {**held, "screen": ["solve", "u", True, None]}
        plain.append(
            (
                change,
                [["learn", REVIEW], ["screen", change["screen"], due], ["learnt"]],
            )
        )
    plain.append((held, [["learnt"], opened, ["learnt"]]))
    plain.append(({}, [["learnt"]]))
    return plain


def flows() -> list[dict[str, object]]:
    """Each scenario with what every action did."""
    rows: list[dict[str, object]] = []
    for change, actions in _scenarios():
        host = _Host({**DEFAULTS, **change})
        steps: list[dict[str, object]] = []
        with _world(host):
            for action in actions:
                answer = host.act(action)
                steps.append(
                    {
                        "action": action,
                        "answer": answer,
                        "events": host.events[:],
                        "active": host.session().active,
                    }
                )
                host.events.clear()
        rows.append({"cfg": change, "steps": steps})
    return [{"defaults": DEFAULTS}, *rows]
