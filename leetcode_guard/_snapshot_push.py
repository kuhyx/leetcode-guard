"""Publish the status snapshot to Firebase RTDB for the status app.

DOCS-status-snapshot.md decisions 1 and 2: ``status`` holds the snapshot,
``status_hash`` its content hash and ``heartbeat`` the time of the last push,
all under ``leetcode-guard/snapshot-e2e`` and sealed (``_e2e``): RTDB only
ever holds ciphertext, and a locked device (no passphrase) skips the push.
Every harvest run and every ledger change pushes; the snapshot and its hash
are written only when the content changed (``_snapshot_dedup``), the
heartbeat always. Every attempt, offline ones included, also refreshes the
desktop app's local copy (``_snapshot_local``).
Read by nothing but the app. Firebase only, through the shared ``~/.config/crdt-sync/``
credential via crdt_sync -- no GitHub transport.

**Stored as one JSON text leaf** (crdt_sync's convention, written by
``_snapshot_rtdb`` with the echo switched off), not an RTDB object tree.
RTDB silently drops ``null`` values and empty lists from a tree, which would
erase exactly the "unknown" sections the schema promises to carry; a string
leaf arrives byte for byte. The app decodes it once.

**A push never affects the gate.** Every failure is a warning and a
:class:`PushResult`; :func:`push_quietly` additionally catches anything else,
because its caller is the harvest timer.
"""

from __future__ import annotations

from dataclasses import dataclass
import json
import logging
from typing import TYPE_CHECKING, Any, Final

from crdt_sync import ConfigError, E2eLockedError, FirebaseAuthError, RemoteSyncError

from leetcode_guard._coach_log import read_coach
from leetcode_guard._constants import EXIT_OK, PROGRESS_CACHE_FILE
from leetcode_guard._daycost import local_now
from leetcode_guard._e2e import SNAPSHOT_LAYOUT, sealed, unlock_shared
from leetcode_guard._firebase_session import connect as sign_in
from leetcode_guard._postmortem_progress import snapshot_progress
from leetcode_guard._postmortem_view import snapshot_postmortems
from leetcode_guard._profile_cache import refresh_profile
from leetcode_guard._progress import read_progress_cache
from leetcode_guard._snapshot import build_snapshot
from leetcode_guard._snapshot_dedup import (
    VOLATILE_KEY,
    content_hash,
    read_pushed_hash,
    write_pushed_hash,
)
from leetcode_guard._snapshot_local import write_local_snapshot
from leetcode_guard._snapshot_rtdb import silent_store_for
from leetcode_guard._status_full import gather_full

if TYPE_CHECKING:
    from collections.abc import Callable
    from datetime import datetime

    from leetcode_guard._snapshot_rtdb import TextStore

_logger: Final = logging.getLogger(__name__)

SNAPSHOT_PATH: Final = f"{SNAPSHOT_LAYOUT.prefix}/status"

STATUS_HASH_PATH: Final = f"{SNAPSHOT_LAYOUT.prefix}/status_hash"
"""A JSON string leaf: the content hash of what ``status`` holds. The phone
polls it with the heartbeat and downloads the full node only when it moves."""

HEARTBEAT_PATH: Final = f"{SNAPSHOT_LAYOUT.prefix}/heartbeat"
"""A JSON string leaf: the ISO time of the last push, written every minute."""

FIREBASE_APP: Final = "leetcode_guard_status"
"""Names the credential cache. Not ``_sync.py``'s ``leetcode_guard``: a
per-minute pusher and the lock's ledger sync refreshing one token file on
their own schedules is the corruption crdt_sync's per-app cache exists to
prevent."""

PUSH_TIMEOUT_SECONDS: Final = 10.0

EXIT_PUSH_FAILED: Final = 1

PUSH_FAILURES: Final = (
    ConfigError,
    E2eLockedError,
    FirebaseAuthError,
    RemoteSyncError,
    OSError,
)
"""Every expected failure of a signed-in, sealed RTDB step: a warning and a
result, never a raise. A locked device (``E2eLockedError``) is one of them."""


@dataclass(frozen=True)
class PushResult:
    """What one push did, in words the journal can carry."""

    pushed: bool
    reason: str
    size: int


