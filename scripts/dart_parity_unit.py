#!/usr/bin/env python3
"""Write how Python orders and shows the current unit, for the Dart tests.

``dart_parity.py`` runs this script with the others. The homes are the ones
``dart_parity_study.py`` and ``dart_parity_theory.py`` make.
"""

from __future__ import annotations

from dataclasses import asdict
import json
from pathlib import Path
import random
import sys
import tempfile

from dart_parity_study import (
    NOW,
    SUBJECT,
    TODAY,
    Home,
    old_phase,
    phase,
    write_golden,
)
from dart_parity_theory import TutorHome, fill, shown_files

from leetcode_guard._curriculum import Blocks, Theory, load_curriculum
from leetcode_guard._ledger_io import load_ledger
from leetcode_guard._phase_file import write_phase
from leetcode_guard._phase_inputs import gather_phase
from leetcode_guard._pool_cache import read_cache
from leetcode_guard._unit_rank import focus_key
from leetcode_guard._unit_view import read_unit


def rank() -> list[dict[str, object]]:
    """The sort key of every problem in each home that has a pool."""
    rng = random.Random(20261225)
    rows: list[dict[str, object]] = []
    for case in phase()[:50]:
        files = case["files"]
        if not isinstance(files, dict):
            continue
        with tempfile.TemporaryDirectory() as folder:
            home = Home(Path(folder))
            for name, text in files.items():
                home.put(name, text)
            with home.patched():
                curriculum = load_curriculum()
                pool = read_cache(home.path("pool_cache"), key_file=home.key)
                if curriculum is None or pool is None:
                    continue
                theory = tuple(rng.choice(list(Theory)) for _ in curriculum.units)
                solved = frozenset(
                    one.title_slug for one in pool.problems if rng.random() < 0.4
                )
                key = focus_key(
                    Blocks(curriculum, theory),
                    pool.problems,
                    solved,
                    key_file=home.key,
                )
                rows.append(
                    {
                        "files": files,
                        "theory": [one.value for one in theory],
                        "solved": sorted(solved),
                        "keys": [list(key(one)) for one in pool.problems],
                    }
                )
    return rows


def _view_case(rng: random.Random, home: TutorHome) -> list[dict[str, object]]:
    """One home and the unit that Python shows of it, as three small rows."""
    fill(rng, home)
    texts = shown_files(rng)
    (home.folder / "subjects" / SUBJECT).mkdir(parents=True)
    for name, text in texts.items():
        (home.folder / name).write_text(text, encoding="utf-8")
    for name in ("pool_cache", "module_state"):
        if rng.random() < 0.12:
            home.put(name, rng.choice(["{", "[]", json.dumps({"version": 1})]))
    path = home.path("guard_ledger")
    with home.patched():
        state = gather_phase(load_ledger(path, key_file=home.key), key_file=home.key)
        if state is not None and rng.random() < 0.6:
            write_phase(state, day=TODAY, now=NOW, key_file=home.key)
            home.files["theory_phase"] = home.path("theory_phase").read_text("utf-8")
        else:
            old_phase(rng, home, state)
        read = read_unit(path, day=TODAY, key_file=home.key)
    view = asdict(read.view) | {"source": read.source, "minutes": read.minutes}
    return [{"files": dict(home.files)}, {"files": texts}, view]


def view() -> list[dict[str, object]]:
    """What the lock shows of the unit in homes with every kind of damage."""
    rng = random.Random(20261225)
    rows: list[dict[str, object]] = []
    for _ in range(45):
        with tempfile.TemporaryDirectory() as folder:
            rows += _view_case(rng, TutorHome(Path(folder)))
    return rows


def main() -> int:
    """Write the golden files of the unit's order and of its view."""
    write_golden("unit_rank", rank())
    write_golden("unit_view", view())
    return 0


if __name__ == "__main__":
    sys.exit(main())
