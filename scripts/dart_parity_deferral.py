#!/usr/bin/env python3
"""Write when the Python guard skips a run, for the Dart port's tests.

``dart_parity.py`` runs this script with the others. Every time is local, so
the rows hold local times and the Dart test makes the same ones.
"""

from __future__ import annotations

from datetime import datetime
import json
from pathlib import Path
import sys
import tempfile
from unittest import mock

from dart_parity_study import write_golden
from gatelock import log_integrity
from gatelock.log_integrity import compute_entry_hmac

from leetcode_guard import _morning_session, _night_lockdown

NOW = datetime(2026, 12, 24, 9, 30).astimezone()
SIGNED: list[dict[str, object]] = [
    {"date": "2026-12-24", "outcome": "kept", "exempt_until": until}
    for until in (
        "2026-12-24T23:15:00+01:00",
        "2026-12-25T10:00:00.250000+00:00",
        "2026-12-24T01:00:00+01:00",
        "2026-12-25T10:00:00",
        "soon",
        None,
    )
]
SIGNED += [
    {"date": "2026-12-23", "outcome": "kept", "exempt_until": "2026-12-25T10:00+01:00"},
    {"date": "2026-12-24", "exempt_until": "2026-12-25T10:00+01:00"},
]


def morning() -> list[dict[str, object]]:
    """The reason for each morning file."""
    rows: list[dict[str, object]] = []
    with tempfile.TemporaryDirectory() as folder:
        key, path = Path(folder) / "key", Path(folder) / "morning.json"
        key.write_text("secret", encoding="utf-8")
        with (
            mock.patch.object(log_integrity, "DEFAULT_HMAC_KEY_FILE", key),
            mock.patch.object(_morning_session, "MORNING_SESSION_FILE", path),
        ):
            texts = [
                json.dumps(one | {"hmac": compute_entry_hmac(one, key_file=key)})
                for one in SIGNED
            ]
            for text in [*texts, json.dumps(SIGNED[0]), "[]", "{", ""]:
                path.write_text(text, encoding="utf-8")
                why = _morning_session.defer_for_morning_session(NOW)
                rows.append({"file": text, "why": why})
    return rows


def night() -> list[dict[str, object]]:
    """The reason for each lockdown stamp, by the local time it stands for."""
    rows: list[dict[str, object]] = []
    now = datetime(2026, 12, 24, 22, 0).astimezone()
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "stamp"
        with mock.patch.object(_night_lockdown, "NIGHT_LOCKDOWN_STAMP", path):
            for day, hour, minute in (
                (24, 21, 5),
                (24, 12, 0),
                (24, 11, 59),
                (24, 22, 0),
                (24, 22, 1),
                (23, 21, 0),
            ):
                locked = datetime(2026, 12, day, hour, minute).astimezone()
                path.write_text(f"{int(locked.timestamp())}\n", encoding="ascii")
                why = _night_lockdown.defer_for_evening_lockdown(now)
                rows.append({"locked": [day, hour, minute], "why": why})
    return rows


def main() -> int:
    """Write the golden files of the skipped runs."""
    write_golden("deferral_morning", morning())
    write_golden("deferral_night", night())
    return 0


if __name__ == "__main__":
    sys.exit(main())
