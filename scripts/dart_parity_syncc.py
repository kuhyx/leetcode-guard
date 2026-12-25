#!/usr/bin/env python3
"""Write what the Python snapshot, error and repair modules answer.

The part of ``dart_parity.py`` for the Dart port's tests of them; that script
runs this one. No network: every request is a stand-in.
"""

from __future__ import annotations

from datetime import UTC, datetime
import json
import logging
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
from typing import TYPE_CHECKING

from dart_parity_study import write_golden
import requests

from leetcode_guard import (
    _curriculum,
    _phone_errors,
    _push_trigger,
    _review_clear_repair,
    _snapshot_dedup,
    _snapshot_local,
    _snapshot_rtdb,
    _tutor_signed,
)
from leetcode_guard._ledger import CHARGE, LedgerEntry
from leetcode_guard._ledger_io import Ledger, append
from leetcode_guard.tests._tutor_fixtures import ALGO, due_row, review_row

if TYPE_CHECKING:
    from collections.abc import Callable


def _put_answering(
    status: int, reply: str, seen: dict[str, object]
) -> Callable[..., object]:
    """A `requests.put` that notes what was sent and answers `status`."""

    def put(url: str, **options: object) -> object:
        seen.update(url=url, body=json.dumps(options["json"]))
        return SimpleNamespace(ok=status < 400, status_code=status, text=reply)

    return put


def snapshot_rtdb() -> list[dict[str, object]]:
    """What one silent write sends and what it says of the reply."""
    rows: list[dict[str, object]] = []
    seen: dict[str, object] = {}
    real = requests.put
    cases = [
        ("", "a/b", "text", 204, ""),
        ("//", "leetcode-guard/status", 'é "\\ \n\x7f \U0001f600', 200, "x"),
        ("/", "a", "", 401, '  {"error": "denied"}\n'),
        ("", "a", "t", 500, ""),
    ]
    for slashes, path, text, status, reply in cases:
        requests.put = _put_answering(status, reply, seen)
        store = _snapshot_rtdb.SilentStore(
            "https://db.example" + slashes,
            lambda: "tok",
            5.0,
            reader=SimpleNamespace(),
        )
        error = None
        try:
            store.put_file_text(path, text, message="ignored")
        except _snapshot_rtdb.FirebaseSyncError as failure:
            logging.getLogger(__name__).warning("expected: %s", failure)
            error = str(failure)
        rows.append(
            {
                "slashes": slashes,
                "path": path,
                "text": text,
                "status": status,
                "reply": reply,
                "error": error,
                **seen,
            }
        )
    requests.put = real
    return rows


def snapshot_files(folder: Path) -> list[dict[str, object]]:
    """Hashes, the bytes written and what is read back of the push state."""
    rows: list[dict[str, object]] = []
    local = folder / "snapshot.json"
    for snapshot in [
        {},
        {"generated_at": "now"},
        {"b": 1, "a": [1.5, 2.0, 1e-7, None, True], "generated_at": "x"},
        {"é": "ź \U0001f600 \x7f", "nest": {"z": {}, "a": []}},
    ]:
        _snapshot_local.write_local_snapshot(snapshot, local)
        rows.append(
            {
                "snapshot": snapshot,
                "hash": _snapshot_dedup.content_hash(snapshot),
                "local": local.read_text(encoding="utf-8"),
            }
        )
    state = folder / "state.json"
    for text in [
        None,
        "",
        "{",
        "[1]",
        "{}",
        '{"hash": 1, "target": "t"}',
        '{"hash": "h"}',
        '{"hash": "h", "target": "other"}',
        '{"hash": "h", "target": "t"}',
    ]:
        state.unlink(missing_ok=True)
        if text is not None:
            state.write_text(text, encoding="utf-8")
        read = _snapshot_dedup.read_pushed_hash(target="t", path=state)
        rows.append({"state": text, "read": read})
    _snapshot_dedup.write_pushed_hash("abc", target="né", path=state)
    rows.append({"written": state.read_text(encoding="utf-8")})
    return rows


