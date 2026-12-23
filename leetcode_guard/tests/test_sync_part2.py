"""Continued from :mod:`leetcode_guard.tests.test_sync`, split for the 250-line cap."""

from __future__ import annotations

import logging
from pathlib import Path

from crdt_sync import ConfigError, E2eLayout, GitHubSyncClient, Hlc, Record
import pytest

from leetcode_guard import _sync
from leetcode_guard._balance import compute_balance
from leetcode_guard._ledger import to_json
from leetcode_guard._ledger_io import Ledger, load_ledger, save_ledger
from leetcode_guard._sync import (
    records_from_ledger,
    sync_ledger,
    sync_quietly,
)
from leetcode_guard._sync_records import decode_log, encode_log
from leetcode_guard.tests._ledger_fixtures import (
    MONDAY,
    forged_credit,
    ledger_with_credits,
)
from leetcode_guard.tests._memory_remote import MemoryRemote
from leetcode_guard.tests.test_sync import (
    FakeSyncClient,
    fake_sync_log,
)


def test_a_credit_of_another_pc_counts_here_after_the_merge(
    tmp_path: Path, hmac_key: Path, monkeypatch
):
    """Each PC has its own key, so a row of another PC is signed again here.

    Until 2026-12-23 it was stored and refused, and a second PC never held
    the first one's credits. The trust is in the sealed channel.
    """
    path = tmp_path / "ledger.json"
    save_ledger(path, Ledger())
    peer = forged_credit("ac:from-the-other-pc")
    merged = {
        peer.entry_id: Record(
            id=peer.entry_id,
            fields={"entry": (to_json(peer), Hlc(1, 0, "pc"))},
        )
    }
    fake_sync_log(monkeypatch, merged=merged)

    sync_ledger(path, key_file=hmac_key, client=FakeSyncClient())
    balance = compute_balance(load_ledger(path, key_file=hmac_key))

    assert balance.credits == 1
    assert balance.discounted == 0


def test_syncing_an_unchanged_ledger_merges_nothing(
    tmp_path: Path, hmac_key: Path, monkeypatch
):
    """Re-syncing a ledger the remote already holds pulls in no new entries."""
    path = tmp_path / "ledger.json"
    save_ledger(path, ledger_with_credits(2, day=MONDAY, key_file=hmac_key))
    fake_sync_log(monkeypatch)

    result = sync_ledger(path, key_file=hmac_key, client=FakeSyncClient())

    assert result.merged_in == 0


def test_sync_quietly_swallows_anything(tmp_path: Path, monkeypatch, caplog):
    """Called from the lock's close path, where an exception would abort
    teardown and leave the screen grabbed."""

    def explode(*_args, **_kwargs):
        message = "boom"
        raise RuntimeError(message)

    monkeypatch.setattr("leetcode_guard._sync.sync_ledger", explode)

    with caplog.at_level(logging.ERROR):
        result = sync_quietly(tmp_path / "ledger.json")

    assert not result.pushed
    assert result.reason == "sync raised"


@pytest.mark.usefixtures("hmac_key")
def test_sync_quietly_passes_a_success_through(tmp_path: Path):
    """A non-raising sync's result comes back unchanged (here: no token)."""
    result = sync_quietly(tmp_path / "ledger.json", token_path=tmp_path / "absent")

    assert not result.pushed
    assert "no sync token" in result.reason


def test_the_encode_decode_pair_round_trips(hmac_key: Path):
    """These are handed to crdt_sync as callbacks, so nothing else exercises
    them -- but a mismatch would corrupt every device file."""
    log = records_from_ledger(ledger_with_credits(2, day=MONDAY, key_file=hmac_key))

    restored = decode_log(encode_log(log))

    assert set(restored) == set(log)


def test_a_present_token_builds_a_real_client(
    tmp_path: Path, hmac_key: Path, monkeypatch
):
    """Covers the branch that constructs GitHubSyncClient; the client itself is
    never called because the E2E open and sync_log are stubbed."""
    token = tmp_path / "sync_token"
    token.write_text("ghp_test", encoding="utf-8")
    path = tmp_path / "ledger.json"
    save_ledger(path, ledger_with_credits(1, day=MONDAY, key_file=hmac_key))
    fake_sync_log(monkeypatch)
    opened: list[object] = []

    def open_e2e(store: object, old: str, **_k: object) -> tuple[object, E2eLayout]:
        """Record the store the E2E layer wraps; never touch it."""
        opened.append(store)
        return MemoryRemote(), E2eLayout.of(old)

    monkeypatch.setattr(_sync, "open_encrypted_client", open_e2e)

    result = sync_ledger(path, token_path=token, key_file=hmac_key)

    assert result.pushed
    assert isinstance(opened[0], GitHubSyncClient)


def test_a_pc_with_the_shared_config_signs_in_to_firebase(
    tmp_path: Path, hmac_key: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """No token is asked for: the main PC had none and never synced."""
    path = tmp_path / "ledger.json"
    save_ledger(path, ledger_with_credits(1, day=MONDAY, key_file=hmac_key))
    config = tmp_path / "firebase.json"
    config.write_text("{}", encoding="utf-8")
    monkeypatch.setattr(_sync, "CONFIG_FILE", config)
    asked: list[str] = []

    def sign_in(app: str, *, timeout_seconds: float) -> MemoryRemote:
        del timeout_seconds
        asked.append(app)
        return MemoryRemote()

    monkeypatch.setattr(_sync, "sign_in", sign_in)

    result = sync_ledger(path, token_path=tmp_path / "absent", key_file=hmac_key)

    assert result.pushed
    assert asked == ["leetcode_guard"]


def test_a_sign_in_that_fails_is_reported_not_raised(
    tmp_path: Path, hmac_key: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """A broken Firebase leaves the gate as it would be offline."""
    config = tmp_path / "firebase.json"
    config.write_text("{}", encoding="utf-8")
    monkeypatch.setattr(_sync, "CONFIG_FILE", config)

    def _boom(*_args: object, **_kwargs: object) -> None:
        message = "no password"
        raise ConfigError(message)

    monkeypatch.setattr(_sync, "sign_in", _boom)

    result = sync_ledger(tmp_path / "ledger.json", key_file=hmac_key)

    assert not result.pushed
    assert "no password" in result.reason


def test_an_unreadable_key_means_no_sync(tmp_path: Path, missing_key: Path) -> None:
    """No row can be checked or signed, so nothing goes out or comes in."""
    remote = FakeSyncClient()

    result = sync_ledger(tmp_path / "ledger.json", key_file=missing_key, client=remote)

    assert not result.pushed
    assert "key is unreadable" in result.reason
    assert remote.writes == []
