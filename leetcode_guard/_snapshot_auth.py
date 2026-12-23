"""The old name of the Firebase sign-in, kept for the coach relay.

``leetcode_coach.guard_bridge`` (the utils repo, pinned in requirements.txt)
loads ``leetcode_guard._snapshot_auth`` by that string and calls ``connect``.
The code is in :mod:`leetcode_guard._firebase_session` since 2026-12-23: the
ledger sync signs in with it too, and ``tests/test_push_trigger.py`` lets no
module that decides import a ``_snapshot*`` file. No module of this package
imports this one. It can go when the pinned coach names the new module.
"""

from __future__ import annotations

from leetcode_guard._firebase_session import connect

__all__ = ["connect"]
