#!/usr/bin/env python3
"""Write what the snapshot push does and gathers, for Dart tests.

It runs itself once more with ``HOME`` in a temporary folder, so that every
default path of the guard is under it. No network: the store is a fake and
the profile fetch is refused.
"""

from __future__ import annotations

from datetime import UTC, datetime
import json
import logging
import os
from pathlib import Path
import shutil
import site
import subprocess
import sys
import tempfile
from types import SimpleNamespace
from unittest import mock

from dart_parity_study import write_golden

_MARK = "LG_STATUS2_PUSH_HOME"
NOW = 1_798_200_000


class Store:
    """Records every write; the ``at``-th one raises ``error``."""

    def __init__(self, error: BaseException | None, at: int) -> None:
        self.calls: list[list[str]] = []
        self.error = error
        self.at = at

    def put_file_text(self, path: str, text: str, *, message: str) -> None:
        """One write."""
        if self.error is not None and len(self.calls) == self.at:
            raise self.error
        self.calls.append([path, text, message])


def _error(kind: str) -> BaseException:
    from crdt_sync import ConfigError, E2eLockedError, RemoteSyncError

    kinds = {
        "sync": RemoteSyncError,
        "config": ConfigError,
        "locked": E2eLockedError,
        "value": ValueError,
    }
    return kinds[kind](f"made up {kind} failure")


def _read(path: Path) -> str | None:
    return path.read_text(encoding="utf-8") if path.exists() else None


def _snapshot(number: int, content: str) -> dict[str, object]:
    return {
        "schema": 7,
        "generated_at": f"2026-12-25T12:{number:02}:00+01:00",
        "status": {"z": content, "a": [1.0, 0.1, None, True, "ż → \u2028 \U0001f642"]},
        "coach": None,
    }


def _push_rows(home: Path) -> list[dict[str, object]]:
    """One home through many pushes; the state carries over."""
    from leetcode_guard import _snapshot_push as push

    share = home / ".local/share/leetcode_guard"
    plan: list[tuple[str, str | None, int]] = [
        ("first", None, 0),
        ("first", None, 0),
        ("first", "sync", 0),
        ("second", "sync", 0),
        ("second", "config", -1),
        ("second", "locked", -1),
        ("second", "sync", 1),
        ("second", "sync", 2),
        ("second", None, 0),
        ("third", "value", -1),
        ("third", "value", 0),
        ("third", None, 0),
    ]
    rows = []
    for number, (content, kind, at) in enumerate(plan):
        snapshot = _snapshot(number, content)
        store = Store(None if kind is None or at < 0 else _error(kind), at)

        def connect(
            made: Store = store, name: str | None = kind, when: int = at
        ) -> Store:
            if name is not None and when < 0:
                raise _error(name)
            return made

        with mock.patch.object(push, "gather_snapshot", return_value=snapshot):
            result = push.push_quietly(connect=connect)
        rows.append(
            {
                "snapshot": json.dumps(snapshot),
                "kind": kind,
                "at": at,
                "result": [result.pushed, result.reason, result.size],
                "calls": store.calls,
                "local": _read(share / "snapshot.json"),
                "state": _read(share / "snapshot_push_state.json"),
            }
        )
    return rows


def _gather_rows(home: Path) -> list[dict[str, object]]:
    """What is gathered from homes that hold almost nothing."""
    from gatelock import log_integrity

    from leetcode_guard import (
        _profile_cache,
        _snapshot_lock,
        _snapshot_push,
        _status_timer,
    )

    moment = datetime.fromtimestamp(NOW, UTC)
    # The machine's own key would make the answer depend on where this runs.
    no_key = home / "no-key"
    refused = SimpleNamespace(ok=False, data={}, errors=(), transport_error="no")

    class Client:
        username = "nobody"

        def post(self, *_args: object) -> GraphqlResult:
            return refused

    progress = json.dumps(
        {
            "version": 1,
            "solved": {"Easy": 3, "Medium": 2, "Hard": 1},
            "total": {"Easy": 900, "Medium": 1900, "Hard": 850},
            "fetched_at": float(NOW - 100),
        }
    )
    running = json.dumps({"state": "running", "unit": "graphs", "rev": 2})
    # A whole number no float can hold: Python drops the whole section.
    huge = '{"state": "done", "started_at": 1' + "0" * 400 + "}"
    homes: list[dict[str, str]] = [
        {".local/share/tutor/postmortems/progress.json": huge},
        {},
        {
            ".local/share/leetcode_guard/progress_cache.json": progress,
            ".local/share/tutor/postmortems/progress.json": running,
        },
    ]
    rows = []
    for files in homes:
        for child in home.iterdir():
            if child.name != ".local" or (child / "share").exists():
                shutil.rmtree(child, ignore_errors=True)
        for name, text in files.items():
            path = home / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        with (
            mock.patch.object(log_integrity, "DEFAULT_HMAC_KEY_FILE", no_key),
            mock.patch.object(_profile_cache, "build_client", return_value=Client()),
            mock.patch.object(_snapshot_push, "read_coach", return_value=None),
            mock.patch.object(_status_timer, "_run_systemctl", return_value=None),
            mock.patch.object(_snapshot_lock, "find_tutor", return_value=None),
        ):
            snapshot = _snapshot_push.gather_snapshot(now=moment)
        text = json.dumps(snapshot).replace(str(home), "<home>")
        rows.append({"files": files, "now": NOW * 1000, "text": text})
    return rows


def _infinite_rows(home: Path) -> list[dict[str, str]]:
    """Post-mortem times too large for a float: Python writes ``Infinity``."""
    from leetcode_guard import _postmortem_progress

    path = home / ".local/share/tutor/postmortems/progress.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    rows = []
    for number in ("1e400", "-1e400", "1.5e308"):
        text = (
            f'{{"state": "done", "started_at": {number}, "stage_at": {number},'
            f' "finished_at": {number}, "estimate_s": {number}}}'
        )
        path.write_text(text, encoding="utf-8")
        shaped = _postmortem_progress.read_progress(path.parents[1])
        rows.append({"text": text, "written": json.dumps(shaped)})
    return rows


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
    logging.disable(logging.CRITICAL)
    home = Path(os.environ[_MARK])
    write_golden("status2_push", _push_rows(home))
    write_golden("status2_gather", _gather_rows(home))
    write_golden("status2_infinite", _infinite_rows(home))
    return 0


if __name__ == "__main__":
    sys.exit(main())