def _firebase_client() -> TextStore:
    """A signed-in, sealing RTDB writer; raises crdt_sync's errors on failure.

    Raises:
        E2eLockedError: No usable key; the caller writes nothing.
    """
    client = sign_in(FIREBASE_APP, timeout_seconds=PUSH_TIMEOUT_SECONDS)
    key = unlock_shared(client)
    writer = silent_store_for(client, timeout_seconds=PUSH_TIMEOUT_SECONDS)
    return sealed(writer, key, SNAPSHOT_LAYOUT)


def gather_snapshot(*, now: datetime | None = None) -> dict[str, Any]:
    """Read every source and assemble the snapshot. Writes no ledger.

    The profile refresh is the one network call, and it is rate-limited by
    its own mirror (:mod:`leetcode_guard._profile_cache`).
    """
    moment = local_now(now=now)
    full = gather_full(now=moment)
    profile = refresh_profile(
        now=moment.timestamp(), credit_count=full.gate.balance.credits
    )
    snapshot = build_snapshot(
        full,
        # Re-read: the refresh above may just have rewritten the mirror that
        # gather_full read a moment earlier.
        progress=read_progress_cache(PROGRESS_CACHE_FILE),
        profile=profile,
        coach=read_coach(),
        now=moment,
    )
    # The Post-mortem tab's rows: display-only, size-capped, never raises.
    snapshot["postmortems"] = snapshot_postmortems()
    # The running post-mortem's stage and ETA inputs: display-only too.
    snapshot["postmortem_progress"] = snapshot_progress()
    return snapshot


def push_snapshot(
    snapshot: dict[str, Any], *, connect: Callable[[], TextStore] | None = None
) -> PushResult:
    """Write the heartbeat, and the snapshot plus its hash if content changed.

    The local copy is written first, whatever the network does. The hash
    follows the snapshot, so a phone that sees a new hash finds the new
    status already there, and the push is recorded only once both landed.
    The heartbeat follows a *successful* snapshot write and is skipped after
    a failed one: a fresh heartbeat over stale content would tell the app
    everything is current. Never raises crdt_sync errors.
    """
    write_local_snapshot(snapshot)
    digest = content_hash(snapshot)
    changed = digest != read_pushed_hash(target=SNAPSHOT_PATH)
    text = json.dumps(snapshot, sort_keys=True, separators=(",", ":"))
    beat = str(snapshot[VOLATILE_KEY])
    try:
        client = (_firebase_client if connect is None else connect)()
        if changed:
            client.put_file_text(SNAPSHOT_PATH, text, message="leetcode-guard: status")
            client.put_file_text(
                STATUS_HASH_PATH, digest, message="leetcode-guard: hash"
            )
            write_pushed_hash(digest, target=SNAPSHOT_PATH)
        client.put_file_text(HEARTBEAT_PATH, beat, message="leetcode-guard: beat")
    except PUSH_FAILURES as exc:
        _logger.warning("snapshot push failed: %s", exc)
        return PushResult(pushed=False, reason=f"snapshot push failed: {exc}", size=0)
    if not changed:
        return PushResult(
            pushed=True, reason=f"unchanged; heartbeat {beat}", size=len(beat)
        )
    return PushResult(
        pushed=True,
        reason=f"pushed {len(text)} bytes to {SNAPSHOT_PATH} + hash + heartbeat",
        size=len(text) + len(digest) + len(beat),
    )


def push_quietly(
    *, now: datetime | None = None, connect: Callable[[], TextStore] | None = None
) -> PushResult:
    """Gather and push, letting nothing escape -- the harvest timer calls this."""
    try:
        return push_snapshot(gather_snapshot(now=now), connect=connect)
    except Exception:  # pylint: disable=broad-exception-caught
        _logger.exception("snapshot push raised")
        return PushResult(pushed=False, reason="snapshot push raised", size=0)


def cmd_push_snapshot() -> int:
    """``--push-snapshot``: one push, its outcome printed."""
    result = push_quietly()
    print(result.reason)
    return EXIT_OK if result.pushed else EXIT_PUSH_FAILED
