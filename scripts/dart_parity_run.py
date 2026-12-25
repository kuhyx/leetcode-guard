#!/usr/bin/env python3
"""Write what one run of the bare command does in many homes, for Dart tests.

``dart_parity.py`` runs this script with the others. The real ``cmd_lock`` runs
on real files under a temporary ``HOME``; only the clock, the display, the
network, the sync and the window are stand-ins, and each notes its turn.
"""

from __future__ import annotations

import contextlib
from datetime import UTC, datetime
from functools import partial
import io
import json
import logging
import os
from pathlib import Path
import random
import re
import shutil
import site
import subprocess
import sys
import tempfile
from types import SimpleNamespace
from unittest import mock

from dart_parity import _day_record
from dart_parity_pool2b import listing
import dart_parity_snapshot as homes
from dart_parity_study import write_golden
import earned_time
from gatelock import log_integrity, morning_session
from gatelock.log_integrity import compute_entry_hmac

from leetcode_guard import (
    _cli,
    _curriculum,
    _daycost,
    _delayed_checks,
    _evening,
    _night_lockdown,
    _x_probe,
)
from leetcode_guard._auth import AuthState
from leetcode_guard._instance import acquire
from leetcode_guard._leetcode import GraphQLResult

_MARK = "LG_RUN_HOME"
_TOPS = (".local", ".config", "plan")
_KINDS = ("demo", "production", "production", "production", "evening", "evening")
_REFUSED = "network error: refused"
_LEDGER_MOST = 16_000


def _files(home: Path) -> dict[str, str]:
    """Every file of the home but the locks."""
    return {
        str(path.relative_to(home)): path.read_text("utf-8")
        for top in _TOPS
        for path in sorted((home / top).rglob("*"))
        if path.is_file() and path.suffix != ".lock"
    }


def _ledger(dice: random.Random, home: Path, key: Path, day: str) -> str:
    """Write a ledger that is small enough to keep in a golden file."""
    path = home / homes._DATA / "ledger.json"
    while True:
        homes._ledger(dice, home, key, day)
        text = path.read_text("utf-8")
        if len(text) < _LEDGER_MOST:
            return text


def _recent(dice: random.Random, now: int) -> dict[str, object]:
    """What LeetCode says of the latest solves."""
    how = dice.random()
    if how < 0.15:
        return {"transport": _REFUSED}
    if how < 0.25:
        return {"errors": ["That user does not exist."]}
    rows = [
        {
            "id": str(900 + number),
            "title": slug.title(),
            "titleSlug": slug,
            "timestamp": str(now - dice.randrange(200_000)),
        }
        for number, slug in enumerate(dice.sample(homes._SLUGS, dice.randrange(5)))
    ]
    return {"data": {"recentAcSubmissionList": rows}}


def _network(dice: random.Random, now: int) -> dict[str, object]:
    """What LeetCode says to each question of the run."""
    counts = [{"difficulty": one, "count": 9} for one in ("Easy", "Medium", "Hard")]
    done = {"submitStatsGlobal": {"acSubmissionNum": counts}}
    rows = [[slug, "Easy", 60.5, "T"] for slug in homes._SLUGS]
    page = {"total": len(rows), "questions": listing(rows)}
    return {
        "recentAcSubmissions": _recent(dice, now),
        "progress": dice.choice(
            (
                {"transport": _REFUSED},
                {"data": {"allQuestionsCount": counts, "matchedUser": done}},
            )
        ),
        "problemsetQuestionList": dice.choice(
            ({"transport": _REFUSED}, {"data": {"problemsetQuestionList": page}})
        ),
        "questionStatus": dice.choice(
            (
                {"transport": _REFUSED},
                {"data": {"question": {"status": None}}},
                {"data": {"question": {"status": "ac"}}},
            )
        ),
    }


