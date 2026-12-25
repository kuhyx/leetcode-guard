#!/usr/bin/env python3
"""Write what the real MCP server answers over stdio, for Dart tests.

It runs itself once more with ``HOME`` in a temporary folder, so that every
default path of the guard is under it. The server needs ``mcp`` 2.4.1, so it
runs in the MCP venv, with the clock, the key and the plan files fixed.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import pwd
import random
import shutil
import site
import subprocess
import sys
import tempfile
from unittest import mock

_MARK = "LG_STATUS2_MCP_HOME"
# Not ``Path.home()``: the run below has a temporary ``HOME``.
_VENV = Path(pwd.getpwuid(os.getuid()).pw_dir) / ".venvs/leetcode-guard-mcp/bin/python"
_ROOT = Path(__file__).resolve().parent.parent
_EACH = 7

_SERVER = """
from datetime import UTC, datetime
from functools import partial
from pathlib import Path
import sys

from gatelock import log_integrity

from leetcode_guard import (
    _attempt_report,
    _curriculum,
    _delayed_checks,
    _mcp,
)

home, used = Path(sys.argv[1]), Path(sys.argv[2])
now = datetime.fromtimestamp(int(sys.argv[3]) / 1000, UTC)
log_integrity.DEFAULT_HMAC_KEY_FILE = used
_curriculum.CURRICULUM_FILE = home / "plan/curriculum.json"
_delayed_checks.DELAYED_CHECKS_FILE = home / "plan/checks.json"
_mcp.gather_status = partial(_mcp.gather_status, now=now, key_file=used)
_attempt_report.load_report = partial(_attempt_report.load_report, now=now)
_mcp.main()
"""


def _request(number: object, method: str, params: object = None) -> str:
    message: dict[str, object] = {"jsonrpc": "2.0", "id": number, "method": method}
    if params is not None:
        message["params"] = params
    return json.dumps(message)


def _call(number: object, name: str, arguments: object = None) -> str:
    params: dict[str, object] = {"name": name}
    if arguments is not None:
        params["arguments"] = arguments
    return _request(number, "tools/call", params)


def _hello(version: str = "2025-06-18") -> str:
    client = {"name": "t", "version": "1"}
    return _request(
        0,
        "initialize",
        {"protocolVersion": version, "capabilities": {}, "clientInfo": client},
    )


_INITIALIZED = '{"jsonrpc":"2.0","method":"notifications/initialized"}'

# A line that gets no reply.
Line = tuple[str, bool]


def _said(*lines: str) -> list[Line]:
    return [(line, True) for line in lines]


def _silent(*lines: str) -> list[Line]:
    return [(line, False) for line in lines]


def _protocol() -> list[list[Line]]:
    """The envelope and the methods, none of which reads the home."""
    early = [
        _request(1, "ping"),
        _request("a", "tools/list"),
        _call(2, "get_credits"),
        _request(3, "resources/list"),
        _request(4, "foo/bar"),
        _request(5, "server/discover"),
        _request(6, "tools/call"),
        _request(7, "initialize", {"protocolVersion": "2025-06-18"}),
        _request(8, "tools/list"),
    ]
    envelope = [
        '{"jsonrpc":"2.0","id":null,"method":"ping"}',
        '{"jsonrpc":"2.0","id":1.5,"method":"ping"}',
        '{"jsonrpc":"2.0","id":true,"method":"ping"}',
        '{"jsonrpc":"2.0","id":[1],"method":"ping"}',
        '{"id":1,"method":"ping"}',
        '{"jsonrpc":"1.0","id":1,"method":"ping"}',
        '{"jsonrpc":"2.0","method":5,"id":1}',
        _request(1, "ping", []),
        _request(1, "ping", 5),
        '{"jsonrpc":"2.0","id":1,"method":"ping","params":null,"extra":1}',
        '{"jsonrpc":"2.0","id":1,"id":2,"method":"ping"}',
        _request(9223372036854775807, "ping"),
        _request("ż\u2028\x7f\x01", "ping"),
        '{"jsonrpc":"2.0","id":1,"method":"ping","params":{"a":"\\ud800"}}',
        '{"jsonrpc":"2.0","id":1,"method":"ping","params":{"\\udc00":1}}',
        _request(1, "ping", {"_meta": 5}),
        _request(1, "ping", {"_meta": None}),
        _request(1, "ping", {"_meta": {"progressToken": 1}}),
        _request(1, "foo", {"_meta": 5}),
        _request(1, "notifications/x"),
    ]
    quiet = [
        "not json",
        "",
        "   ",
        "[]",
        '[{"jsonrpc":"2.0","id":1,"method":"ping"}]',
        "5",
        '"x"',
        "null",
        "{}",
        '{"jsonrpc":"2.0","id":1}',
        '{"jsonrpc":"2.0","id":9,"result":{}}',
        '{"jsonrpc":"2.0","method":"ping"}',
        '{"jsonrpc":"1.0","method":7}',
        '{"jsonrpc":"2.0","method":"notifications/cancelled"}',
        '{"jsonrpc":"2.0","method":"notifications/x","id":null}',
        '{"jsonrpc":"2.0","method":"\\ud800"}',
        '\ufeff{"jsonrpc":"2.0","id":3,"method":"ping"}',
    ]
    methods = [
        _request(1, "tools/list"),
        _request(1, "tools/list", {"cursor": "x"}),
        _request(1, "tools/list", {"cursor": 5}),
        _request(1, "resources/list"),
        _request(1, "prompts/list", {}),
        _request(1, "resources/templates/list"),
        _request(1, "resources/read", {"uri": "file:///ż"}),
        _request(1, "resources/read"),
        _request(1, "prompts/get", {"name": "x"}),
        _request(1, "prompts/get", {}),
        _request(1, "logging/setLevel", {"level": "info"}),
        _request(1, "resources/subscribe", {"uri": "a:b"}),
        _request(1, "initialize"),
        _call(1, "nope", {}),
        _call(1, "ż"),
        _request(1, "tools/call"),
        _request(1, "tools/call", {}),
        _request(1, "tools/call", {"name": 5}),
        _request(1, "tools/call", {"name": None}),
        _call(1, "get_credits", "x"),
        _call(1, "get_suggested_problems", [1]),
    ]
    refused: list[object] = [None, [], {}, [1], "null", " null ", "[1]", "{}", "[NaN]"]
    refused += [3.5, 1e300, 9.3e18, -1e19, "3.", "1e3", "true", "0x1", "3.5", ""]
    refused += ["Infinity", "NaN", "-_1", "1__0", "_1", "1_", "+ 3", "--3", "abc"]
    refused += ["\x1c3", "\ufeff3", "\u0663", "[", '"x"', "1" * 4301, "1" * 5000]
    methods += [_call(1, "get_suggested_problems", {"limit": v}) for v in refused]
    methods += [
        '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":'
        '{"name":"get_suggested_problems","arguments":{"limit":1e400}}}'
    ]
    sessions = [
        _said(*early),
        _silent(_INITIALIZED) + _said(_request(1, "tools/list")),
        _silent('{"jsonrpc":"2.0","method":"notifications/initialized","id":1.5}')
        + _said(_request(1, "resources/list")),
        _said(_hello()) + _silent(_INITIALIZED) + _said(*envelope),
        _silent(*quiet) + _said(_request(1, "ping")),
        _said(_hello()) + _silent(_INITIALIZED) + _said(*methods),
    ]
    versions = ["2024-11-05", "2025-03-26", "2025-11-25", "2026-07-28", "1"]
    # Initialized by the request alone, without the notification.
    sessions += [_said(_hello(v), _request(1, "prompts/list")) for v in versions]
    return sessions


def _tools() -> list[Line]:
    """Every tool, and the limits a client may send."""
    limits: list[object] = [1, 3, -1, -3, -100, 0, 100, True, False, 2.0]
    limits += ["2", " 3.000 ", "\u00a02\t", "007", "1_000.0", "-0", "-3.0", "+4"]
    limits += [999999999999, "9" * 30, "-" + "9" * 30, "1" * 4300]
    calls = [
        _call("status", "get_status"),
        _call(2, "get_credits", {"extra": 1}),
        _call(3, "explain_lock", {}),
        _call(4, "get_flagged"),
        _call(5, "get_suggested_problems"),
        _call(6, "get_suggested_problems", {"other": 1}),
    ]
    calls += [_call(7, "get_suggested_problems", {"limit": v}) for v in limits]
    return _said(_hello()) + _silent(_INITIALIZED) + _said(*calls)


def _serve(home: Path, used: Path, now: int, lines: list[Line]) -> list[str]:
    """Send ``lines`` one by one, waiting for each reply that is due."""
    with subprocess.Popen(
        [str(_VENV), "-c", _SERVER, str(home), str(used), str(now)],
        env=os.environ | {"PYTHONPATH": str(_ROOT)},
        cwd=home,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    ) as server:
        assert server.stdin is not None
        assert server.stdout is not None
        replies = []
        for line, answered in lines:
            server.stdin.write(line.encode() + b"\n")
            server.stdin.flush()
            if answered:
                replies.append(server.stdout.readline())
        server.stdin.close()
        replies += server.stdout.readlines()
    if server.returncode != 0 or not all(replies):
        msg = f"the MCP server failed with {server.returncode}"
        raise RuntimeError(msg)
    return [
        reply.decode().removesuffix("\n").replace(str(home), "<home>")
        for reply in replies
    ]


def _solves(dice: random.Random, home: Path, used: Path) -> None:
    """Add attempt records and coach reviews for some of the ledger's solves."""
    from leetcode_guard._attempts import credits_of
    from leetcode_guard._constants import LEDGER_FILE
    from leetcode_guard._ledger_io import load_ledger

    records = {}
    reviews = home / ".local/share/leetcode-coach/sessions"
    for credit in credits_of(load_ledger(LEDGER_FILE, key_file=used)):
        kind = dice.choice(("none", "slow", "slow", "fast", "reviewed"))
        if kind == "none":
            continue
        minutes = 4 if kind == "fast" else 30
        start = credit.accepted_at - minutes * 60
        records[f"2026-12-20|{credit.slug}"] = {
            "day": "2026-12-20",
            "slug": credit.slug,
            "beats": [[start + 60 * i, "description"] for i in range(minutes)],
            "submissions": {},
            "theory_at_solve": "taught",
        }
        if kind == "reviewed":
            reviews.mkdir(parents=True, exist_ok=True)
            event = {"event": "review", "cause": "debugging"}
            path = reviews / f"2026-12-20-{credit.slug}.jsonl"
            path.write_text(json.dumps(event) + "\n", encoding="utf-8")
    path = home / ".local/share/leetcode_guard/attempts.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps({"version": 1, "records": records}), encoding="utf-8")


