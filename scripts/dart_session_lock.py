#!/usr/bin/env python3
"""Write what the Python lock decides and saves, poll by poll.

``dart_parity_session.py`` runs this in a process of its own whose HOME is an
empty folder, so that no real file is read.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
from typing import Any

from dart_parity_study import write_golden
from dart_session_lock_runs import runs

from leetcode_guard._harvest import SeedStamp, seed_ledger
from leetcode_guard._ledger_io import Ledger, append, load_ledger, share
from leetcode_guard._lock import LeetcodeGuard
from leetcode_guard._poll_worker import prepare
from leetcode_guard._submissions import AcSubmission, ProbeStatus, SolveProbe

# In local time, as the lock's own clock gives it: the ledger keeps the offset.
NOW = datetime(2026, 8, 10, 12, 0, tzinfo=UTC).astimezone()


def probe_of(ids: list[str] | None) -> SolveProbe:
    """LeetCode's list of ``ids``; ``None`` is no answer."""
    if ids is None:
        return SolveProbe(status=ProbeStatus.UNVERIFIABLE, submissions=(), reason="x")
    solves = tuple(
        AcSubmission(i, f"T {i}", f"slug-{i}", 1786350000 + n, "python3")
        for n, i in enumerate(ids)
    )
    return SolveProbe(status=ProbeStatus.OK, submissions=solves, reason="list")


def work_case(folder: Path, *, demo: bool, write: bool) -> dict[str, object]:
    """One lock over a day that takes two solves."""
    key, path = folder / "key", folder / "ledger.json"
    key.write_bytes(b"secret")
    stamp = SeedStamp(day=NOW.date() - timedelta(days=3), now=NOW, key_file=key)
    seed_ledger(Ledger(), probe_of(["old"]), stamp=stamp, path=path)
    start = path.read_text(encoding="utf-8")
    share(path)
    guard: Any = LeetcodeGuard.__new__(LeetcodeGuard)
    guard.deps = SimpleNamespace(
        write_ledger=write,
        ledger_path=path,
        key_file=key,
        moment=lambda: NOW,
        seams=SimpleNamespace(preview=False),
    )
    guard.run_state = SimpleNamespace(
        demo=demo, phases=SimpleNamespace(read_now=lambda: None)
    )
    guard.ledger = load_ledger(path, key_file=key)
    steps: list[dict[str, object]] = []
    for ids in (["old"], None, ["one", "old"], ["one"], ["two", "one"], ["two"]):
        done = prepare(guard, probe_of(ids))
        append(guard.ledger, list(done.rows))
        verdict: Any = done.decision
        steps.append(
            {
                "ids": ids,
                "gained": done.gained,
                "state": verdict.state.value,
                "needed": verdict.needed,
                "counts": done.counts,
                "ledger": path.read_text(encoding="utf-8"),
            }
        )
    return {"demo": demo, "write": write, "start": start, "steps": steps}


def main() -> int:
    """Write the golden files of the lock itself."""
    rows: list[dict[str, object]] = []
    for demo, write in ((False, True), (True, True), (False, False)):
        with tempfile.TemporaryDirectory() as folder:
            rows.append(work_case(Path(folder), demo=demo, write=write))
    write_golden("session_work", rows)
    with tempfile.TemporaryDirectory() as folder:
        start = work_case(Path(folder), demo=False, write=False)["start"]
    assert isinstance(start, str)
    write_golden("session_lock", runs(start, NOW, probe_of))
    return 0


if __name__ == "__main__":
    sys.exit(main())
