#!/usr/bin/env python3
"""Write what the Python status API answers over a real loopback socket.

Run: ``PYTHONPATH=. python3 scripts/dart_parity_web2.py``
"""

from __future__ import annotations

from datetime import UTC, date, datetime
from functools import partial
import json
import logging
from pathlib import Path
import random
import re
import socket
import sys
import tempfile
import threading
from unittest import mock

from dart_parity_study import write_golden
from dart_parity_theory import TutorHome, fill

from leetcode_guard import _constants, _gate_today, _web_server, solved_today
from leetcode_guard._ledger import to_json
from leetcode_guard._ledger_entries import charge_entry, credit_entry
from leetcode_guard._submissions import AcSubmission
from leetcode_guard._web_theory import build_theory_payload

# 2026-12-24 12:00 UTC: near noon, so every zone agrees on the day.
NOW = datetime(2026, 12, 24, 12, tzinfo=UTC)
TODAY = date(2026, 12, 24)
logger = logging.getLogger("dart_parity_web2")


def _get(path: str, *headers: str, method: str = "GET") -> str:
    return "\r\n".join([f"{method} {path} HTTP/1.1", *headers, "", ""])


def wire_requests() -> list[str]:
    """Every route and every refusal of the request parser."""
    routes = ["/api/health", "/api/status", "/api/postmortems"]
    paths = [
        *routes,
        "/api/health?x=1",
        "/api/health#x",
        "//api/health",
        "///api/health",
        "http://elsewhere:1/api/health",
        "x:/api/health",
        "x://[/api/health",
        "\x01/api/health",
        "/api/health/",
        "/API/health",
        "/api/%68ealth",
        "/",
        "*",
        "/beat",
        "1:/api/health",
    ]
    refused = ["HEAD", "POST", "PUT", "DELETE", "OPTIONS", "get", "a'b<&>\x07\\"]
    return [
        *[_get(path) for path in paths],
        *[_get("/api/health", method=method) for method in refused],
        _get("/api/health", method="a'\"b\xad\xe9"),
        "POST /api/health HTTP/1.1\r\nContent-Length: 2\r\n\r\n{}",
        "GET /api/health\r\n",
        "GET /nope\n",
        "HEAD /api/health\r\n",
        "GET /api/health HTTP/0.9\r\n\r\n",
        "HEAD /api/health HTTP/0.9\r\n\r\n",
        "GET /api/health HTTP/1.0\n\n",
        "GET\x1c/api/health\xa0HTTP/1.1\r\n\r\n",
        "GET /api/health HTTP/2.0\r\n\r\n",
        "GET /api/health HTTP/12.3\r\n\r\n",
        "GET /api/health HTTP/1\r\n\r\n",
        "GET /api/health HTTP/1.x\r\n\r\n",
        "GET /api/health HTTP/1.1.1\r\n\r\n",
        "GET /api/health HTTP/12345678901.1\r\n\r\n",
        "GET /api/health FTP/1.1\r\n\r\n",
        "GET /api/he alth HTTP/1.1\r\n\r\n",
        "GET\r\n",
        "\r\n",
        "",
        "GET /api/health HTTP/1.1",
        "GET /api/health HTTP/1.1\r\nA: b",
        _get("/api/health", *["A: b"] * 99),
        _get("/api/health", *["A: b"] * 100),
        _get("/api/health", "A: " + "b" * 65531),
        _get("/api/health", "A: " + "b" * 65532, method="HEAD"),
        _get("/" + "a" * 65521),
        _get("/" + "a" * 65536),
    ]


def _ask(port: int, request: str) -> str:
    """The server's bytes, without its version and the time."""
    chunks = []
    with socket.create_connection(("127.0.0.1", port), timeout=30) as link:
        link.sendall(request.encode("latin-1"))
        link.shutdown(socket.SHUT_WR)
        try:
            while chunk := link.recv(65536):
                chunks.append(chunk)
        except ConnectionResetError as error:
            logger.warning("the server reset the connection: %s", error)
    reply = b"".join(chunks).decode("latin-1")
    reply = re.sub(r"(?m)^Server: [^\r]*", "Server: S", reply, count=1)
    return re.sub(r"(?m)^Date: [^\r]*", "Date: D", reply, count=1)


def _served(requests: list[str]) -> list[str]:
    server = _web_server.create_server(port=0)
    server.handle_error = lambda *_: logger.warning("the handler raised")
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        return [_ask(server.server_address[1], request) for request in requests]
    finally:
        server.shutdown()
        server.server_close()


