#!/usr/bin/env python3
"""Write what the status snapshot says of many homes, for Dart tests.

``dart_parity.py`` runs this script with the others. It runs itself once more
with ``HOME`` in a temporary folder, so that every default path of the guard is
under it.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import UTC, datetime
import json
import os
from pathlib import Path
import random
import shutil
import site
import subprocess
import sys
import tempfile
from unittest import mock

from dart_parity_pool2 import FILES, entry
from dart_parity_pool2b import ORDER_FILES, listing
from dart_parity_study import write_golden
from gatelock import log_integrity
from gatelock.log_integrity import compute_entry_hmac

from leetcode_guard import _curriculum, _delayed_checks
from leetcode_guard._ledger import CHARGE, CREDIT, SEEN, LedgerEntry, sign
from leetcode_guard._ledger_io import Ledger, load_ledger, save_ledger
from leetcode_guard._phase_file import write_phase
from leetcode_guard._phase_inputs import gather_phase
from leetcode_guard._pool_cache import CachedPool, write_cache
from leetcode_guard._problem import parse_problem
from leetcode_guard._status import gather_status
from leetcode_guard._status_format import format_status, snapshot_dict
from leetcode_guard._status_unit import unit_dict

_MARK = "LG_SNAPSHOT_HOME"
_DATA = ".local/share/leetcode_guard"
_COOKIES = ".config/leetcode_guard/cookies.json"
# Noon UTC, so that the day is the same in UTC and in Warsaw.
_DAYS = [(8, 1), (12, 21), (12, 22), (12, 24), (12, 26), (12, 27)]
_RATES = [50.0, 62.25, 62.75, 0.25, 99.95, 100.0, 33.333333, 47.05]
_SLUGS = ["two-sum", "k", "a", "h", "rev", "climb", "b", "merge", "word", "z"]
_TAGS = ["array", "string", "dp", "T"]


def _ledger(dice: random.Random, home: Path, key: Path, day: str) -> None:
    """Write a ledger of credits, charges, forged and unreadable rows."""
    ledger = Ledger()
    for number in range(dice.choice((0, 2, 5, 40, 250))):
        kind = dice.choice((CREDIT, CREDIT, CREDIT, CHARGE, SEEN))
        slug = None if kind == CHARGE else dice.choice(_SLUGS)
        one = replace(entry(f"e{number}", slug, "1", kind), amount=1)
        if kind == CREDIT and dice.random() < 0.8:
            one = replace(one, detail=one.detail | {"source": "leetcode"})
        if kind == CHARGE:
            when = dice.choice(("2026-12-18", "2026-12-23", "2026-12-24"))
            one = replace(one, day=when, amount=dice.choice((1, 2, 3)))
        how = dice.random()
        if how < 0.85:
            one = sign(one, key_file=key)
        elif how < 0.9:
            one = replace(sign(one, key_file=key), amount=9)
        ledger.entries[one.entry_id] = one
    if dice.random() < 0.15:
        one = LedgerEntry(f"charge:{day}", CHARGE, day, f"{day}T08:00:00+00:00", 2)
        ledger.entries[one.entry_id] = sign(one, key_file=key)
    path = home / _DATA / "ledger.json"
    save_ledger(path, ledger)
    if dice.random() < 0.15:
        data = json.loads(path.read_text("utf-8"))
        data["entries"] += [7, {"id": "half"}]
        path.write_text(json.dumps(data), encoding="utf-8")


def _difficulty(dice: random.Random, home: Path, key: Path) -> None:
    """Write the signed difficulty rows of some problems."""
    ledger = Ledger()
    for slug in dice.sample(_SLUGS, dice.randrange(len(_SLUGS))):
        detail = {
            "title_slug": slug,
            "difficulty": dice.choice(("Easy", "Medium", "Hard")),
            "source": "pool",
        }
        one = LedgerEntry(
            f"difficulty:{slug}",
            "difficulty",
            "2026-12-01",
            "2026-12-01T08:00:00+00:00",
            0,
            detail=detail,
        )
        ledger.entries[one.entry_id] = sign(one, key_file=key)
    save_ledger(home / _DATA / "difficulty.json", ledger)


def _pool(dice: random.Random, home: Path, key: Path, now: float) -> None:
    """Write the cached problem list, or a broken or no one."""
    kind = dice.choice(("fresh", "fresh", "fresh", "old", "none", "broken"))
    path = home / _DATA / "pool_cache.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    if kind == "broken":
        path.write_text("{", encoding="utf-8")
    if kind in ("none", "broken"):
        return
    rows = [
        [
            slug,
            dice.choice(("Easy", "Easy", "Medium", "Hard")),
            dice.choice(_RATES),
            tag,
        ]
        for slug in dice.sample(_SLUGS, dice.randrange(1, len(_SLUGS)))
        for tag in [dice.choice(_TAGS)]
    ]
    age = 60.0 if kind == "fresh" else 30 * 86400.0
    cached = CachedPool(
        problems=tuple(parse_problem(row) for row in listing(rows)),
        fetched_at=now - age,
        complete=True,
    )
    write_cache(path, cached, key_file=key)


def _modules(dice: random.Random, home: Path, key: Path) -> None:
    """Write the tutor's signed word on which modules are done, or none."""
    if dice.random() < 0.2:
        return
    rows = []
    for module in ("m", "n"):
        detail = {
            "subject": "s",
            "module": module,
            "done": dice.random() < 0.6,
            "at": 1_798_000_000.5,
        }
        row = {"kind": "module_state", "day": "2026-12-20", "detail": detail}
        rows.append(row | {"hmac": compute_entry_hmac(row, key_file=key)})
    path = home / ".local/share/tutor/module_state.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps({"version": 1, "entries": rows}), encoding="utf-8")


