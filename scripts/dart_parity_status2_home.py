#!/usr/bin/env python3
"""Write what the snapshot modules say of many homes, for Dart tests.

It runs itself once more with ``HOME`` in a temporary folder, so that every
default path of the guard is under it. The homes are those of
``dart_parity_snapshot``, plus what only these modules read.
"""

from __future__ import annotations

from contextlib import contextmanager
from dataclasses import replace
from datetime import UTC, datetime
import json
import os
from pathlib import Path
import random
import site
import subprocess
import sys
import tempfile
from typing import TYPE_CHECKING
from unittest import mock

from dart_parity_study import write_golden

if TYPE_CHECKING:
    from collections.abc import Callable, Iterator

    from leetcode_guard._ledger import LedgerEntry

_MARK = "LG_STATUS2_HOME"
_SEEDS = 420
_OTHERS = 12
_WHOLE = 8


@contextmanager
def _guard_at(home: Path, used: Path) -> Iterator[None]:
    """Point the key and the plan files into ``home``."""
    from gatelock import log_integrity

    from leetcode_guard import _curriculum, _delayed_checks

    with (
        mock.patch.object(log_integrity, "DEFAULT_HMAC_KEY_FILE", used),
        mock.patch.object(
            _curriculum, "CURRICULUM_FILE", home / "plan/curriculum.json"
        ),
        mock.patch.object(
            _delayed_checks, "DELAYED_CHECKS_FILE", home / "plan/checks.json"
        ),
    ):
        yield


def _review(
    dice: random.Random, targets: list[tuple[str, str]], now: int
) -> str | None:
    """A review_due.json for ``targets``: due, clear, partial, forged or none."""
    from gatelock.log_integrity import compute_entry_hmac

    kind = dice.choice(("none", "due", "due", "clear", "partial", "forged"))
    if kind == "none":
        return None
    rows = []
    for subject, module in targets[1:] if kind == "partial" else targets:
        due = [now - 5, now, now + 5] if kind in ("due", "forged") else [now + 9]
        detail = {"subject": subject, "module": module, "due_ms": due, "at": 5.5}
        row = {"kind": "review_due", "day": "2026-12-20", "detail": detail}
        mac = compute_entry_hmac(row)
        rows.append(row | {"hmac": "0" * 64 if kind == "forged" else mac})
    return json.dumps({"version": 1, "entries": rows})


def _lock_row(
    dice: random.Random, home: Path, row: dict[str, object]
) -> dict[str, object]:
    """Ask for the lock block of the home ``row`` was made in."""
    from leetcode_guard import _snapshot_lock
    from leetcode_guard._constants import LEDGER_FILE
    from leetcode_guard._ledger_io import load_ledger
    from leetcode_guard._status import gather_status

    now = datetime.fromtimestamp(int(str(row["now"])) / 1000, UTC)
    used = home / ("key" if row["signed"] else "no-key")
    tutor = dice.random() < 0.7
    with (
        _guard_at(home, used),
        mock.patch.object(
            _snapshot_lock, "find_tutor", return_value="t" if tutor else None
        ),
    ):
        gate = gather_status(now=now, key_file=used)
        review = _review(
            dice, list(gate.unit.view.review_targets), int(str(row["now"]))
        )
        files = dict(row["files"])
        if review is not None:
            path = home / ".local/share/tutor/review_due.json"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(review, encoding="utf-8")
            files[str(path.relative_to(home))] = review
        ledger = load_ledger(LEDGER_FILE, key_file=used)
        block = _snapshot_lock.gather_lock(
            gate.verdict, gate.unit.view, ledger, at=now, key_file=used
        )
    return {
        "files": files,
        "now": row["now"],
        "signed": row["signed"],
        "tutor": tutor,
        "lock": json.dumps(block),
    }


def _timed(make: Callable[..., LedgerEntry]) -> Callable[..., LedgerEntry]:
    """``make``, with the id and submission time a LeetCode credit has."""

    def timed(name: str, *rest: object) -> LedgerEntry:
        one = make(name, *rest)
        # Around the delayed checks' offer times, so some are passed, some not.
        at = 1_798_000_000 + (int(name[1:]) % 7 - 3) * 500_000
        return replace(
            one,
            entry_id=f"ac:{name}",
            detail=one.detail | {"submitted_at": str(at)},
        )

    return timed


def _homes(home: Path) -> None:
    """Keep every SOLVE home of many, and a few of the others."""
    import dart_parity_snapshot as snapshot
    from dart_parity_status2_cli import command_row
    from dart_parity_status2_full import full_row

    locks: list[dict[str, object]] = []
    statuses: list[dict[str, object]] = []
    commands: list[dict[str, object]] = []
    others = 0
    for seed in range(_SEEDS):
        with mock.patch.object(snapshot, "entry", _timed(snapshot.entry)):
            row = snapshot._case(random.Random(seed), home)
        if dict(row["unit"])["phase"] != "solve":
            if others >= _OTHERS:
                continue
            others += 1
        dice = random.Random(seed + 1)
        locks.append(_lock_row(dice, home, row))
        if len(locks) % 3 == 0:
            with _guard_at(home, home / ("key" if row["signed"] else "no-key")):
                statuses.append(full_row(dice, home, row, whole=len(statuses) < _WHOLE))
                commands.append(command_row(dice, home, row))
    write_golden("status2_lock", locks)
    write_golden("status2_whole", statuses[:_WHOLE])
    write_golden("status2_full", statuses[_WHOLE:])
    write_golden("status2_commands", commands)


def main() -> int:
    """Start the run under a temporary home, or be that run."""
    if _MARK not in os.environ:
        with tempfile.TemporaryDirectory() as folder:
            env = os.environ | {
                _MARK: folder,
                "HOME": folder,
                "PYTHONUSERBASE": site.getuserbase(),
            }
            env.pop("FOCUS_PROJECT_DATA", None)
            return subprocess.run(
                [sys.executable, __file__], env=env, check=False
            ).returncode
    _homes(Path(os.environ[_MARK]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
