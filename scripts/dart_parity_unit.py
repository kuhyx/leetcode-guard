#!/usr/bin/env python3
"""Write how Python orders the current unit's problems, for the Dart tests.

``dart_parity.py`` runs this script with the others. The homes are the ones
``dart_parity_study.py`` makes for the phase.
"""

from __future__ import annotations

from pathlib import Path
import random
import sys
import tempfile

from dart_parity_study import Home, phase, write_golden

from leetcode_guard._curriculum import Blocks, Theory, load_curriculum
from leetcode_guard._pool_cache import read_cache
from leetcode_guard._unit_rank import focus_key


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


def main() -> int:
    """Write the golden files of the unit's order."""
    write_golden("unit_rank", rank())
    return 0


if __name__ == "__main__":
    sys.exit(main())