def _fill(dice: random.Random, home: Path, key: Path, now: datetime) -> None:
    """Fill the home at random, with the reasons not to lock among it."""
    for name in _TOPS:
        shutil.rmtree(home / name, ignore_errors=True)
    (home / "stamp").unlink(missing_ok=True)
    day = now.astimezone().date().isoformat()
    _ledger(dice, home, key, day)
    if dice.random() < 0.2:
        (home / homes._DATA / "ledger.json").unlink()
    homes._difficulty(dice, home, key)
    homes._pool(dice, home, key, now.timestamp())
    homes._files(dice, home)
    homes._modules(dice, home, key)
    if dice.random() < 0.25:
        path = home / ".local/share/freedays/free_days.json"
        path.parent.mkdir(parents=True)
        path.write_text(json.dumps({"records": [_day_record(day, "free")]}), "utf-8")
    if dice.random() < 0.15:
        entry = {"date": day, "outcome": "kept"}
        entry["exempt_until"] = "2026-12-28T10:00:00+01:00"
        path = home / ".local/state/wake_alarm/morning_session.json"
        path.parent.mkdir(parents=True)
        signed = entry | {"hmac": compute_entry_hmac(entry, key_file=key)}
        path.write_text(json.dumps(signed), "utf-8")
    if dice.random() < 0.2:
        locked = now.timestamp() - dice.choice((600, 86400))
        (home / "stamp").write_text(f"{int(locked)}\n", "ascii")


class _Outside:
    """The stand-ins of one run, and the order they were used in."""

    def __init__(self, home: Path, case: dict[str, object]) -> None:
        self.home = home
        self.case = case
        self.steps: list[object] = []
        self.deps: dict[str, object] | None = None
        self.exit_code = 10

    def wait_x(self, timeout_s: float | None = None, **_: object) -> bool:
        self.steps.append(["x", timeout_s])
        return bool(self.case["x"])

    def look_x(self) -> bool:
        self.steps.append(["x", 0])
        return bool(self.case["x"])

    def sync(self, ledger: Path) -> None:
        self.steps.append(["sync", str(ledger.relative_to(self.home))])
        if self.case["synced"] is not None:
            ledger.write_text(str(self.case["synced"]), "utf-8")

    def marker(self, day: object) -> bool:
        self.steps.append(["marker", str(day)])
        return bool(self.case["studying"])

    def post(self, query: str, variables: dict[str, object]) -> GraphQLResult:
        found = re.search(r"query (\w+)", query)
        assert found is not None
        self.steps.append([found[1], variables])
        said = self.case["network"][found[1]]
        errors = tuple(said.get("errors", ()))
        return GraphQLResult(said.get("data"), errors, said.get("transport"))

    def window(self, kind: str, *, demo_mode: bool, deps: object) -> _Outside:
        view = deps.seams.phase()
        self.steps.append(["window", "demo" if demo_mode else kind])
        self.deps = {
            "ledger": str(deps.ledger_path.relative_to(self.home)),
            "escape": str(deps.escape_path.relative_to(self.home)),
            "username": deps.username,
            "auth": deps.auth.note,
            "pool": [one.title_slug for one in deps.pool.problems],
            "source": deps.pool.source,
            "notes": list(deps.pool.notes),
            "probe": [one.title_slug for one in deps.probe.submissions],
            "reason": deps.probe.reason,
            "sync_on_close": deps.seams.sync_on_close,
            "nudge_port": deps.seams.nudge_port,
            "resume": deps.seams.resume_study,
            "hold": deps.seams.hold is not None,
            "unit": [view.unit, view.phase, view.solved, view.total],
        }
        return self

    def run(self) -> None:
        self.steps.append(["run"])


def _frozen(now: datetime) -> type[datetime]:
    """A datetime whose clock stands still at ``now``."""

    class Frozen(datetime):
        @classmethod
        def now(cls, tz: object = None) -> datetime:
            return now.astimezone(tz) if tz else now.astimezone().replace(tzinfo=None)

    return Frozen


