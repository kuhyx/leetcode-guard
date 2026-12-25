#!/usr/bin/env python3
"""Write what a harvest and its display lines answer, for Dart tests.

It runs itself once more with ``HOME`` in a temporary folder, so
that every default path of the guard is under it, once per time zone. No network: LeetCode is a
fake, and the five display jobs are replaced before ``main`` calls them.
"""

from __future__ import annotations

import contextlib
from datetime import UTC, datetime
import io
import json
import logging
import os
from pathlib import Path
import random
import shutil
import site
import subprocess
import sys
import tempfile
from types import SimpleNamespace
from typing import Any
from unittest import mock

from dart_parity_study import write_golden

_MARK = "LG_STATUS2_HARVEST_HOME"
NOON = datetime(2026, 12, 24, 11, 30, 1, 250, tzinfo=UTC)
_DATA = ".local/share/leetcode_guard"
_TUTOR = ".local/share/tutor"
_LEDGER = f"{_DATA}/ledger.json"
_ZONES = ["UTC", "Europe/Warsaw"]
_AFTER = ["ledger", "difficulty", "difficulty_unresolved", "theory_phase"]


class StateError(Exception):
    """Named and worded like Dart's, so both fences print one text."""

    def __str__(self) -> str:
        """What Dart's ``toString`` says."""
        return "Bad state: boom"


def _entry(kind: str, **fields: Any) -> dict[str, object]:
    from leetcode_guard import _ledger, _ledger_entries

    build = getattr(_ledger_entries, f"{kind}_entry")
    return _ledger.to_json(build(day=NOON.date(), now=NOON, **fields))


def _seeded(*rows: object) -> str:
    seed = _entry("bootstrap", seeded=0)
    return json.dumps({"version": 1, "entries": [seed, *rows]})


def _solve(number: int) -> dict[str, str]:
    stamp = int(NOON.timestamp()) - 600 + number
    slug = f"problem-{number}"
    return {
        "id": str(number),
        "title": slug,
        "titleSlug": slug,
        "timestamp": str(stamp),
    }


class Client:
    """A LeetCode that lists ``solves``; None cannot be reached."""

    username = "nobody"

    def __init__(self, solves: int | None, arm: Path | None) -> None:
        self.solves = solves
        self.arm = arm
        self.held: Any = None

    def post(self, _query: str, variables: dict[str, Any]) -> Any:
        """The recent list, or one problem's difficulty."""
        from leetcode_guard._instance import acquire
        from leetcode_guard._leetcode import GraphQLResult

        if "titleSlug" in variables:
            return GraphQLResult(data={"question": {"difficulty": "Medium"}})
        if self.arm is not None:
            self.held = acquire(self.arm)
        if self.solves is None:
            return GraphQLResult(transport_error="no route")
        rows = [_solve(n) for n in range(1, self.solves + 1)]
        return GraphQLResult(data={"recentAcSubmissionList": rows})


def _theory_files() -> list[tuple[dict[str, str], int]]:
    """Homes of the theory goldens' maker in which a poll pays something."""
    import dart_parity_theory as theory

    found: list[tuple[dict[str, str], int]] = []
    for seed in range(400):
        with tempfile.TemporaryDirectory() as folder:
            home = theory.TutorHome(Path(folder))
            theory.fill(random.Random(seed), home)
            rows = json.loads(home.files["guard_ledger"])["entries"]
            if not isinstance(rows, list):
                continue
            files = {
                (
                    "plan/curriculum.json"
                    if name == "curriculum"
                    else f"{_DATA}/pool_cache.json"
                    if name == "pool_cache"
                    else f"{_TUTOR}/{name}.json"
                ): text
                for name, text in home.files.items()
                if name != "guard_ledger"
            }
            files[_LEDGER] = _seeded(*rows)
            with home.patched():
                ledger = theory.load_ledger(
                    home.path("guard_ledger"), key_file=home.key
                )
                seen = theory.poll_theory(
                    ledger,
                    home.path("guard_ledger"),
                    day=NOON.date(),
                    now=NOON,
                    key_file=home.key,
                )
            if seen.minted:
                found.append((files, len(seen.minted)))
        if len(found) == 2:
            break
    return found


def _plan(theory: list[tuple[dict[str, str], int]]) -> list[dict[str, Any]]:
    seeded = {_LEDGER: _seeded()}
    from leetcode_guard._submissions import AcSubmission

    solved = AcSubmission("1", "problem-1", "problem-1", 1, "python3")
    credit = _entry("credit", submission=solved)
    known = {_LEDGER: _seeded(credit)}
    stamp = {"stamp": str(int(NOON.timestamp()) - 60)}
    early = datetime(2026, 8, 1, 12, tzinfo=UTC)
    return [
        {"files": {}, "solves": 1, "now": early},
        {"files": seeded, "solves": 1, "held": "harvest"},
        {"files": seeded, "solves": 1, "held": "instance"},
        {"files": seeded, "solves": 1, "arm": True},
        {"files": {}, "solves": 1},
        {"files": seeded, "solves": None},
        {"files": seeded, "solves": 0},
        {"files": known, "solves": 1},
        {"files": seeded, "solves": 1},
        {"files": seeded, "solves": 1, **stamp},
        {"files": seeded, "solves": 30},
        {"files": known, "solves": 30},
        *[
            {"files": files, "solves": solves}
            for files, _ in theory
            for solves in (0, 1, None)
        ],
    ]