def _home_rows(home: Path) -> list[dict[str, object]]:
    """Homes with a delayed check on the list, and homes without."""
    import dart_parity_snapshot as snapshot
    from dart_parity_status2_home import _guard_at, _timed

    rows: list[dict[str, object]] = []
    held = {True: 0, False: 0}
    for seed in range(420):
        if min(held.values()) >= _EACH:
            break
        shutil.rmtree(home / ".local", ignore_errors=True)
        with mock.patch.object(snapshot, "entry", _timed(snapshot.entry)):
            case = snapshot._case(random.Random(seed), home)
        delayed = '"delayed_check": true' in str(case["json"])
        if held[delayed] >= _EACH or '"suggestions": []' in str(case["json"]):
            continue
        held[delayed] += 1
        used = home / ("key" if case["signed"] else "no-key")
        with _guard_at(home, used):
            _solves(random.Random(seed + 2), home, used)
        files = {
            str(path.relative_to(home)): path.read_text("utf-8")
            for top in (".local", ".config", "plan")
            for path in sorted((home / top).rglob("*"))
            if path.is_file() and not path.name.endswith(".lock")
        }
        lines = _tools()
        rows.append(
            {
                "files": files,
                "now": case["now"],
                "signed": case["signed"],
                "in": [line for line, _ in lines],
                "out": _serve(home, used, int(str(case["now"])), lines),
            }
        )
    return rows


def _protocol_rows(home: Path) -> list[dict[str, object]]:
    """Each session against an empty home."""
    for name in (".local", ".config", "plan"):
        shutil.rmtree(home / name, ignore_errors=True)
    now = 1_798_200_000_000
    return [
        {
            "files": {},
            "now": now,
            "signed": False,
            "in": [line for line, _ in lines],
            "out": _serve(home, home / "no-key", now, lines),
        }
        for lines in _protocol()
    ]


def main() -> int:
    """Start the run under a temporary home, or be that run."""
    from dart_parity_study import write_golden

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
    write_golden("status2_mcp_protocol", _protocol_rows(home))
    write_golden("status2_mcp_tools", _home_rows(home))
    return 0


if __name__ == "__main__":
    sys.exit(main())
