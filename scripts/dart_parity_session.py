#!/usr/bin/env python3
"""Write what the Python lock's leaf parts answer, for the Dart port's tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

import os
from pathlib import Path
import site
import subprocess
import sys
import tempfile
from types import SimpleNamespace

import dart_parity_session_parts
from dart_parity_study import write_golden

from leetcode_guard import _lock_phase
from leetcode_guard._poller import PollState
from leetcode_guard._review_due import DueRead, DueStatus


def polls() -> list[dict[str, object]]:
    """The counts after each of a run of outcomes."""
    state = PollState()
    rows: list[dict[str, object]] = []
    for usable in (True, False, False, True, False, False, False, True, True):
        state.record(usable=usable)
        rows.append(
            {
                "usable": usable,
                "ticks": state.ticks,
                "unverifiable": state.consecutive_unverifiable,
            }
        )
    return rows


def demo_phases() -> list[dict[str, object]]:
    """The fixture screens of the demo, on pools with and without units."""
    rows: list[dict[str, object]] = []
    for units in (None, [], ["", "stacks", "arrays", "stacks"], [""]):
        blocks = None if units is None else SimpleNamespace(unit_id=str)
        pool = SimpleNamespace(blocks=blocks, problems=units or [])
        for name in ("theory", "plan", "solve", "none", "other"):
            view = _lock_phase.demo_phase(name, pool)
            answer = None
            if view is not None:
                answer = {
                    "unit": view.unit,
                    "phase": view.phase,
                    "taught": view.cards_taught,
                    "cards": view.cards_total,
                    "ready": view.lessons_ready,
                    "minutes": view.theory_minutes_today,
                    "solved": view.solved,
                    "total": view.total,
                    "learn": view.learn_target,
                    "rework": view.rework_target,
                    "review": view.review_targets,
                }
            rows.append({"units": units, "name": name, "view": answer})
    return rows


def _raising() -> None:
    message = "unreadable"
    raise OSError(message)


def _reader(step: dict[str, object]) -> _lock_phase.PhaseReader:
    """A reader whose files say what ``step`` holds when it is read."""
    deps = SimpleNamespace(
        key_file=None,
        seams=SimpleNamespace(preview=False, phase=None),
        moment=lambda: _lock_phase.datetime.fromtimestamp(0).astimezone(),
    )

    def phase() -> object:
        unit = step["unit"]
        if unit == "raise":
            _raising()
        if unit is None:
            return None
        targets = (("s", unit),) if step["targets"] else ()
        return SimpleNamespace(unit=unit, phase=step["phase"], review_targets=targets)

    def read(_targets: object, _now: int) -> DueRead:
        if step["due"] == "raise":
            _raising()
        return DueRead(DueStatus(step["due"]))

    deps.seams.phase = phase
    reader = _lock_phase.PhaseReader(deps, demo=False)
    reader._watch = SimpleNamespace(read=read, first_warning=lambda: False)
    return reader


def phase_reads() -> list[dict[str, object]]:
    """One run of reads: what each stores and whether the rows changed."""
    script = [
        (None, "solve", True, "due", True, False),
        ("a", "theory", False, "due", True, False),
        ("a", "solve", True, "due", True, False),
        ("a", "solve", True, "clear", True, False),
        ("a", "solve", True, "due", True, False),
        ("raise", "solve", True, "due", True, False),
        (None, "solve", True, "unknown", True, False),
        ("b", "solve", True, "raise", True, False),
        ("b", "solve", True, "due", False, False),
        ("b", "solve", False, "due", True, False),
        ("b", "solve", True, "due", True, False),
        ("b", "solve", True, "due", True, True),
        ("c", "solve", True, "due", True, False),
    ]
    step: dict[str, object] = {}
    reader = _reader(step)
    rows: list[dict[str, object]] = []
    for unit, phase, targets, due, tutor, fall in script:
        step.update(unit=unit, phase=phase, targets=targets, due=due)
        _lock_phase.find_tutor = lambda tutor=tutor: "/tutor" if tutor else None
        if fall:
            reader.fall_open()
            reader.fall_open()
        changed = reader.refresh()
        rows.append(
            {
                **step,
                "tutor": tutor,
                "fall": fall,
                "changed": changed,
                "view": None if reader.view is None else reader.view.unit,
                "review": None if reader.review is None else reader.review.status.value,
                "matters": reader._file_matters(),
            }
        )
    return rows


def _lock() -> None:
    """Run the script about the lock itself in an empty home."""
    script = Path(__file__).with_name("dart_session_lock.py")
    with tempfile.TemporaryDirectory() as home:
        base = site.getuserbase()
        env = os.environ | {"HOME": home, "PYTHONUSERBASE": base}
        subprocess.run([sys.executable, str(script)], env=env, check=True)


def main() -> int:
    """Write every golden file of this group."""
    write_golden("session_poll", polls())
    write_golden("session_demo_phase", demo_phases())
    write_golden("session_phase", phase_reads())
    _lock()
    return dart_parity_session_parts.main()


if __name__ == "__main__":
    sys.exit(main())
