#!/usr/bin/env python3
"""Run a real Python arbiter for the two-process tests of the Dart port.

``arbiter_peer.py DIR APP RANK`` uses ``DIR`` as the runtime folder, takes one
command per line of stdin and writes one JSON answer per line of stdout.
"""

from __future__ import annotations

from dataclasses import asdict
import json
from pathlib import Path
import sys
from unittest import mock

from gatelock import _queue
from gatelock._arbiter import Arbiter


def _answer(arbiter: Arbiter, command: str) -> object:
    """Run one peer command."""
    if command == "publish":
        arbiter.publish()
    elif command == "acquire":
        return arbiter.acquire_holder()
    elif command == "release":
        arbiter.release()
    elif command == "live":
        return [c.to_json() for c in arbiter.live_claims()]
    elif command == "stronger":
        return [c.to_json() for c in _queue.stronger_claims(arbiter)]
    elif command == "holder":
        holder = arbiter.describe_holder()
        return holder and holder.to_json()
    elif command == "wait":
        with mock.patch.object(_queue, "STARTUP_GRACE_SECONDS", 0):
            result = _queue.wait_for_turn(arbiter, poll=0.02, deadline=20)
        return asdict(result)
    return None


def serve(folder: str, app: str, rank: str) -> int:
    """Serve commands for a real arbiter on ``folder`` until stdin closes."""
    arbiter = Arbiter(
        app, int(rank), grab="global", disable_vt=True, runtime_dir=Path(folder)
    )
    for line in sys.stdin:
        print(json.dumps(_answer(arbiter, line.strip())), flush=True)
    arbiter.release()
    return 0


if __name__ == "__main__":
    sys.exit(serve(*sys.argv[1:]))
