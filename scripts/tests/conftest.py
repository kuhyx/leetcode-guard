"""Keep the git commands of the script tests inside the folder they name.

A push from a linked worktree gives ``GIT_DIR`` to its hooks, and so to these
tests. ``git -C <tmp> init`` then changed the real clone: on 2026-12-25 it
became bare, with the user "t", two times. The variables go when this file
loads, before any fixture of any scope runs, in each ``pytest -n`` worker.
"""

from __future__ import annotations

import os

for _name in [name for name in os.environ if name.startswith("GIT_")]:
    del os.environ[_name]
