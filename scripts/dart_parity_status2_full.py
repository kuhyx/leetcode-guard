"""The whole status and the whole snapshot of a home, for Dart tests.

Used by ``dart_parity_status2_home.py``, which has pointed ``HOME`` at a
temporary folder before this is imported.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import UTC, datetime, timedelta
import json
from typing import TYPE_CHECKING
from unittest import mock

from dart_parity_pool2 import entry
from gatelock import _escape
from gatelock._escape_types import EscapeDraft

from leetcode_guard import _snapshot_lock, _status_timer
from leetcode_guard._escape_flow import build_tracker as build_escapes
from leetcode_guard._ledger import CREDIT, sign
from leetcode_guard._ledger_io import load_ledger, save_ledger
from leetcode_guard._network_incident import build_tracker as build_incidents
from leetcode_guard._profile import Profile
from leetcode_guard._snapshot import build_snapshot
from leetcode_guard._snapshot_status import status_section
from leetcode_guard._status_full import gather_full

if TYPE_CHECKING:
    from pathlib import Path
    import random

_DATA = ".local/share/leetcode_guard"
_TIMERS: list[tuple[str | None, str | None]] = [
    ("enabled\n", "NextElapseUSecRealtime=Fri 2026-12-25 09:00:00 CET\n"),
    ("enabled\n", "NextElapseUSecRealtime=\n"),
    ("disabled\n", "NextElapseUSecRealtime=\n"),
    ("\n", ""),
    (None, None),
]


def _budgets(dice: random.Random, home: Path, used: Path, now: datetime) -> None:
    """Record a few uses of both ways out."""
    for build, name in (
        (build_escapes, "escape_history.json"),
        (build_incidents, "network_incidents.json"),
    ):
        path = home / _DATA / name
        kind = dice.choice(("none", "some", "some", "broken"))
        if kind == "broken":
            path.write_text("{", encoding="utf-8")
        if kind != "some":
            continue
        tracker = build(path, key_file=used)
        for _ in range(dice.randint(1, 4)):
            day = now - timedelta(days=dice.choice((0, 1, 6, 7, 29, 30, 89, 90)))
            draft = EscapeDraft("why", "now", 3, "a long story " * 9)
            tracker.record(draft, today=day.date().isoformat())


def _caches(dice: random.Random, home: Path, now: datetime) -> None:
    """Write the statements cache, the progress mirror and the sync token."""
    at = now.timestamp() - 86400 * dice.choice((-1, 0, 0.25, 0.75, 1.05, 3.15, 40))
    statements: list[object] = [
        {"fetched_at": at, "statements": [1, 2, 3]},
        {"fetched_at": int(at), "statements": {}},
        {"fetched_at": True, "statements": []},
        {"statements": [1]},
        [],
        None,
    ]
    solved = {"Easy": 100, "Medium": 40, "Hard": 3}
    total = {"Easy": 900, "Medium": 1900, "Hard": 850}
    good = {"version": 1, "solved": solved, "total": total, "fetched_at": at}
    progress: list[object] = [
        good,
        good | {"fetched_at": int(at)},
        good | {"solved": {"Easy": 880, "Medium": 1899, "Hard": 0}},
        good | {"version": 2},
        good | {"total": {"Easy": 1}},
        None,
    ]
    chosen = {"statements_cache.json": statements, "progress_cache.json": progress}
    for name, choices in chosen.items():
        value = dice.choice(choices)
        if value is not None:
            (home / _DATA / name).write_text(json.dumps(value), encoding="utf-8")
    if dice.random() < 0.5:
        path = home / ".config/leetcode_guard/sync_token"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("t", encoding="utf-8")


def _off_days(dice: random.Random, home: Path, now: datetime) -> None:
    """Mark days around today free or sick, some keeping lockers on."""
    keeps = [None, ["leetcode"], ["alarm"], ["alarm", "leetcode"], [], "all"]
    marks = {"freedays/free_days": "free", "sickdays/sick_days": "sick"}
    for name, word in marks.items():
        rows: dict[str, object] = {}
        for offset in dice.sample(range(1, 380), 20) + [-3, 0][: dice.randint(0, 2)]:
            day = (now + timedelta(days=offset)).date()
            stamp = "2026-08-01T10:00:00.000Z-0000-pc"
            fields: dict[str, object] = {"state": [word, stamp]}
            keep = dice.choice(keeps) if word == "sick" else None
            if keep is not None:
                fields["keep"] = [keep, stamp]
            deleted = dice.random() < 0.1
            row = {"id": day.isoformat(), "fields": fields, "deleted": deleted}
            rows[day.isoformat()] = row
        path = home / f".local/share/{name}.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(rows), encoding="utf-8")


def _states(dice: random.Random, home: Path, used: Path, now: datetime) -> None:
    """Sometimes bank enough for the day, or give the day to a focus project."""
    kind = dice.choice(("rich", "focus", "", "", ""))
    if kind == "rich":
        path = home / _DATA / "ledger.json"
        ledger = load_ledger(path, key_file=used)
        one = replace(entry("rich", "two-sum", "1", CREDIT), amount=500)
        one = replace(one, detail=one.detail | {"source": "leetcode"})
        ledger.entries["rich"] = sign(one, key_file=home / "key")
        save_ledger(path, ledger)
    elif kind == "focus":
        project = {
            "id": "p",
            "name": "Thesis",
            "daily_minutes": 60,
            "unlock_minutes": 30,
            "start": (now - timedelta(days=3)).date().isoformat(),
            "end": (now + timedelta(days=9)).date().isoformat(),
            "replaces": ["leetcode"],
        }
        path = home / ".local/share/focus_project/projects.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"projects": [project]}), encoding="utf-8")


def _profile(dice: random.Random, now: datetime) -> Profile | None:
    """A profile, sometimes without calendar or acceptance."""
    if dice.random() < 0.2:
        return None
    days = {
        (now - timedelta(days=ago)).date().isoformat(): dice.randint(0, 4)
        for ago in range(12, -1, -1)
        if dice.random() < 0.8
    }
    return Profile(
        solved={"Hard": 3, "Easy": 100, "Medium": 40},
        total={"Easy": 900, "Medium": 1900, "Hard": 850},
        calendar=dice.choice((days, days, None)),
        acceptance_rate=dice.choice((47.1, 50.0, None)),
        fetched_at=now.timestamp() - dice.choice((0.0, 3.75, 86400.5)),
    )


def full_row(
    dice: random.Random, home: Path, row: dict[str, object], *, whole: bool
) -> dict[str, object]:
    """Ask for the status, or the ``whole`` snapshot, of the home of ``row``."""
    now = datetime.fromtimestamp(int(str(row["now"])) / 1000, UTC)
    used = home / ("key" if row["signed"] else "no-key")
    (home / _DATA).mkdir(parents=True, exist_ok=True)
    _budgets(dice, home, used, now)
    _caches(dice, home, now)
    _off_days(dice, home, now)
    _states(dice, home, used, now)
    files = {
        str(path.relative_to(home)): path.read_text("utf-8")
        for top in (".local", ".config", "plan")
        for path in sorted((home / top).rglob("*"))
        if path.is_file() and not path.name.endswith(".lock")
    }
    enabled, shown = dice.choice(_TIMERS)
    profile = _profile(dice, now)
    coach = dice.choice((None, {"reviews": [], "note": "zażółć"}))
    with (
        mock.patch.object(
            _status_timer,
            "_run_systemctl",
            lambda args: enabled if args[0] == "is-enabled" else shown,
        ),
        mock.patch.object(_escape, "_today_iso", lambda: now.date().isoformat()),
        mock.patch.object(_snapshot_lock, "find_tutor", return_value="t"),
    ):
        full = gather_full(now=now, key_file=used)
        answer = (
            build_snapshot(
                full, progress=full.progress, profile=profile, coach=coach, now=now
            )
            if whole
            else status_section(full)
        )
    asked: dict[str, object] = {
        "files": files,
        "now": row["now"],
        "signed": row["signed"],
        "timer": [enabled, shown],
        "text": json.dumps(answer).replace(str(home), "<home>"),
    }
    if whole:
        asked["coach"] = coach
        asked["profile"] = None if profile is None else vars(profile)
    return asked
