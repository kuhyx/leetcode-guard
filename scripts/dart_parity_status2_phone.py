#!/usr/bin/env python3
"""Write what the phone-error step answers, for Dart tests.

No network and no notification: the fetch is a given value and ``notify``
only records. The rows run in order against one mirror.
"""

from __future__ import annotations

import json
import logging
from pathlib import Path
import sys
import tempfile

from dart_parity_study import write_golden

from leetcode_guard import _phone_errors_sync as sync

_LONG = "\U0001f642device-abcdefgh"


def _leaf(*errors: object) -> str:
    return json.dumps({"errors": list(errors)})


def _error(message: str, count: object, first: str = "2026-12-24T10:00:00Z") -> object:
    return {
        "message": message,
        "count": count,
        "first_seen": first,
        "last_seen": "2026-12-25T09:00:00Z",
    }


def _raws() -> list[object]:
    one = _error("no route https://x.invalid/a?auth=abc token=zz ż", 1)
    return [
        None,
        {},
        {"phone-one": _leaf(one)},
        {"phone-one": _leaf(one)},
        {"phone-one": _leaf(_error("again", 7), one), _LONG: _leaf(one)},
        {_LONG: _leaf(_error("flag", True), _error("off", False, "other"))},
        {"phone-one": _leaf(one)},
        {"phone-one": _leaf(one, one)},
        {"a": "not json", "b": _leaf("junk", _error("x", 1.5))},
        {"a": {"errors": [_error("", 0, "")]}},
        "not a map",
        {"a": _leaf(one, _error("same key", 2))},
    ]


def _rows(home: Path) -> list[dict[str, object]]:
    path = home / "share" / "phone_errors.json"
    blocked = home / "blocked"
    blocked.mkdir()
    rows: list[dict[str, object]] = []
    plan = [(raw, False) for raw in _raws()]
    plan.insert(3, ({"b": _leaf(_error("lost", 1))}, True))
    for raw, unwritable in plan:
        told: list[list[str]] = []

        def notify(title: str, body: str, told: list[list[str]] = told) -> bool:
            told.append([title, body])
            return len(told) % 2 == 0

        line = sync.sync_phone_errors(
            lambda raw=raw: raw,
            notify=notify,
            path=blocked if unwritable else path,
        )
        rows.append(
            {
                "raw": json.dumps(raw),
                "unwritable": unwritable,
                "line": line,
                "told": told,
                "mirror": path.read_text(encoding="utf-8") if path.exists() else None,
            }
        )
    return rows


def main() -> int:
    """Write the golden file of the phone-error step."""
    logging.disable(logging.CRITICAL)
    with tempfile.TemporaryDirectory() as folder:
        write_golden("status2_phone", _rows(Path(folder)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