def _rows(home: Path, key: Path) -> list[dict[str, object]]:
    from leetcode_guard import _curriculum, _harvest_run, _night_lockdown
    from leetcode_guard._instance import acquire

    theory = _theory_files()
    rows = []
    for case in _plan(theory):
        shutil.rmtree(home / ".local" / "share" / "leetcode_guard", ignore_errors=True)
        shutil.rmtree(home / ".local" / "share" / "tutor", ignore_errors=True)
        shutil.rmtree(home / "plan", ignore_errors=True)
        for name, text in case["files"].items():
            (home / name).parent.mkdir(parents=True, exist_ok=True)
            (home / name).write_text(text, encoding="utf-8")
        data = home / _DATA
        stamp = home / "night-stamp"
        stamp.unlink(missing_ok=True)
        if "stamp" in case:
            stamp.write_text(case["stamp"], encoding="utf-8")
        held = None
        if "held" in case:
            held = acquire(data / f"{case['held']}.lock")
        client = Client(
            case["solves"], data / "instance.lock" if "arm" in case else None
        )
        moment = case.get("now", NOON)

        class Clock(datetime):
            at = moment

            @classmethod
            def now(cls, tz: Any = None) -> Any:
                return cls.at

        with (
            mock.patch.object(_harvest_run, "datetime", Clock),
            mock.patch.object(_harvest_run, "build_client", return_value=client),
            mock.patch.object(
                _curriculum, "CURRICULUM_FILE", home / "plan" / "curriculum.json"
            ),
            mock.patch.object(_night_lockdown, "NIGHT_LOCKDOWN_STAMP", stamp),
        ):
            line = _harvest_run.run_harvest()
        for lock in (held, client.held):
            if lock is not None:
                lock.release()
        rows.append(
            {
                # The run's zone, so a test picks the rows of its own.
                "offset": int(NOON.astimezone().utcoffset().total_seconds() // 60),
                "files": case["files"],
                "solves": case["solves"],
                "held": case.get("held"),
                "arm": "arm" in case,
                "stamp": case.get("stamp"),
                "now": int(moment.timestamp() * 1_000_000),
                "line": line,
                "after": {
                    name: (data / f"{name}.json").read_text(encoding="utf-8")
                    if (data / f"{name}.json").exists()
                    else None
                    for name in _AFTER
                },
            }
        )
    assert key.exists()
    return rows


class _Kept(logging.Handler):
    def __init__(self) -> None:
        super().__init__(logging.WARNING)
        self.lines: list[str] = []

    def emit(self, record: logging.LogRecord) -> None:
        self.lines.append(record.getMessage())


def _say(fails: bool, text: str) -> Any:
    def job(**_kwargs: object) -> str:
        if fails:
            raise StateError
        return text

    return job


def _line_rows() -> list[dict[str, object]]:
    """``main``'s whole output, with each of the five jobs working or not."""
    from leetcode_guard import (
        _attempt_line,
        _delayed_sync,
        _display_lines,
        _harvest_run,
        _history_sync,
        _phone_errors_sync,
        _snapshot_push,
    )

    names = ["snapshot", "phone errors", "attempts", "delayed", "history"]
    rows = []
    for broken in [[], *([name] for name in names), names]:
        jobs = {name: _say(name in broken, f"{name} done") for name in names}

        def pushed(jobs: dict[str, Any] = jobs) -> SimpleNamespace:
            return SimpleNamespace(reason=jobs["snapshot"]())

        kept = _Kept()
        logger = logging.getLogger(_display_lines.__name__)
        logger.addHandler(kept)
        out = io.StringIO()
        with (
            mock.patch.object(_harvest_run, "run_harvest", _say(False, "idle")),
            mock.patch.object(_harvest_run, "configure_logging"),
            mock.patch.object(_snapshot_push, "push_quietly", pushed),
            mock.patch.object(_phone_errors_sync, "sync_quietly", jobs["phone errors"]),
            mock.patch.object(_attempt_line, "attempts_line", jobs["attempts"]),
            mock.patch.object(_delayed_sync, "delayed_line", jobs["delayed"]),
            mock.patch.object(_history_sync, "history_line", jobs["history"]),
            contextlib.redirect_stdout(out),
        ):
            code = _harvest_run.main()
        logger.removeHandler(kept)
        rows.append(
            {"broken": broken, "out": out.getvalue(), "log": kept.lines, "code": code}
        )
    return rows


def _child() -> int:
    """The run under the temporary home: its rows, as JSON on disk."""
    logging.disable(logging.CRITICAL)
    home = Path(os.environ[_MARK])
    key = home / "key"
    key.write_bytes(b"secret")
    from gatelock import log_integrity

    with mock.patch.object(log_integrity, "DEFAULT_HMAC_KEY_FILE", key):
        rows = _rows(home, key)
        logging.disable(logging.NOTSET)
        logging.getLogger().addHandler(logging.NullHandler())
        said = _line_rows()
    (home / "rows.json").write_text(json.dumps([rows, said]), encoding="utf-8")
    return 0


def main() -> int:
    """Run under a temporary home in each zone, or be one of those runs."""
    if _MARK in os.environ:
        return _child()
    harvests: list[object] = []
    for zone in _ZONES:
        with tempfile.TemporaryDirectory() as folder:
            env = os.environ | {
                _MARK: folder,
                "HOME": folder,
                "TZ": zone,
                "PYTHONUSERBASE": site.getuserbase(),
            }
            env.pop("FOCUS_PROJECT_DATA", None)
            code = subprocess.run(
                [sys.executable, __file__], env=env, check=False
            ).returncode
            if code:
                return code
            text = (Path(folder) / "rows.json").read_text(encoding="utf-8")
        rows, said = json.loads(text)
        harvests += rows
    write_golden("status2_harvest", harvests)
    write_golden("status2_lines", said)
    return 0


if __name__ == "__main__":
    sys.exit(main())
