#!/usr/bin/env python3
"""Write what the Python heartbeat listener and nudge bell answer.

``dart_parity.py`` runs this script with the others. Each request goes over a
real loopback socket to a server on a free port.
"""

from __future__ import annotations

import json
from pathlib import Path
import socket
import tempfile
from unittest import mock

from dart_parity_study import write_golden

from leetcode_guard import _attempt_paths, _attempt_server, _attempt_slugs
from leetcode_guard._nudge_server import NudgeServer

# 2026-12-24 12:00 UTC: near noon, so every zone agrees on the day.
NOON = 1798113600
KEPT = ("allow", "access-control-")
EXTENSION = "Origin: chrome-extension://abc"
BEAT = '{"slug": "two-sum", "tab": "editorial"}'
POOL = json.dumps(
    {
        "version": 1,
        "fetched_at": 2.0**31,
        "complete": True,
        "problems": [{"titleSlug": "two-sum", "difficulty": "Easy", "acRate": 1}],
    }
)


def _request(
    body: str = "",
    *,
    method: str = "POST",
    path: str = "/beat",
    headers: tuple[str, ...] = (),
    length: str | None = "",
) -> str:
    """Raw request text; ``length`` "" is the true one, None sends none."""
    lines = [f"{method} {path} HTTP/1.1", *headers]
    if length is not None:
        lines.append(f"Content-Length: {length or len(body.encode())}")
    return "\r\n".join([*lines, "", body])


def beat_requests() -> list[str]:
    """Every refusal and a few accepted beats, in one server's life."""
    bodies = [
        BEAT,
        BEAT,
        '{"slug": "two-sum", "tab": "solutions", "more": 1}',
        '{"slug": "unheard-of", "tab": "editorial"}',
        '{"slug": "Two-Sum", "tab": "editorial"}',
        '{"slug": "two-sum\\n", "tab": "editorial"}',
        '{"slug": "", "tab": "editorial"}',
        '{"slug": "two-sum", "tab": "other"}',
        '{"slug": "two-sum", "tab": ["editorial"]}',
        '{"slug": 1, "tab": "editorial"}',
        '{"slug": "two-sum"}',
        "[]",
        "nonsense",
        "",
        " " * (256 - len(BEAT)) + BEAT,
    ]
    refused = ("GET", "HEAD", "PUT", "DELETE", "PATCH", "OPTIONS", "TRACE", "post")
    return [
        *(_request(body) for body in bodies),
        _request(BEAT, headers=(EXTENSION,)),
        _request(headers=("Origin: https://leetcode.com",), length="39"),
        _request(headers=("Origin: null",), length="39"),
        _request(headers=("Origin:",), length="39"),
        _request(path="/", length="39"),
        _request(path="/beat?x=1", length="39"),
        _request(path="/beat/", length="39"),
        _request(length=None),
        _request(length="257"),
        _request(length="9999999999"),
        _request(length="99999999999"),
        *(_request(method=verb, length=None) for verb in refused),
        _request(method="GET", path="/other", length=None),
    ]


def nudge_requests() -> list[str]:
    """The ring, the preflight and everything else."""
    return [
        _request(method="POST", path="/nudge", length=None),
        _request(path="/nudge", length="0", headers=("Origin: https://x.test",)),
        _request(method="OPTIONS", path="/nudge", length=None),
        _request(method="OPTIONS", path="/other", length=None),
        _request(path="/other", length=None),
        _request(path="/nudge?a", length=None),
        _request(method="GET", path="/nudge", length=None),
        _request(method="PUT", path="/nudge", length=None),
    ]


def _ask(port: int, request: str) -> tuple[int, dict[str, str]]:
    """The status and the headers that matter."""
    with socket.create_connection(("127.0.0.1", port), timeout=10) as link:
        link.sendall(request.encode())
        reply = b""
        while chunk := link.recv(4096):
            reply += chunk
    head = reply.split(b"\r\n\r\n")[0].decode().split("\r\n")
    pairs = (line.split(": ", 1) for line in head[1:])
    kept = {k.lower(): v for k, v in pairs if k.lower().startswith(KEPT)}
    return int(head[0].split()[1]), kept


def _beat_run(root: Path, pool: str | None) -> list[dict[str, object]]:
    path, store = root / "pool_cache.json", root / "attempts.json"
    if pool is not None:
        path.write_text(pool)
    rows: list[dict[str, object]] = []
    with mock.patch.object(_attempt_paths, "ATTEMPTS_FILE", store):
        server = _attempt_server.AttemptServer(
            port=0, slugs=_attempt_slugs.SlugIndex(path), clock=lambda: float(NOON)
        )
        server.start()
        for request in beat_requests():
            status, headers = _ask(int(server.port or 0), request)
            after = store.read_text() if store.exists() else None
            rows.append(
                {
                    "request": request,
                    "status": status,
                    "headers": headers,
                    "after": after,
                }
            )
        server.stop()
    return rows


def beat_rows() -> list[dict[str, object]]:
    """With a pool, without one and with a broken one."""
    runs: list[dict[str, object]] = []
    for pool in (POOL, None, "broken"):
        with tempfile.TemporaryDirectory() as folder:
            runs.append({"pool": pool, "asked": _beat_run(Path(folder), pool)})
    return runs


def nudge_rows() -> list[dict[str, object]]:
    """Each request, its answer and whether the bell rang."""
    rings: list[int] = []
    server = NudgeServer(lambda: rings.append(1), port=0)
    server.start()
    rows: list[dict[str, object]] = []
    for request in nudge_requests():
        status, headers = _ask(int(server.port or 0), request)
        rows.append(
            {
                "request": request,
                "status": status,
                "headers": headers,
                "rings": len(rings),
            }
        )
    server.stop()
    return rows


def main() -> None:
    """Write the golden files."""
    write_golden("histc_beat", beat_rows())
    write_golden("histc_nudge", nudge_rows())


if __name__ == "__main__":
    main()
