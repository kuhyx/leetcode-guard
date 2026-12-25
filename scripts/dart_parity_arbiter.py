#!/usr/bin/env python3
"""Write what gatelock's arbitration decides, for the Dart port's tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from dataclasses import asdict
from datetime import UTC, datetime, timedelta
import json
import logging
import os
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
from unittest import mock

from dart_parity_study import write_golden
from gatelock import _agent_proof, _claims, _queue
from gatelock._arbiter import _utc_now_iso
from gatelock._claims import Claim

GOOD = {
    "app": "wake_alarm",
    "rank": 300,
    "pid": 4321,
    "started": "2026-12-25T10:00:00.000250+00:00",
    "grab": "global",
    "disable_vt": True,
    "instance_id": "0123456789abcdef0123456789abcdef",
    "grab_held": False,
}


class _Lines(logging.Handler):
    """Keeps the messages of one run."""

    def __init__(self) -> None:
        super().__init__(logging.DEBUG)
        self.lines: list[str] = []

    def emit(self, record: logging.LogRecord) -> None:
        self.lines.append(record.getMessage())


def _listen(name: str) -> _Lines:
    logger = logging.getLogger(name)
    handler = _Lines()
    logger.handlers = [handler]
    logger.setLevel(logging.DEBUG)
    logger.propagate = False
    return handler


def parsing() -> list[dict[str, object]]:
    """What is read from each text, written back."""
    texts = ["", "{", "[]", "1", '"x"', "{}", json.dumps(GOOD)]
    for key in GOOD:
        texts.append(json.dumps({k: v for k, v in GOOD.items() if k != key}))
    odd = [None, True, False, 0, 1, 2.75, -3.5, "", "7", " +1_000 ", "1__0", "x"]
    for key in ("app", "rank", "disable_vt", "grab_held", "released"):
        texts.extend(json.dumps(GOOD | {key: value}) for value in odd)
    texts.append(json.dumps(GOOD | {"disable_vt": [], "grab_held": {"a": 1}}))
    texts.append(json.dumps(GOOD | {"app": 'żółw "\U0001f422"\n', "grab": "none"}))
    texts.append(json.dumps({k: v for k, v in GOOD.items() if k != "grab_held"}))
    rows: list[dict[str, object]] = []
    for text in texts:
        claim = Claim.from_json(text)
        rows.append({"text": text, "claim": claim and claim.to_json()})
    return rows


def ordering() -> list[dict[str, object]]:
    """Claims as they queue."""
    early, late = "2026-12-25T09:00:00+00:00", "2026-12-25T09:00:00.000001+00:00"
    claims = [
        Claim(**(GOOD | {"rank": rank, "started": started, "pid": pid}))
        for rank in (100, 300, 125)
        for started in (late, early)
        for pid in (20, 3)
    ]
    return [
        {
            "given": [c.to_json() for c in claims],
            "sorted": [c.to_json() for c in sorted(claims, key=Claim.sort_key)],
        }
    ]


def times() -> list[dict[str, object]]:
    """The start of a claim as its file says it."""
    rows: list[dict[str, object]] = []
    for micros in (0, 1, 250, 1_000, 999_999, 1_798_192_800_000_000, 5_000_123):
        moment = datetime(1970, 1, 1, tzinfo=UTC) + timedelta(microseconds=micros)
        with mock.patch("gatelock._arbiter.datetime") as fake:
            fake.now.return_value = moment
            rows.append({"micros": micros, "text": _utc_now_iso()})
    return rows


def folders() -> list[dict[str, object]]:
    """The runtime directory under each environment."""
    rows: list[dict[str, object]] = []
    for env in (
        {"GATELOCK_RUNTIME_DIR": "/a/b", "XDG_RUNTIME_DIR": "/run/x"},
        {"GATELOCK_RUNTIME_DIR": "", "XDG_RUNTIME_DIR": "/run/x"},
        {"XDG_RUNTIME_DIR": ""},
        {},
        {"TMPDIR": "/usr"},
        {"TMPDIR": "/nowhere-at-all"},
    ):
        # gettempdir() tries to write in each folder and keeps its answer.
        tempfile.tempdir = None
        probe = "/dev/shm" if env.get("TMPDIR") == "/usr" else env.get("TMPDIR")
        if probe:
            env = env | {"TMPDIR": probe}
        with mock.patch.dict(os.environ, env, clear=True):
            folder = str(_claims.default_runtime_dir())
        rows.append({"env": env, "dir": folder.replace(str(os.getuid()), "UID")})
    tempfile.tempdir = None
    return rows


def _lock(app: str, ident: str, **more: object) -> Claim:
    return Claim(**(GOOD | {"app": app, "instance_id": ident} | more))


def proofs() -> list[dict[str, object]]:
    """Which release claims count, over made-up process trees."""
    boot, since = 1_798_000_000, "2026-12-25T00:00:00+00:00"
    after = int(datetime.fromisoformat(since).timestamp()) - boot
    claude = "/opt/claude/versions/2.0"
    young = {"10": [5, after + 10, "/bin/sh"], "5": [1, after - 99, claude]}
    deep = young | {"10": [7, after + 20, ""], "7": [5, after + 10, "/bin/sh"]}
    old = young | {"10": [7, after + 20, ""], "7": [5, after - 1, "/bin/sh"]}
    lock = _lock("screen_locker", "L", started=since)
    asks = _lock("agent_release", "R", released="L", pid=10, rank=9000)
    cases: list[tuple[dict[str, list[object]], list[Claim], int]] = [
        (young, [asks, lock], after + 11),
        (deep, [asks, lock], after + 30),
        (old, [asks, lock], after + 30),
        (young, [asks, lock], after + 10 + 1200),
        (young, [asks, lock], after + 10 + 1201),
        (young, [asks], after + 11),
        (young, [asks, _lock("x", "L", grab="none")], after + 11),
        (young, [asks, _lock("x", "L", started="soon")], after + 11),
        (young | {"5": [1, 0, "/bin/init"]}, [asks, lock], after + 11),
        ({"10": [5, after, claude]}, [asks, lock], after + 11),
        ({}, [asks, lock], after + 11),
        ({"10": [10, after + 10, ""]}, [asks, lock], after + 11),
    ]
    rows: list[dict[str, object]] = []
    log = _listen("gatelock._agent_proof")
    for tree, claims, now in cases:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "stat").write_text(f"cpu 1\nbtime {boot}\n", encoding="ascii")
            for pid, (parent, started, exe) in tree.items():
                base = root / pid
                base.mkdir()
                fields = ["S", str(parent), *["0"] * 17, str(int(str(started)) * 100)]
                (base / "stat").write_text(f"{pid} (a ) b) {' '.join(fields)} 0\n")
                if exe:
                    (base / "exe").symlink_to(str(exe))
            procs = _agent_proof.ProcTable(root, Path(claude).parent, 100)
            _agent_proof._warned.clear()
            log.lines = []
            kept = _agent_proof.honoured(claims, procs=procs, now=boot + now)
            rows.append(
                {
                    "tree": tree,
                    "boot": boot,
                    "now": boot + now,
                    "claims": [c.to_json() for c in claims],
                    "kept": [c.instance_id for c in kept],
                    "log": log.lines,
                }
            )
    return rows


def _wait(case: dict[str, object]) -> dict[str, object]:
    """One wait on a made-up clock; `looks` is what each look finds."""
    looks = list(case["looks"])
    clock = [0.0]
    mine = _lock("leetcode_guard", "me", rank=125)

    def sleep(seconds: float) -> None:
        clock[0] += seconds

    def live() -> tuple[Claim, ...]:
        look = looks.pop(0) if len(looks) > 1 else looks[0]
        return (mine, *(_lock(app, app, rank=rank) for app, rank in look))

    log = _listen("gatelock._queue")
    with mock.patch.object(_queue, "STARTUP_GRACE_SECONDS", case["grace"]):
        result = _queue.wait_for_turn(
            SimpleNamespace(claim=mine, live_claims=live),
            poll=case["poll"],
            deadline=case["deadline"],
            timebase=_queue.Timebase(sleep=sleep, now=lambda: clock[0]),
        )
    return case | asdict(result) | {"log": log.lines}


def waits() -> list[dict[str, object]]:
    """Every way a wait goes."""
    wake, work = ["wake_alarm", 300], ["screen_locker", 200]
    low = ["diet_guard", 100]
    cases = [
        ([[]], 1.5, 2.0, 60.0),
        ([[low, ["other", 125]]], 0.0, 2.0, 60.0),
        ([[wake], [wake, work], [work], []], 1.5, 2.0, 21600.0),
        ([[wake, wake]], 1.5, 2.0, 9.5),
        ([[work]], 0.0, 250.0, 1000.0),
        ([[work]], 0.0, 700.0, 1400.0),
        ([[work], []], 0.0, 2.5, 60.0),
        ([[work]], 0.0, 3.5, 3.0),
    ]
    return [
        _wait({"looks": looks, "grace": grace, "poll": poll, "deadline": deadline})
        for looks, grace, poll, deadline in cases
    ]


def main() -> int:
    """Write the golden files of the lock arbitration."""
    for name, make in (
        ("claim_parsing", parsing),
        ("claim_ordering", ordering),
        ("claim_times", times),
        ("claim_folders", folders),
        ("agent_proofs", proofs),
        ("turn_waits", waits),
    ):
        write_golden(name, make())
    return 0


if __name__ == "__main__":
    sys.exit(main())