def push_trigger() -> list[dict[str, object]]:
    """The command with and without ``systemd-run``."""
    rows: list[dict[str, object]] = []
    real = _push_trigger.shutil.which
    for runner in (None, "/usr/bin/systemd-run"):
        _push_trigger.shutil.which = lambda _name, found=runner: found
        command = _push_trigger.push_command()
        # Dart runs itself instead of ``python -m leetcode_guard``.
        start = command.index(sys.executable)
        command[start : start + 3] = ["guard"]
        rows.append({"runner": runner, "command": command})
    _push_trigger.shutil.which = real
    return rows


def _item(message: object, last: object, count: object = 2) -> dict[str, object]:
    return {
        "message": message,
        "first_seen": "2026-12-20T00:00:00Z",
        "last_seen": last,
        "count": count,
    }


def phone_errors(folder: Path) -> list[dict[str, object]]:
    """Parsed leaves, the mirror's bytes, the status lines and broken mirrors."""
    rows: list[dict[str, object]] = []
    path = folder / "phone_errors.json"
    now = datetime(2026, 12, 25, 12, tzinfo=UTC)
    day = "2026-12-24T10:30:00Z"
    messages = [
        "get https://x.example/a?auth=s3 failed",
        "HTTP://a.b\x1crest and ?q=1\xa0tail",
        "KEY=abc token= auth=x,y monkey=banana ékey=v _key=v -key=v",
        "zażółć \U0001f600 1st://no ftp+x.y://z\ufeffw",
    ]
    cases: list[object] = [
        None,
        [],
        {},
        {"d": 1, "e": "{", "f": "[1]", "g": {"errors": {}}, "h": None},
        {
            "device-é-123456789": json.dumps(
                {"errors": [_item(m, day) for m in messages]}
            )
        },
        {"d": {"errors": [1, {}, _item(1, day), _item("m", day, 1.0)]}},
        {"d": {"errors": [_item("m", day, "1"), _item("m", day, None)]}},
        {"d": {"errors": [_item("t", day, True), _item("f", day, False)]}},
        {"d": {"errors": [_item("m", None), _item("m", 5), _item("m", 1.5)]}},
        {"d": {"errors": [_item("m", True), _item("m", "yesterday")]}},
        {"d": {"errors": [{"message": "bare", "count": 1}]}},
        {
            "d": {
                "errors": [
                    _item("old", "2026-12-18T11:59:59+00:00"),
                    _item("edge", "2026-12-18T12:00:00+00:00"),
                    _item("tie-a", day),
                    _item("new", "2026-12-25 11:00:00.123456789+02:30"),
                    _item("tie-b", "2026-12-24T11:30:00+01:00"),
                    _item("basic", "20261223T0800-0500"),
                    _item("hour", "2026-12-22T08+01"),
                ]
            },
            "e": {"errors": [_item("future", "2027-01-01T00:00:00,5Z")]},
        },
    ]
    for raw in cases:
        errors = _phone_errors.parse_phone_errors(raw)
        _phone_errors.write_mirror(errors, {"é|b", "a|z", "a|a"}, path=path)
        lines = []
        for line in _phone_errors.status_lines(path=path, now=now):
            if line.startswith("  "):
                # Shown in local time; the golden file holds UTC.
                local = datetime.strptime(line[2:18], "%Y-%m-%d %H:%M").astimezone()
                line = f"  {local.astimezone(UTC):%Y-%m-%d %H:%M}{line[18:]}"
            lines.append(line)
        rows.append(
            {
                "raw": raw,
                "mirror": path.read_text(encoding="utf-8"),
                "keys": [error.key for error in errors],
                "lines": lines,
            }
        )
    good = (
        '{"device": "d", "message": "m", "first_seen": "f", '
        '"last_seen": "l", "count": 1}'
    )
    for text in [
        None,
        "",
        "[]",
        "{}",
        '{"errors": []}',
        '{"notified": []}',
        '{"errors": 1, "notified": []}',
        '{"errors": [], "notified": 1}',
        '{"errors": [1], "notified": []}',
        '{"errors": [{"device": "d"}], "notified": []}',
        f'{{"errors": [{good[:-1]}, "x": 1}}], "notified": []}}',
        f'{{"errors": [{good}], "notified": [1, true, null, "a"]}}',
    ]:
        path.unlink(missing_ok=True)
        if text is not None:
            path.write_text(text, encoding="utf-8")
        errors, notified = _phone_errors.read_mirror(path)
        rows.append({"file": text, "errors": len(errors), "notified": sorted(notified)})
    return rows


