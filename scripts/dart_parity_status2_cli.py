"""What the printing subcommands say of a home, for Dart tests.

Used by ``dart_parity_status2_home.py``, which has pointed ``HOME`` at a
temporary folder before this is imported. LeetCode is a table of answers.
"""

from __future__ import annotations

from contextlib import ExitStack, redirect_stdout
from datetime import UTC, datetime
import io
import json
import os
import sys
import time
from types import SimpleNamespace
from typing import TYPE_CHECKING
from unittest import mock

from dart_parity_pool2 import entry
from dart_parity_pool2b import listing
from gatelock.log_integrity import compute_entry_hmac

from leetcode_guard import (
    _cli_commands,
    _night_lockdown,
    _status_projection,
    open_cli,
    status_cli,
)
from leetcode_guard._auth import load_cookies
from leetcode_guard._constants import COOKIES_FILE, LEDGER_FILE
from leetcode_guard._ledger import BOOTSTRAP, sign
from leetcode_guard._ledger_io import load_ledger, save_ledger
from leetcode_guard._leetcode import GraphQLResult
from leetcode_guard._settings import load_username

if TYPE_CHECKING:
    from pathlib import Path
    import random

_DATA = ".local/share/leetcode_guard"
_SLUGS = ["two-sum", "k", "a", "h", "rev", "climb", "b", "merge", "word", "z"]
_LEVELS = ("Easy", "Medium", "Hard")
_WRITTEN = ("pool_cache.json", "statements_cache.json", "progress_cache.json")
_DOWN = {"transport_error": "no route"}
_SYNCS = [(True, 12, 3, "pushed 12 records, merged in 3"), (False, 0, 0, "off")]
_ASKED: list[dict[str, object]] = [
    {"by": None, "price": None, "goals": None},
    {"by": "31.01.2027", "price": 3, "goals": ["Easy=150", " Hard = 9"]},
    {"by": None, "price": None, "goals": ["Easy"]},
    {"by": "soon", "price": None, "goals": None},
]


class _AnyDatetime(type):
    def __instancecheck__(cls, one: object) -> bool:
        return isinstance(one, datetime)


def _clock(now: datetime) -> type:
    """``datetime``, at a standstill."""

    class Still(datetime, metaclass=_AnyDatetime):
        @classmethod
        def now(cls, tz: object = None) -> datetime:
            return now if tz else now.replace(tzinfo=None)

    return Still


def _wire(dice: random.Random, at: int) -> dict[str, object]:
    """LeetCode's answers for one home."""
    solves = [
        {"id": str(n), "titleSlug": s, "timestamp": str(at - n * 999), "lang": "c"}
        for n, s in enumerate(dice.sample(_SLUGS, 3), start=1)
    ]
    rows = [[s, dice.choice(_LEVELS), 47.25 + n, "dp"] for n, s in enumerate(_SLUGS)]
    page = {"total": len(rows), "questions": listing(rows)}
    counts = [{"difficulty": n, "count": 900} for n in _LEVELS]
    done = {"submitStatsGlobal": {"acSubmissionNum": counts}}
    solved = {"allQuestionsCount": counts, "matchedUser": done}
    recent = [{"recentAcSubmissionList": rows} for rows in (solves, solves, [], None)]
    answer: dict[str, object] = {
        "recentAcSubmissions": dice.choice(
            [{"data": one} for one in recent] + [_DOWN, {"errors": ["busy"]}]
        ),
        "problemsetQuestionList": dice.choice(
            ({"data": {"problemsetQuestionList": page}}, _DOWN)
        ),
        "query progress": dice.choice(({"data": solved}, _DOWN)),
    }
    broken = dice.random() < 0.5
    for number, slug in enumerate(_SLUGS):
        question = {"titleSlug": slug, "title": slug.upper(), "content": "<p>ż</p>"}
        question |= {"difficulty": "Easy", "status": dice.choice((None, None, "ac"))}
        good = {"data": {"question": question}}
        answer[f"questionContent {slug}"] = _DOWN if broken and number % 2 else good
        answer[f"questionStatus {slug}"] = good
    return answer


def _files(dice: random.Random, home: Path, now: datetime) -> str | None:
    """Write the name, the morning session and the night stamp; give the stamp."""
    if dice.random() < 0.5:
        (home / ".config/leetcode_guard").mkdir(parents=True, exist_ok=True)
        (home / ".config/leetcode_guard/username").write_text("ala\n", "utf-8")
    if dice.random() < 0.5:
        until = f"{now.date()}T{dice.choice((11, 15))}:30:00+00:00"
        kept = {"date": f"{now.date()}", "exempt_until": until, "outcome": "kept"}
        path = home / ".local/state/wake_alarm/morning_session.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(kept | {"hmac": compute_entry_hmac(kept)}), "utf-8")
    stamp = dice.choice((None, "x", f"{now.timestamp():.0f}"))
    if stamp is not None:
        (home / "plan").mkdir(exist_ok=True)
        (home / "plan/stamp").write_text(stamp, "utf-8")
    return stamp