def _exchange(
    home: TutorHome, requests: list[str], *, off: bool = False
) -> list[list[str]]:
    """Each request and reply of one server over the files of ``home``."""
    ledger = home.path("guard_ledger")
    with (
        home.patched(),
        mock.patch.object(_constants, "LEDGER_FILE", ledger),
        mock.patch.object(_constants, "DIFFICULTY_FILE", home.path("difficulty")),
        mock.patch.object(_gate_today.freedays, "is_free_day", return_value=off),
        mock.patch.object(_gate_today, "leetcode_stands_down", return_value=False),
        mock.patch.object(_gate_today, "focus_day_name", return_value=None),
        mock.patch.object(_gate_today, "workday_penalty_for", return_value=False),
        mock.patch.object(_web_server, "local_today", return_value=TODAY),
        mock.patch.object(solved_today, "local_now", return_value=NOW.astimezone()),
        mock.patch.object(
            _web_server,
            "solved_today",
            partial(solved_today.solved_today, ledger_path=ledger, key_file=home.key),
        ),
        mock.patch.object(
            _web_server,
            "build_theory_payload",
            partial(build_theory_payload, now=NOW, key_file=home.key),
        ),
    ):
        replies = _served(requests)
    # The temporary folder shows in a reason, and in the length with it.
    named = {str(ledger): "LEDGER", str(home.key): "KEY"}
    out = []
    for request, reply in zip(requests, replies, strict=True):
        if any(path in reply for path in named):
            head, body = reply.split("\r\n\r\n")
            assert f"Content-Length: {len(body)}" in head
            head = re.sub(r"Content-Length: \d+", "Content-Length: N", head)
            for path, name in named.items():
                body = body.replace(path, name)
            reply = f"{head}\r\n\r\n{body}"
        out.append([request, reply])
    return out


def _files(folder: Path) -> dict[str, str]:
    return {
        path.relative_to(folder).with_suffix("").as_posix(): path.read_text(
            encoding="utf-8"
        )
        for path in sorted(folder.rglob("*.json"))
    }


def _ledger(home: TutorHome, *kinds: str) -> str:
    """A signed guard ledger with today's ``kinds`` of row."""
    rows = []
    for nth, kind in enumerate(kinds):
        if kind == "charge":
            entry = charge_entry(TODAY, now=NOW, key_file=home.key)
        else:
            solve = AcSubmission(
                str(nth), "Two Sum", "two-sum", int(NOW.timestamp()) - nth, "py"
            )
            entry = credit_entry(solve, day=TODAY, now=NOW, key_file=home.key)
        row = to_json(entry)
        if kind == "forged":
            row["hmac"] = "0" * 64
        rows.append(row)
    return json.dumps({"version": 1, "entries": rows})


def _status_case(nth: int, folder: Path) -> dict[str, object]:
    kinds = [
        (),
        ("credit",),
        ("credit", "credit", "forged"),
        ("credit", "charge"),
        ("charge",),
    ]
    home = TutorHome(folder)
    off = nth == 1
    text = None
    if nth < len(kinds):
        text = _ledger(home, *kinds[nth])
    elif nth == 6:
        text = "{}"
    if text is not None:
        home.put("guard_ledger", text)
    key = nth != 7
    if not key:
        home.key.write_bytes(b" \n")
    return {
        "files": _files(folder),
        "off": off,
        "key": key,
        "exchange": _exchange(home, [_get("/api/status")], off=off),
    }


def server_cases() -> list[dict[str, object]]:
    """The wire cases on an empty home, then homes with something in them."""
    rows = []
    with tempfile.TemporaryDirectory() as folder:
        home = TutorHome(Path(folder))
        rows.append(
            {
                "files": _files(Path(folder)),
                "off": False,
                "key": True,
                "exchange": _exchange(home, wire_requests()),
            }
        )
    for nth in range(8):
        with tempfile.TemporaryDirectory() as folder:
            rows.append(_status_case(nth, Path(folder)))
    rng = random.Random(20261225)
    for _ in range(4):
        with tempfile.TemporaryDirectory() as folder:
            home = TutorHome(Path(folder))
            fill(rng, home)
            report = {
                "subject": "Zażółć <&>",
                "unit": "arrays",
                "rev": 1,
                "at": 5,
                "pre": [1, 3],
                "post": [0.5, 3],
                "problems": [],
            }
            (Path(folder) / "postmortems" / "s").mkdir(parents=True, exist_ok=True)
            home.put("postmortems/s/arrays", json.dumps({"revisions": [report]}))
            files = _files(Path(folder))
            requests = [_get("/api/theory"), _get("/api/postmortems")]
            rows.append(
                {
                    "files": files,
                    "off": False,
                    "key": True,
                    "exchange": _exchange(home, requests),
                }
            )
    return rows


def main() -> int:
    """Write the golden file of the status API."""
    write_golden("web_server", server_cases())
    return 0


if __name__ == "__main__":
    sys.exit(main())