def _phase(dice: random.Random, home: Path, key: Path, now: datetime) -> None:
    """Sometimes leave a signed phase, then maybe lose what it was made of."""
    if dice.random() >= 0.5:
        return
    state = gather_phase(
        load_ledger(home / _DATA / "ledger.json", key_file=key), key_file=key
    )
    if state is None:
        return
    write_phase(state, day=now.date(), now=now, key_file=key)
    if dice.random() < 0.6:
        (home / _DATA / "pool_cache.json").unlink()


def _files(dice: random.Random, home: Path) -> None:
    """Write the sign-in, the curriculum, the checks and the tutor's files."""
    chosen = dice.choice((FILES, ORDER_FILES, ORDER_FILES, {}))
    for name, text in chosen.items():
        parts = name.split("/", 1)
        path = (
            home / ".local/share/tutor" / parts[1]
            if parts[0] == "tutor"
            else home / "plan" / name
        )
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
    cookies = dice.choice((None, '{"LEETCODE_SESSION":"s","csrftoken":"c"}', "[]", "{"))
    if cookies is not None:
        path = home / _COOKIES
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(cookies, encoding="utf-8")


def _case(dice: random.Random, home: Path) -> dict[str, object]:
    """Fill the home at random and ask Python about it."""
    for name in (".local", ".config", "plan"):
        shutil.rmtree(home / name, ignore_errors=True)
    key = home / "key"
    key.write_bytes(b"secret")
    month, date = dice.choice(_DAYS)
    now = datetime(2026, month, date, 12, tzinfo=UTC)
    _ledger(dice, home, key, now.date().isoformat())
    _difficulty(dice, home, key)
    _pool(dice, home, key, now.timestamp())
    _files(dice, home)
    _modules(dice, home, key)
    signed = dice.random() < 0.9
    limit = dice.choice((1, 3, 14, 14))
    used = key if signed else home / "no-key"
    with (
        mock.patch.object(log_integrity, "DEFAULT_HMAC_KEY_FILE", used),
        mock.patch.object(
            _curriculum, "CURRICULUM_FILE", home / "plan/curriculum.json"
        ),
        mock.patch.object(
            _delayed_checks, "DELAYED_CHECKS_FILE", home / "plan/checks.json"
        ),
    ):
        _phase(dice, home, key, now)
        files = {
            str(path.relative_to(home)): path.read_text("utf-8")
            for top in (".local", ".config", "plan")
            for path in sorted((home / top).rglob("*"))
            if path.is_file() and not path.name.endswith(".lock")
        }
        snapshot = gather_status(now=now, key_file=used, limit=limit)
    return {
        "files": files,
        "now": int(now.timestamp() * 1000),
        "signed": signed,
        "limit": limit,
        "json": json.dumps(snapshot_dict(snapshot)),
        "text": format_status(snapshot),
        "unit": unit_dict(snapshot.unit),
        "locked": snapshot.verdict.locked,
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
    home = Path(os.environ[_MARK])
    dice = random.Random(20261225)
    write_golden("status_snapshot", [_case(dice, home) for _ in range(70)])
    return 0


if __name__ == "__main__":
    sys.exit(main())
