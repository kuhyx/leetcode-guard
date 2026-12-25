#!/usr/bin/env python3
"""Write what the projection report and the snapshot modules answer.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from datetime import date
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace
from unittest import mock

from dart_parity_status2_args import args_rows
from dart_parity_study import write_golden

from leetcode_guard import _status_projection as projection
from leetcode_guard._progress import Progress

_MODULE = "leetcode_guard._status_projection"
_FREE = ["2026-12-28", "2027-01-01"]
_SICK = ["2026-12-30"]


def _projection_rows() -> list[dict[str, object]]:
    """Typed inputs against a few positions."""
    progress = Progress(
        solved={"Easy": 100, "Medium": 40, "Hard": 3},
        total={"Easy": 900, "Medium": 1900, "Hard": 850},
        fetched_at=1_798_000_000.0,
    )
    goals: list[dict[str, str]] = [
        {},
        {"Easy": " ", "Hard": ""},
        {"Easy": "150", "Medium": " 60 "},
        {"Hard": "9000"},
        {"Extreme": "1"},
        {"Easy": "-1"},
    ]
    typed = [
        (target, price, goal)
        for target in ["31.12.2026", "31.01.2027", "24.12.2026", "1.1", ""]
        for price in ["2", " 5 ", "0", "two"]
        for goal in goals
    ]
    rows = []
    for index, (target, price, goal) in enumerate(typed):
        day = ["2026-12-25", "2026-12-29"][index % 2]
        facts = (day, index % 3 == 0, index % 5, index % 7)
        snapshot = SimpleNamespace(
            day=day,
            verdict=SimpleNamespace(charged_today=facts[1]),
            balance=SimpleNamespace(available=facts[2]),
            debt=SimpleNamespace(outstanding=facts[3]),
        )
        known = progress if index % 4 else None
        with (
            mock.patch(f"{_MODULE}._is_free_day", lambda d: d.isoformat() in _FREE),
            mock.patch("freedays.is_free_day", lambda d: d.isoformat() in _FREE),
            mock.patch(
                f"{_MODULE}.leetcode_stands_down",
                lambda d: d.isoformat() in _SICK,
            ),
        ):
            report = projection.build_report(
                snapshot,  # pyright: ignore[reportArgumentType]
                known,
                projection.ProjectionInputs(target, price, goal),
            )
            lines = [report.now_lines(), report.then_lines(), report.goal_lines()]
        rows.append(
            {
                "facts": facts,
                "known": known is not None,
                "typed": [target, price, goal],
                "lines": lines,
            }
        )
    return rows


def main() -> int:
    """Write every golden file of this group."""
    standard = projection.ProjectionInputs.default(date(2026, 12, 25))
    write_golden(
        "status2_projection",
        [{"standard": [standard.target_text, standard.price_text]}]
        + _projection_rows(),
    )
    write_golden("status2_args", args_rows())
    failed = 0
    for part in ["home", "push", "phone", "harvest", "mcp"]:
        script = Path(__file__).with_name(f"dart_parity_status2_{part}.py")
        run = subprocess.run([sys.executable, str(script)], check=False)
        failed = failed or run.returncode
    return failed


if __name__ == "__main__":
    sys.exit(main())
