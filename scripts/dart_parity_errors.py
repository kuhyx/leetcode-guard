# Copyright (c) 2026 Krzysztof Rudnicki
"""Golden rows of group "errors": what Python writes and answers."""

from __future__ import annotations

import contextlib
import datetime as dt
import hashlib
import hmac
import io
import json
from pathlib import Path
import tempfile
import traceback
from unittest import mock

from dart_parity_study import write_golden
from gatelock import error_report

from leetcode_guard import _constants, _errors, _evening, _status_timer

START = 1_798_111_801.000999

# (seconds after START, call, arguments)
STEPS: list[tuple[float, str, dict[str, object]]] = [
    (0, "report", {"kind": "uncaught.python", "error": "boom"}),
    (10, "report", {"kind": "uncaught.python", "error": "boom"}),
    (11, "report", {"kind": "uncaught.thread", "error": "boom"}),
    (29.999, "report", {"kind": "uncaught.python", "error": "boom"}),
    (30.5, "report", {"kind": "uncaught.python", "error": "boom"}),
    (31, "report", {"kind": "k", "error": 'zł 🙂 "q" \\ \n\t\x01\x7f'}),
    (32, "slow", {"operation": "coach.load", "ms": 1500, "wait_id": "a-1"}),
    (33, "slow", {"operation": "x", "ms": 7, "wait_id": "a-2", "route": ""}),
    (
        34,
        "slow",
        {
            "operation": "tk.mainloop",
            "ms": 2000,
            "wait_id": "stall-1",
            "route": "home",
            "cause": {"pcStalledMs": 5, "stack": ["a:1 in b"], "still": True},
        },
    ),
    *[(40 + n / 10, "report", {"kind": "k", "error": f"e{n}"}) for n in range(20)],
    (59, "report", {"kind": "k", "error": "over the cap"}),
    (60, "report", {"kind": "k", "error": "the next minute"}),
    *[
        (61, "slow", {"operation": "s", "ms": n, "wait_id": f"s-{n}"})
        for n in range(31)
    ],
    (122, "slow", {"operation": "s", "ms": 1, "wait_id": "later"}),
]

PATHS = [
    "/home/u/src/leetcode_guard/_cli.py",
    "/x/leetcode_guard/y/leetcode_guard/z.py",
    "/usr/lib/python3/site-packages/gatelock/a.py",
    "/usr/lib/python3/dist-packages/b/c.py",
    "package:leetcode_guard/guard/gate.dart",
    "package:other/src/thing.dart",
    "dart:async/zone.dart",
    "/a/b/c.py",
    "plain.py",
]


def spool_rows(folder: Path, version: str | None, build: int) -> dict[str, object]:
    """Run STEPS on a real reporter and give the lines it wrote."""
    now = [START]
    reporter = error_report.Reporter(
        app=_errors.APP,
        repo=_errors.REPO,
        spool=folder,
        build=build,
        version=version,
        clock=lambda: now[0],
    )
    for after, call, arguments in STEPS:
        now[0] = START + after
        getattr(reporter, call)(**arguments)
    text = (folder / f"{_errors.APP}.jsonl").read_text(encoding="utf-8")
    return {"version": version, "build": build, "text": text}


TIMER_ANSWERS = [
    ("enabled\n", "NextElapseUSecRealtime=Thu 2026-12-24 09:00:00 CET\n"),
    ("disabled\n", "NextElapseUSecRealtime=\n"),
    ("", ""),
    (" static ", "no equals sign"),
    ("enabled", "a= b=c "),
    (None, "NextElapseUSecRealtime=x"),
    ("enabled", None),
    (None, None),
]


def timer_row(enabled: str | None, shown: str | None) -> dict[str, object]:
    """What Python makes of two answers of systemctl."""
    asked: list[list[str]] = []

    def run(args: list[str]) -> str | None:
        asked.append(args)
        return enabled if args[0] == "is-enabled" else shown

    status = _status_timer.gather_timer(run=run)
    return {
        "answers": [enabled, shown],
        "asked": asked,
        "status": [status.enabled, status.next_fire, status.detail],
    }


KEY = b"secret"
NOON = dt.datetime(2026, 12, 24, 12).astimezone()