def _seed(dice: random.Random, home: Path) -> None:
    """Give some homes a seeded ledger, so ``--check`` reports a harvest."""
    if dice.random() < 0.4:
        return
    key = home / "key"
    ledger = load_ledger(LEDGER_FILE, key_file=key)
    seeded = entry("bootstrap:2026-08-04", None, "1", BOOTSTRAP)
    ledger.entries["bootstrap"] = sign(seeded, key_file=key)
    save_ledger(LEDGER_FILE, ledger)


def _opened(*, works: bool) -> dict[str, object]:
    """What ``open_cli`` starts, with launchers that only take note."""
    calls: list[list[str]] = []

    def tutor(route: str) -> SimpleNamespace:
        calls.append(["tutor", route])
        return SimpleNamespace(ok=works, reason="no tutor launcher")

    def browser(url: str) -> SimpleNamespace:
        calls.append(["url", url])
        return SimpleNamespace(ok=True, reason="")

    with (
        mock.patch.object(open_cli._browser, "launch_tutor", tutor),
        mock.patch.object(open_cli._browser, "launch", browser),
    ):
        code = open_cli.main()
    return {"tutor": works, "calls": calls, "code": code}


def _names(name: str, query: str, slug: object) -> bool:
    """Whether ``name`` stands for ``query`` about ``slug``."""
    if not slug:
        return name in query
    kind, _, about = name.partition(" ")
    return kind in query and about == slug


def command_row(
    dice: random.Random, home: Path, row: dict[str, object]
) -> dict[str, object]:
    """Run every printing subcommand in the home of ``row``, one after another."""
    now = datetime.fromtimestamp(int(str(row["now"])) / 1000, UTC)
    _seed(dice, home)
    _files(dice, home, now)
    files = {
        str(path.relative_to(home)): path.read_text("utf-8")
        for top in (".local", ".config", "plan")
        for path in sorted((home / top).rglob("*"))
        if path.is_file() and not path.name.endswith(".lock")
    }
    wire = _wire(dice, int(now.timestamp()))

    def post(query: str, variables: dict[str, object]) -> GraphQLResult:
        slug = variables.get("titleSlug", "")
        said = dict(next(wire[n] for n in wire if _names(n, query, slug)))
        said["errors"] = tuple(said.get("errors", ()))
        return GraphQLResult(**said)

    client = SimpleNamespace(
        post=post, auth=load_cookies(COOKIES_FILE), username=load_username()
    )
    pushed, count, merged, reason = synced = dice.choice(_SYNCS)
    result = SimpleNamespace(
        pushed=pushed, record_count=count, merged_in=merged, reason=reason
    )
    asked = dice.sample(_ASKED[1:], 2) + _ASKED[:1]
    runs = [
        _cli_commands.cmd_probe,
        *(lambda a=a: _cli_commands.cmd_status(**a) for a in asked),
        _cli_commands.cmd_check,
        _cli_commands.cmd_cache_statements,
        _cli_commands.cmd_sync,
        lambda: status_cli.main([]),
        lambda: status_cli.main(["--state"]),
    ]
    said = []
    with ExitStack() as stack:
        stack.enter_context(mock.patch.dict(os.environ, {"TZ": "UTC"}))
        time.tzset()
        for name, module in list(sys.modules.items()):
            if name.startswith("leetcode_guard.") and (
                getattr(module, "datetime", None) is datetime
            ):
                stack.enter_context(mock.patch.object(module, "datetime", _clock(now)))
        for where, name, value in (
            (time, "time", now.timestamp),
            (_cli_commands, "build_client", lambda: client),
            (_status_projection, "build_client", lambda: client),
            (_cli_commands, "sync_ledger", lambda _path: result),
            (_night_lockdown, "NIGHT_LOCKDOWN_STAMP", home / "plan/stamp"),
        ):
            stack.enter_context(mock.patch.object(where, name, value))
        for run in runs:
            with redirect_stdout(io.StringIO()) as out:
                code = run()
            said.append([out.getvalue().replace(str(home), "<home>"), code])
        opened = [_opened(works=works) for works in (True, False)]
    time.tzset()
    kept = [home / _DATA / name for name in _WRITTEN]
    return {
        "files": files,
        "now": row["now"],
        "signed": row["signed"],
        "wire": wire,
        "sync": synced,
        "asked": asked,
        "said": said,
        "opened": opened,
        "written": [p.read_text("utf-8") if p.exists() else None for p in kept],
    }
