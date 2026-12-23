"""Mirror the ledger across devices with crdt_sync.

**One CRDT record per ledger entry**, never a single record holding a running
balance. The merge scheme is last-write-wins *per field*, so a `balance` field
would let two devices clobber each other's totals; per-entry records only ever
grow, and the balance is derived from whatever survives the merge.

Two safety properties carried over from the ledger itself:

* **A row of another PC is signed again here.** Each PC has its own HMAC
  key, so a foreign signature can not verify; :mod:`leetcode_guard._sync_merge`
  signs a merged row with this PC's key and pushes only rows that verify
  here. The trust is in the sealed channel below, as in diet-guard and
  book-guard. Until 2026-12-23 a foreign row was stored and refused, so a
  second PC never held the first one's credits.
* **The backends hold ciphertext only.** The log lives under
  ``leetcode-guard-sync/devices-e2e`` sealed with the shared crdt-sync
  passphrase (:mod:`leetcode_guard._e2e`); a device that cannot unlock skips
  the sync and never falls back to plaintext.
* **Sync never gates unlocking.** Every failure is reported in a
  :class:`SyncResult` and logged; nothing here can keep the lock shut.

The HLC for each record is derived from the entry's own ``created_at`` rather
than from the wall clock, so re-pushing an unchanged ledger produces byte-
identical JSON and no repo churn.
"""

from __future__ import annotations

from dataclasses import dataclass
import logging
from typing import TYPE_CHECKING, Final

from crdt_sync import (
    CONFIG_FILE,
    ConfigError,
    E2eLockedError,
    FileSyncStateStore,
    FirebaseAuthError,
    GitHubSyncClient,
    GitHubSyncError,
    LogCodec,
    RemoteStore,
    RemoteSyncError,
    RevisionTracking,
    SyncTarget,
    load_device_identity,
    open_encrypted_client,
    sync_log,
)

from leetcode_guard import _e2e
from leetcode_guard._constants import APP_NAME, SYNC_STATE_FILE, SYNC_TOKEN_FILE
from leetcode_guard._firebase_session import connect as sign_in
from leetcode_guard._ledger_io import load_ledger, save_ledger
from leetcode_guard._sync_merge import pushable, take
from leetcode_guard._sync_records import (
    decode_log,
    encode_log,
    entries_from_records,
    records_from_ledger,
)
from leetcode_guard._sync_token import read_sync_token

if TYPE_CHECKING:
    from pathlib import Path

_logger: Final = logging.getLogger(__name__)

# The GitHub mirror's coordinates. Here rather than in ``_constants`` because
# this is their only reader, and that file is at the line cap.
SYNC_REPO_OWNER: Final = "kuhyx"
SYNC_REPO_NAME: Final = "syncs"
SYNC_PATH_PREFIX: Final = "leetcode-guard-sync/devices"
SYNC_TIMEOUT_SECONDS: Final = 15.0

_FILENAME: Final = "ledger.json"


def _own_client(token_path: Path | None) -> RemoteStore | None:
    """The backend of this PC, or ``None`` when it has none: sync is off.

    Firebase when ``~/.config/crdt-sync/`` is set up, signed in with the
    app's own session (made from a sibling app's when there is none). Until
    2026-12-23 a GitHub token was asked for first, and the main PC had none:
    its ledger never left it. A PC with a token and no config still syncs to
    the GitHub repo. The config file is checked before anything is built, so
    an unconfigured PC never reaches the network.

    Raises:
        ConfigError: The shared config is unusable.
        FirebaseAuthError: No session of ours and no sibling's works.
    """
    if CONFIG_FILE.is_file():
        return sign_in(APP_NAME, timeout_seconds=SYNC_TIMEOUT_SECONDS)
    token = read_sync_token(SYNC_TOKEN_FILE if token_path is None else token_path)
    if token is None:
        return None
    return GitHubSyncClient(
        SYNC_REPO_OWNER, SYNC_REPO_NAME, token, timeout_seconds=SYNC_TIMEOUT_SECONDS
    )


def _off(reason: str, *, records: int = 0) -> SyncResult:
    return SyncResult(pushed=False, record_count=records, merged_in=0, reason=reason)


