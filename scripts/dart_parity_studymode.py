#!/usr/bin/env python3
"""Write what the Python study mode does, for the Dart port's tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from datetime import date
import os
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
from unittest import mock

from dart_parity_study import write_golden
from dart_parity_studymode_flows import flows

from leetcode_guard import _focus_sight, _hold, _study_leash, _study_restart
from leetcode_guard._focus_sight import Sight
from leetcode_guard._review_due import DueRead, DueStatus
from leetcode_guard._tutor_task import TutorTask, task_done, tutor_task
from leetcode_guard._viewmodel_phase import PhaseScreen, ReviewRow

TITLES = [
    "Print in Order - LeetCode",
    "Two Sum - LeetCode - Google Chrome",
    "Two Sum - LeetCode \u2014 Mozilla Firefox",
    "leetcode.com/problems/two-sum",
    "video - LeetCode - YouTube - Firefox",
    "how to leetcode.com/",
    "- LeetCode",
    " - LeetCode",
    "LeetCode",
    "",
]
CLASSES = ["tutor", "Tutor", "leetcode-coach", "leetcode-search", "firefox", ""]


class _Window:
    """A focused X window."""

    def __init__(self, wm_class: str, title: str) -> None:
        self.wm_class, self.title = wm_class, title

    def get_full_property(self, atom: int, _kind: int) -> object:
        """The title, or the list of window ids on the root."""
        return SimpleNamespace(value=self.title.encode() if atom == 3 else [1])

    def get_wm_class(self) -> tuple[str, str]:
        """Both halves alike."""
        return (self.wm_class, self.wm_class)


def _look(wm_class: str, title: str, *, held: bool) -> str:
    atoms = {"_NET_SUPPORTING_WM_CHECK": 1, "_NET_ACTIVE_WINDOW": 2}
    window = _Window(wm_class, title)
    display = SimpleNamespace(
        screen=lambda: SimpleNamespace(root=window),
        intern_atom=lambda name: atoms.get(name, 3),
        create_resource_object=lambda _kind, _rid: window,
    )
    return _focus_sight.look(display, OSError, held=held).name


def sights() -> list[dict[str, object]]:
    """Every class with every title, held and not."""
    return [
        {
            "class": wm_class,
            "title": title,
            "held": held,
            "sight": _look(wm_class, title, held=held),
        }
        for wm_class in CLASSES
        for title in TITLES
        for held in (False, True)
    ]


def _budget_run(steps: list[tuple[str, float]]) -> list[list[object]]:
    budget = _study_leash.AwayBudget()
    rows: list[list[object]] = []
    for name, seconds in steps:
        out = False
        if name == "opened":
            budget.opened()
        else:
            out = budget.spend(Sight[name], seconds)
        rows.append([name, seconds, budget.away, out])
    return rows


def budgets() -> list[dict[str, object]]:
    """Runs of looks through the away budget."""
    away, task = ("AWAY", 1.0), ("ON_TASK", 1.0)
    opened = ("opened", 0.0)
    others = [("BESIDE", 1.0), ("UNKNOWN", 1.0), ("OTHER_LOCK", 1.0)]
    runs = [
        [away] * 22,
        [opened, *[away] * 42],
        [opened, task, *[away] * 21],
        [*[away] * 10, *[task] * 8, *[away] * 13],
        [*[away] * 5, *others, ("AWAY", 30.0), ("ON_TASK", 30.0), away],
        [*[away] * 15, opened, *[away] * 26],
        [opened, ("AWAY", 1.5), ("AWAY", 9.0), *[away] * 40],
    ]
    return [{"steps": _budget_run(run)} for run in runs]


def _marker_case(content: str | None, base: str | None) -> dict[str, object]:
    with tempfile.TemporaryDirectory() as folder:
        root = folder if base == "set" else base
        env = {} if root is None else {"XDG_RUNTIME_DIR": root}
        with mock.patch.dict(os.environ, env, clear=True):
            marker = _study_restart.marker_path()
            if content is not None and marker is not None:
                marker.parent.mkdir(parents=True)
                marker.write_bytes(content.encode("latin-1"))
            read = _study_restart.read_marker(date(2026, 12, 25))
            _study_restart.clear_marker()
            gone = marker is None or not marker.exists()
            written = _study_restart.write_marker(date(2026, 12, 25))
            text = marker.read_text(encoding="utf-8") if marker and written else None
    return {
        "base": base,
        "content": content,
        "read": read,
        "gone": gone,
        "written": written,
        "text": text,
    }


def markers() -> list[dict[str, object]]:
    """The marker under every kind of damage."""
    contents = [
        None,
        '{"day": "2026-12-25"}',
        '{"day":"2026-12-25","more":1}',
        '{"day": "2026-12-24"}',
        '{"day": 20261225}',
        '["2026-12-25"]',
        "{",
        "",
        "\xff",
    ]
    rows = [_marker_case(content, "set") for content in contents]
    return rows + [_marker_case(None, base) for base in (None, "", "relative")]


def _screen(phase: str, unit: str, *, review: bool) -> PhaseScreen:
    row = ReviewRow("/review/a/b", 2) if review else None
    return PhaseScreen(phase=phase, unit=unit, review=row)


def tasks() -> list[dict[str, object]]:
    """Every screen against every task and answer about the due cards."""
    rows: list[dict[str, object]] = []
    for phase in ("theory", "solve", "none"):
        for unit in ("u", "v"):
            for review in (False, True):
                screen = _screen(phase, unit, review=review)
                task = tutor_task(screen)
                done = [
                    task_done(
                        TutorTask("u", review=of_cards),
                        screen,
                        None if status is None else DueRead(DueStatus[status]),
                    )
                    for of_cards in (False, True)
                    for status in (None, "DUE", "CLEAR", "UNKNOWN")
                ]
                rows.append(
                    {
                        "phase": phase,
                        "unit": unit,
                        "review": review,
                        "task": None if task is None else list(task),
                        "done": done,
                    }
                )
    return rows


def holds() -> list[dict[str, object]]:
    """What the hold starts, writes and asks."""
    calls: list[object] = []

    def popen(args: list[str], **kwargs: object) -> object:
        env = kwargs["env"]
        calls.append([args[1:], "I3SOCK" in env, env.get("DISPLAY")])
        return SimpleNamespace(
            stdin=SimpleNamespace(
                write=lambda data: calls.append(data.decode()),
                close=lambda: calls.append("close"),
            ),
            terminate=lambda: calls.append("terminate"),
            poll=lambda: None,
        )

    def run(command: tuple[str, ...], **kwargs: object) -> object:
        env = kwargs["env"]
        program = Path(command[0]).name
        calls.append([[program, *command[1:]], "I3SOCK" in env, env.get("DISPLAY")])
        return SimpleNamespace(returncode=0)

    env = {"I3SOCK": "/real", "DISPLAY": ":9"}
    with (
        mock.patch.dict(os.environ, env, clear=True),
        mock.patch.object(_hold.subprocess, "Popen", popen),
        mock.patch.object(_hold.subprocess, "run", run),
    ):
        hold = _hold.ScreenHold(Path(__file__))
        tabs = []
        hold.ready()
        hold.start("https://leetcode.com/problems/two-sum/")
        tabs.append(hold.has_tab)
        hold.turn_tab()
        hold.start_tutor("/learn/a", TutorTask("u", review=False))
        tabs.append(hold.has_tab)
        hold.give_up()
        hold.stop()
        tabs.append(hold.ready())
    calls[0][0][0] = "exercise_hold"
    return [{"calls": calls, "tabs": tabs, "answer_s": _hold.ANSWER_S}]


def main() -> int:
    """Write every golden file of study mode."""
    for name, rows in (
        ("study_sights", sights()),
        ("study_budgets", budgets()),
        ("study_markers", markers()),
        ("study_tasks", tasks()),
        ("study_holds", holds()),
        ("study_flows", flows()),
    ):
        write_golden(name, rows)
    return 0


if __name__ == "__main__":
    sys.exit(main())