def review_clear(folder: Path) -> list[dict[str, object]]:
    """The repair on signed tutor files; no time near a local midnight."""
    key = folder / "hmac.key"
    key.write_bytes(b"golden-key\n")
    day = datetime(2026, 11, 24, tzinfo=UTC).date()
    then = datetime(2026, 11, 24, 12, 0, tzinfo=UTC)
    later = datetime(2026, 11, 26, 12, 0, tzinfo=UTC)
    far = int(datetime(2026, 12, 3, tzinfo=UTC).timestamp() * 1000)
    near = int(then.timestamp() * 1000)
    units = [
        {"id": "a", "tags": ["x"], "tutor": {"subject": ALGO, "modules": ["a", "b"]}},
        {"id": "bare", "tags": ["y"]},
    ]
    curriculum = folder / "curriculum.json"
    curriculum.write_text(json.dumps({"units": units}), encoding="utf-8")
    _curriculum.CURRICULUM_FILE = curriculum
    _tutor_signed.TUTOR_DIR = folder / "tutor"
    _tutor_signed.TUTOR_DIR.mkdir()

    def review(module: str, ended: datetime = then) -> dict[str, object]:
        return review_row(
            f"r{module}", 1, ended=ended, key_file=key, where=(ALGO, module)
        )

    def due(module: str, times: list[int], at: datetime = later) -> dict[str, object]:
        return due_row(module, times, at=at.timestamp(), key_file=key)

    both = [due("a", [far, far + 1]), due("b", [far])]
    good = {"charge": True, "unit": "a", "ledger": [review("a")], "due": both}
    cases: list[dict[str, object]] = [
        {},
        {"charge": False},
        {"unit": "bare"},
        {"unit": "zz"},
        {"ledger": []},
        {"ledger": None},
        {"ledger": [review("c")]},
        {"ledger": [review("b", later)]},
        {"due": None},
        {"due": [both[0]]},
        {"due": [both[0], due("b", [near])]},
        {"due": [both[0], due("b", [far], then)]},
        {"due": [*both, due("b", [near], then)]},
        {"due": [*both, {**both[1], "hmac": "0" * 64}]},
        {"due": [due("a", []), due("b", [])]},
    ]
    rows: list[dict[str, object]] = []
    for change in cases:
        case = {**good, **change}
        texts: dict[str, str | None] = {}
        for name, part in (("ledger.json", "ledger"), ("review_due.json", "due")):
            path = _tutor_signed.TUTOR_DIR / name
            path.unlink(missing_ok=True)
            texts[name] = None
            if case[part] is not None:
                texts[name] = json.dumps({"version": 1, "entries": case[part]})
                path.write_text(str(texts[name]), encoding="utf-8")
        ledger = Ledger()
        if case["charge"]:
            charge = LedgerEntry(
                entry_id=f"charge:{day.isoformat()}",
                kind=CHARGE,
                day=day.isoformat(),
                created_at=later.isoformat(),
                amount=2,
                detail={},
            )
            append(ledger, [charge])
        answers = []
        for _ in range(2):
            result = _review_clear_repair.repair_review_clear(
                ledger,
                day=day,
                unit=str(case["unit"]),
                now=later,
                key_file=key,
            )
            answers.append(result.value)
        entry = ledger.entries.get(f"review-clear:{day.isoformat()}:{case['unit']}")
        rows.append(
            {
                "charge": case["charge"],
                "unit": case["unit"],
                "curriculum": units,
                "files": texts,
                "answers": answers,
                "entry": None
                if entry is None
                else [entry.entry_id, entry.day, entry.amount, entry.detail],
            }
        )
    return rows


def main() -> int:
    """Write the golden files."""
    logging.disable(logging.CRITICAL)
    with tempfile.TemporaryDirectory() as temp:
        write_golden("snapshot_rtdb", snapshot_rtdb())
        write_golden("snapshot_files", snapshot_files(Path(temp)))
        write_golden("push_trigger", push_trigger())
        write_golden("phone_errors", phone_errors(Path(temp)))
        write_golden("review_clear_repair", review_clear(Path(temp)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