@dataclass(frozen=True)
class SyncResult:
    """What one sync attempt did.

    A typed result rather than a bare ``bool``/``None``: the repo's
    no-silent-failures rule exists because "it returned False" tells a future
    reader nothing about which of six things went wrong.
    """

    pushed: bool
    record_count: int
    merged_in: int
    reason: str


def sync_ledger(
    ledger_path: Path,
    *,
    token_path: Path | None = None,
    key_file: Path | None = None,
    client: RemoteStore | None = None,
) -> SyncResult:
    """Push our ledger and merge in whatever other devices published.

    Args:
        ledger_path: The local ledger.
        token_path: Where the GitHub token lives. Defaults to the configured
            location, resolved at call time.
        key_file: HMAC key override, for tests.
        client: Pre-built sync client, for tests.

    Returns:
        A result describing exactly what happened. Never raises.
    """
    ledger = load_ledger(ledger_path, key_file=key_file)
    if not ledger.integrity_ok:
        # No row can be checked or signed: nothing may go out or come in.
        return _off("the HMAC key is unreadable -- not syncing")
    local = records_from_ledger(pushable(ledger))

    try:
        if client is None:
            client = _own_client(token_path)
        if client is None:
            return _off("no crdt-sync config and no sync token -- sync is disabled")
        # The store is wrapped, so the backend only ever receives ciphertext.
        store, layout = open_encrypted_client(
            client,
            SYNC_PATH_PREFIX,
            passphrase=_e2e.read_passphrase(),
            params=_e2e.PARAMS,
            state_dir=_e2e.STATE_DIR,
        )
        merged = sync_log(
            SyncTarget(
                client=store,
                # One folder per PC: with one shared id each PC wrote over
                # the other's file and read no file but its own.
                device_id=load_device_identity(
                    SYNC_STATE_FILE.with_name(".device_id")
                ).device_id,
                path_prefix=layout.prefix,
            ),
            local,
            LogCodec(
                commit_message="leetcode-guard: update ledger",
                decode=decode_log,
                encode=encode_log,
                filename=_FILENAME,
            ),
            # Without this every tick re-downloads every peer's whole
            # ledger whether or not anything changed -- the traffic the
            # Firebase free tier's monthly budget depends on not happening.
            RevisionTracking(
                # Its own file: the pre-E2E state says "already pushed" for a
                # log the new prefix has never seen.
                state_store=FileSyncStateStore(
                    SYNC_STATE_FILE.with_name(f"{SYNC_STATE_FILE.stem}-e2e.json")
                ),
                revs_path=layout.revs_path,
            ),
        )
    except E2eLockedError as exc:
        _logger.warning("ledger sync skipped, e2e locked: %s", exc)
        return _off(f"e2e locked, not syncing: {exc}", records=len(local))
    except (ConfigError, FirebaseAuthError, GitHubSyncError, RemoteSyncError) as exc:
        _logger.warning("ledger sync failed: %s", exc)
        return _off(f"sync failed: {exc}", records=len(local))

    added = take(ledger, entries_from_records(merged), key_file=key_file)
    if added:
        save_ledger(ledger_path, ledger)
        _logger.info("merged %d ledger entries from other devices", added)

    return SyncResult(
        pushed=True,
        record_count=len(merged),
        merged_in=added,
        reason=f"pushed {len(local)} records, merged in {added}",
    )


def sync_quietly(
    ledger_path: Path,
    *,
    token_path: Path | None = None,
    key_file: Path | None = None,
    client: RemoteStore | None = None,
) -> SyncResult:
    """Sync without ever letting a failure escape.

    Used from the lock's close path, where an exception would abort teardown
    and leave the screen grabbed. The parameters are spelled out rather than
    forwarded as ``**kwargs``, so a typo here is a type error rather than a
    silently-ignored argument on the path that matters most.
    """
    try:
        return sync_ledger(
            ledger_path, token_path=token_path, key_file=key_file, client=client
        )
    except Exception:  # pylint: disable=broad-exception-caught
        _logger.exception("ledger sync raised")
        return _off("sync raised")
