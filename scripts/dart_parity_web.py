#!/usr/bin/env python3
"""Write what the Python web routes and opener answer, for the Dart tests.

Run: ``PYTHONPATH=. python3 scripts/dart_parity_web.py``
"""

from __future__ import annotations

from datetime import timedelta
import json
from pathlib import Path
import random
import sys
import tempfile
from unittest import mock

from dart_parity_study import write_golden
from dart_parity_theory import NOW, TODAY, TutorHome, _minutes, fill

from leetcode_guard import _constants, _gate_today
from leetcode_guard._ledger_io import load_ledger
from leetcode_guard._theory_credit import poll_theory
from leetcode_guard._web_theory import build_theory_payload


def _theory_case(rng: random.Random, folder: Path, nth: int) -> dict[str, object]:
    """One home, sometimes already looked at, and the route's answer."""
    home = TutorHome(folder)
    minutes = fill(rng, home)
    with (
        home.patched(),
        mock.patch.object(_constants, "LEDGER_FILE", home.path("guard_ledger")),
        mock.patch.object(_constants, "DIFFICULTY_FILE", home.path("difficulty")),
        mock.patch.object(_gate_today.freedays, "is_free_day", return_value=False),
        mock.patch.object(_gate_today, "leetcode_stands_down", return_value=False),
        mock.patch.object(_gate_today, "focus_day_name", return_value=None),
        mock.patch.object(_gate_today, "workday_penalty_for", return_value=False),
    ):
        if nth % 3:
            ledger = load_ledger(home.path("guard_ledger"), key_file=home.key)
            poll_theory(
                ledger,
                home.path("guard_ledger"),
                day=TODAY,
                now=NOW - timedelta(hours=14),
                key_file=home.key,
            )
            home.put_rows("ledger", minutes + _minutes(rng, 20))
        # The first cases lose one input each.
        broken = ["pool_cache", "curriculum", "ledger", "guard_ledger"]
        if nth < 2 * len(broken):
            path = home.path(broken[nth // 2])
            if nth % 2:
                path.write_text("{broken", encoding="utf-8")
            else:
                path.unlink(missing_ok=True)
        files = {
            path.relative_to(folder).with_suffix("").as_posix(): path.read_text(
                encoding="utf-8"
            )
            for path in sorted(folder.rglob("*.json"))
        }
        answer = build_theory_payload(now=NOW, key_file=home.key)
    return {"files": files, "answer": json.dumps(answer)}


def theory() -> list[dict[str, object]]:
    """Random homes, each asked once."""
    rng = random.Random(20261225)
    cases = []
    for nth in range(40):
        with tempfile.TemporaryDirectory() as folder:
            cases.append(_theory_case(rng, Path(folder), nth))
    return cases


def main() -> int:
    """Write the golden files of the web group."""
    write_golden("web_theory", theory())
    return 0


if __name__ == "__main__":
    sys.exit(main())