def signed(row: dict[str, object]) -> dict[str, object]:
    """The row with the signature the lockers give it."""
    text = json.dumps(row, sort_keys=True, separators=(",", ":"))
    return row | {"hmac": hmac.new(KEY, text.encode(), hashlib.sha256).hexdigest()}


def ledgers() -> list[str | None]:
    """Ledger texts, None for no file."""
    paid = {"kind": "charge", "day": "2026-12-24", "detail": {"source": "leetcode"}}
    rows: list[list[object]] = [
        [signed(paid)],
        [
            1,
            "x",
            signed(paid | {"day": "2026-12-23"}),
            signed(paid | {"note": "zł", "cost": 1.5}),
        ],
        [signed(paid | {"day": "2026-12-23"})],
        [signed(paid | {"kind": "credit"})],
        [signed(paid | {"detail": {"source": "outage"}})],
        [signed(paid | {"detail": "leetcode"})],
        [paid],
        [paid | {"hmac": "0" * 64}],
        [paid | {"hmac": 5}],
        [],
    ]
    return [
        *[json.dumps({"entries": each}) for each in rows],
        json.dumps({"entries": {}}),
        json.dumps([signed(paid)]),
        "{broken",
        None,
    ]


def paid_row(text: str | None, key: bytes | None) -> dict[str, object]:
    """What Python answers for one ledger and key."""
    with tempfile.TemporaryDirectory() as folder:
        ledger, key_file = Path(folder) / "ledger.json", Path(folder) / "key"
        if text is not None:
            ledger.write_text(text, encoding="utf-8")
        if key is not None:
            key_file.write_bytes(key)
        paid = _evening.evening_paid(ledger, key_file=key_file, now=NOON)
    return {
        "ledger": text,
        "key": None if key is None else key.decode(),
        "paid": paid,
    }


def exit_row(*, paid: bool, x_server: bool) -> dict[str, object]:
    """Exit codes and words of the preflight and of a held lock."""
    row: dict[str, object] = {"paid": paid, "x": x_server}
    with (
        mock.patch.object(_evening, "evening_paid", return_value=paid),
        mock.patch.object(_evening, "wait_for_x_server", return_value=x_server),
    ):
        for name in ("evening_preflight", "busy_exit"):
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                code = getattr(_evening, name)(Path("unused"))
            row[name] = [code, out.getvalue(), err.getvalue()]
    return row


def main() -> None:
    """Write the goldens."""
    write_golden("error_timer", [timer_row(*pair) for pair in TIMER_ANSWERS])
    keys = (KEY, b" secret\n", b"other", b" \n", None)
    write_golden(
        "error_evening",
        [paid_row(text, KEY) for text in ledgers()]
        + [paid_row(ledgers()[0], key) for key in keys],
    )
    write_golden(
        "error_evening_exits",
        [
            exit_row(paid=paid, x_server=x)
            for paid in (True, False)
            for x in (True, False)
        ],
    )
    write_golden(
        "error_evening_constants",
        [
            {
                "wait": _evening.X_WAIT_SECONDS,
                "noX": _evening.EXIT_NO_X,
                "end": _evening.EXIT_END_EVENING,
                "stop": _evening.STOP_COMMAND,
            }
        ],
    )
    spools = []
    for version, build in ((None, 0), ("", 3), ("1.2.0", 7)):
        with tempfile.TemporaryDirectory() as folder:
            spools.append(spool_rows(Path(folder) / "new", version, build))
    steps = [{"after": a, "call": c, "arguments": args} for a, c, args in STEPS]
    write_golden("error_steps", steps)
    write_golden("error_spool", spools)
    reporter = error_report.Reporter(app=_errors.APP, repo=_errors.REPO)
    write_golden(
        "error_frames",
        [
            {
                "path": path,
                "frame": reporter.frame(
                    traceback.FrameSummary(path, 12, "run", lookup_line=False)
                ),
            }
            for path in PATHS
        ],
    )
    write_golden(
        "exit_codes",
        [
            {
                "ok": _constants.EXIT_OK,
                "locked": _constants.EXIT_LOCKED,
                "unverifiable": _constants.EXIT_UNVERIFIABLE,
                "app": _errors.APP,
                "repo": _errors.REPO,
            }
        ],
    )


if __name__ == "__main__":
    main()
