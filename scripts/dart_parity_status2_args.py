"""Golden rows of the command line: the real ``main`` with its commands faked."""

from __future__ import annotations

import contextlib
import io
import logging
import os
import shlex
from unittest import mock

from leetcode_guard import _cli, _cli_args, _errors

_COMMANDS = (
    "cmd_probe",
    "cmd_status",
    "cmd_check",
    "cmd_login",
    "cmd_sync",
    "cmd_cache_statements",
    "cmd_backfill_difficulty",
    "cmd_push_snapshot",
    "cmd_flagged",
    "cmd_repair_review_clear",
    "cmd_tomorrow",
    "cmd_postmortem_dry_run",
    "cmd_lock",
)

_logger = logging.getLogger(__name__)

_LINES = """
--probe
--status
--status --by 31.12.2026 --price 5 --goal Easy=8 --goal=Hard=2
--status --by=01.01.2027 --by 02.02.2027 --price=-3 --price +7
--status --price ' 1_000 ' --goal ''
--check --probe
--login --sync
--sync --cache-statements
--cache-statements --backfill-difficulty
--backfill-difficulty
--backfill-difficulty --max-fetch 3 --push-snapshot
--push-snapshot --flagged
--flagged
--flagged --json
--repair-review-clear --tomorrow
--tomorrow --postmortem-dry-run x
--postmortem-dry-run two-sum
--postmortem-dry-run=
--postmortem-dry-run ''
--verbose
--production
--production --evening
--evening
--json
--json --evening
--evening --json --production
-h
--help
--he
-hx
-hh
-hx y
-h-x
-h=
-h=1
--help=
--probe -h --bogus
--bogus -h
--price x -h
-h --price x
--price
--price x
--price 1__0
--price=
--price "it's"
--price "a\\"b'c"
--max-fetch 2.5
--by
--by --status
--by -x
--by -5
--by '- x'
--by -.5x
--goal
--prob
--prod --eve
--p
-h --p
--p -h
--by --p
--bogus --p
--price x --p
--p=1
--pr=1
--s
--st
--c
--probe=1
--status=
--json=x
--bogus
--bogus=1 word
word
- -x
-x --evening
--status -- --by
--
--by -- x
--by x --
--probe --by 'a b'
---
"""


def _record(calls: list[object], name: str) -> object:
    def run(*args: object, **kwargs: object) -> int:
        calls.append([name, list(args), kwargs])
        return 7

    return run


def args_rows() -> list[dict[str, object]]:
    """One row per command line: what ran, what was printed, the exit code."""
    rows: list[dict[str, object]] = []
    for line in ["", *_LINES.strip().splitlines()]:
        argv = shlex.split(line)
        calls: list[object] = []
        out, err = io.StringIO(), io.StringIO()
        fakes = {name: _record(calls, name) for name in _COMMANDS[:-1]}
        try:
            with (
                mock.patch.dict(os.environ, {"COLUMNS": "80", "NO_COLOR": "1"}),
                mock.patch.multiple(_cli_args, **fakes),
                mock.patch.object(_cli, "cmd_lock", _record(calls, "cmd_lock")),
                mock.patch.object(_cli, "configure_logging"),
                mock.patch.object(_errors, "install"),
                contextlib.redirect_stdout(out),
                contextlib.redirect_stderr(err),
            ):
                code = _cli.main(argv)
        except SystemExit as stop:
            _logger.warning("%s ends the program: %s", argv, stop)
            code = int(stop.code or 0)
        rows.append(
            {
                "argv": argv,
                "calls": calls,
                "out": out.getvalue(),
                "err": err.getvalue(),
                "code": code,
            }
        )
    return rows