def _case(dice: random.Random, home: Path, number: int) -> dict[str, object]:
    """Run the command once in a random home."""
    key = home / "key"
    key.write_bytes(b"secret")
    month, date = (8, 3) if number % 16 == 0 else dice.choice(homes._DAYS)
    now = datetime(2026, month, date, dice.choice((8, 12, 12, 20)), tzinfo=UTC)
    other = _ledger(dice, home, key, now.astimezone().date().isoformat())
    _fill(dice, home, key, now)
    before = _files(home)
    kind = dice.choice(_KINDS)
    stamp = home / "stamp"
    case: dict[str, object] = {
        "files": before,
        "stamp": stamp.read_text("ascii") if stamp.exists() else None,
        "now": int(now.timestamp() * 1000),
        "kind": kind,
        "x": dice.random() < 0.85,
        "busy": dice.random() < 0.1,
        "synced": other if dice.random() < 0.3 else None,
        "studying": dice.random() < 0.5,
        "network": _network(dice, int(now.timestamp())),
    }
    side = _Outside(home, case)
    client = SimpleNamespace(
        post=side.post, auth=AuthState(cookies=None, note="auth note"), username="kuhy"
    )
    sleeps: list[float] = []
    clock = _frozen(now)
    defer = partial(_cli.defer_for_morning_session, sleep=sleeps.append)
    earned = sys.modules[earned_time.today_window.__module__]
    out, err = io.StringIO(), io.StringIO()
    patches = [
        mock.patch.object(log_integrity, "DEFAULT_HMAC_KEY_FILE", key),
        mock.patch.object(
            _curriculum, "CURRICULUM_FILE", home / "plan/curriculum.json"
        ),
        mock.patch.object(
            _delayed_checks, "DELAYED_CHECKS_FILE", home / "plan/checks.json"
        ),
        mock.patch.object(_night_lockdown, "NIGHT_LOCKDOWN_STAMP", stamp),
        mock.patch.object(_cli, "datetime", clock),
        mock.patch.object(_daycost, "datetime", clock),
        mock.patch.object(earned, "datetime", clock),
        mock.patch.object(morning_session, "_local_now", now.astimezone),
        mock.patch.object(_cli, "wait_for_x_server", side.wait_x),
        mock.patch.object(_evening, "wait_for_x_server", side.wait_x),
        mock.patch.object(_x_probe, "QuietXProbe", lambda **_: side.look_x),
        mock.patch.object(_cli, "sync_quietly", side.sync),
        mock.patch.object(_cli, "read_marker", side.marker),
        mock.patch.object(_cli, "resume_study"),
        mock.patch.object(_cli, "build_client", lambda: client),
        mock.patch.object(_cli, "defer_for_morning_session", defer),
        mock.patch.object(_cli._vt_guard, "install"),
        mock.patch.object(_cli, "LeetcodeGuard", partial(side.window, "production")),
        mock.patch.object(_cli, "EveningGuard", partial(side.window, "evening")),
        mock.patch.dict(os.environ, {"DISPLAY": ":7"}),
        contextlib.redirect_stdout(out),
        contextlib.redirect_stderr(err),
    ]
    with contextlib.ExitStack() as stack:
        held = acquire(_cli.INSTANCE_LOCK_FILE) if case["busy"] else None
        if held is not None:
            stack.callback(held.release)
        for patch in patches:
            stack.enter_context(patch)
        code = _cli.cmd_lock(demo_mode=kind == "demo", evening=kind == "evening")
    after = _files(home)
    return case | {
        "code": code,
        "out": out.getvalue(),
        "err": err.getvalue(),
        "steps": side.steps,
        "slept": sum(sleeps),
        "deps": side.deps,
        "after": {
            name: after.get(name)
            for name in sorted(before | after)
            if after.get(name) != before.get(name)
        },
    }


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
    # The log is not what the command prints.
    logging.getLogger().addHandler(logging.NullHandler())
    home = Path(os.environ[_MARK])
    dice = random.Random(20261225)
    write_golden("run", [_case(dice, home, number) for number in range(120)])
    return 0


if __name__ == "__main__":
    sys.exit(main())
