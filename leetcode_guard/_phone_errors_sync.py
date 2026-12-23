"""The harvester's phone-error step: read ``app_errors``, notify once per error.

Runs every minute after the snapshot push (``_harvest_run``), signed in as
the pusher (same ``FIREBASE_APP`` credential cache, so no second session).
Each error the phone reported is announced with ``notify-send`` exactly once,
deduped on device + first-seen; a repeat only bumps its count in the mirror.

**Nothing here can affect the gate.** :func:`sync_quietly` turns every
failure into a warning and a journal line. The mirror is written *before*
notifying, and a failed write notifies nothing -- otherwise the same error
would pop up every minute.
"""

from __future__ import annotations

import logging
import shutil
import subprocess
from typing import TYPE_CHECKING, Final

from leetcode_guard import _glyphs as g
from leetcode_guard._e2e import APP_ERRORS_LAYOUT, sealed, unlock_shared
from leetcode_guard._firebase_session import connect as sign_in
from leetcode_guard._phone_errors import (
    parse_phone_errors,
    read_mirror,
    write_mirror,
)
from leetcode_guard._snapshot_push import (
    FIREBASE_APP,
    PUSH_FAILURES,
    PUSH_TIMEOUT_SECONDS,
)

if TYPE_CHECKING:
    from collections.abc import Callable
    from pathlib import Path

_logger: Final = logging.getLogger(__name__)

APP_ERRORS_PATH: Final = APP_ERRORS_LAYOUT.prefix
"""One sealed JSON string leaf per install, written by the status app."""

NOTIFY_TIMEOUT_SECONDS: Final = 5.0

TITLE: Final = "LeetGuard  ⚠"
"""The app's proper noun and a warning mark; the body is the phone's own
error report, shown as it arrived."""


def fetch_phone_errors() -> object:
    """``device -> report text``, opened; raises crdt_sync's errors on failure.

    A bulk read through the sealing store, so every leaf comes back
    decrypted and one that will not open is dropped (and logged) there.

    Raises:
        E2eLockedError: No usable key; nothing is read.
    """
    client = sign_in(FIREBASE_APP, timeout_seconds=PUSH_TIMEOUT_SECONDS)
    store = sealed(client, unlock_shared(client), APP_ERRORS_LAYOUT)
    return store.get_string_map(APP_ERRORS_PATH)


def send_notification(title: str, body: str) -> bool:
    """Show a desktop notification via ``notify-send``; False (logged) on failure."""
    binary = shutil.which("notify-send")
    if binary is None:
        _logger.warning("notify-send not found; no desktop notification: %s", body)
        return False
    try:
        result = subprocess.run(
            [binary, "--app-name=leetcode-guard", title, body],
            capture_output=True,
            text=True,
            timeout=NOTIFY_TIMEOUT_SECONDS,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        _logger.warning("desktop notification failed (%s): %s", exc, body)
        return False
    if result.returncode != 0:
        _logger.warning(
            "notify-send exited %d (%s); no desktop notification: %s",
            result.returncode,
            result.stderr.strip() or "no stderr; is a DBus session reachable?",
            body,
        )
        return False
    return True


def sync_phone_errors(
    fetch: Callable[[], object],
    *,
    notify: Callable[[str, str], bool],
    path: Path | None = None,
) -> str:
    """Mirror the phone's errors, then announce the new ones. Returns a line."""
    errors = parse_phone_errors(fetch())
    notified = read_mirror(path)[1]
    new = [error for error in errors if error.key not in notified]
    # Only keys still on the phone: an error it dropped cannot come back
    # with the same first-seen, so remembering it forever buys nothing.
    if not write_mirror(errors, {error.key for error in errors}, path=path):
        return "mirror not written; not notifying"
    for error in new:
        notify(
            TITLE,
            f"{error.message}  {g.TIMES}{error.count}  {error.first_seen}  "
            f"{error.device[:8]}",
        )
    return f"{len(errors)} kept, {len(new)} new"


def sync_quietly() -> str:
    """:func:`sync_phone_errors` against RTDB; every expected failure is a line.

    Anything else escapes to ``_harvest_run``'s fence, which logs it the
    same way: by type, never by message.
    """
    try:
        return sync_phone_errors(fetch_phone_errors, notify=send_notification)
    except (*PUSH_FAILURES, ValueError) as exc:
        # The type only: a requests message carries the URL and its ?auth=.
        _logger.warning("phone errors unavailable: %s", type(exc).__name__)
        return f"unavailable ({type(exc).__name__})"
