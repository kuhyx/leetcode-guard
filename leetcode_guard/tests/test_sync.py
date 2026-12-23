"""Tests for cross-device ledger sync.

The property that matters most is not that sync works -- it is that sync is
never load-bearing. A dead token, a 500 from GitHub, or a malformed remote file
must all leave the gate behaving exactly as it would offline.
"""

from __future__ import annotations

import logging
from typing import TYPE_CHECKING

from crdt_sync import GitHubSyncError, Hlc, Record

from leetcode_guard._ledger import LedgerEntry, to_json
from leetcode_guard._ledger_io import Ledger, append, load_ledger, save_ledger
from leetcode_guard._sync import (
    entries_from_records,
    records_from_ledger,
    sync_ledger,
)
from leetcode_guard._sync_token import read_sync_token
from leetcode_guard.tests._ledger_fixtures import (
    MONDAY,
    NOW,
    ledger_with_credits,
)
from leetcode_guard.tests._memory_remote import MemoryRemote

if TYPE_CHECKING:
    from pathlib import Path


class FakeSyncClient(MemoryRemote):
    """Stands in for GitHubSyncClient without touching the network.

    An in-memory remote, so the real E2E unlock runs in front of the stubbed
    ``sync_log``.
    """


def fake_sync_log(monkeypatch, merged: dict | None = None, error=None) -> dict:
    """Replace crdt_sync.sync_log with a recorder."""
    seen: dict = {}

    def stub(target, local_log, codec, revisions=None):
        seen["local"] = local_log
        seen["target"] = target
        seen["codec"] = codec
        seen["revisions"] = revisions
        if error is not None:
            raise error
        return merged if merged is not None else local_log

    monkeypatch.setattr("leetcode_guard._sync.sync_log", stub)
    return seen


def test_a_missing_token_disables_sync_without_complaint(tmp_path: Path):
    """A missing token file reads as no token, so sync is off."""
    assert read_sync_token(tmp_path / "absent") is None


def test_an_empty_token_is_refused(tmp_path: Path, caplog):
    """A whitespace-only token file is treated as no token."""
    path = tmp_path / "sync_token"
    path.write_text("   \n", encoding="utf-8")

    with caplog.at_level(logging.WARNING):
        assert read_sync_token(path) is None


def test_an_unreadable_token_is_refused(tmp_path: Path):
    """A token path that cannot be read as a file yields no token."""
    path = tmp_path / "sync_token"
    path.mkdir()

    assert read_sync_token(path) is None


def test_a_token_is_read_and_never_logged(tmp_path: Path, caplog):
    """The token value is returned stripped and never appears in any log record."""
    path = tmp_path / "sync_token"
    path.write_text("ghp_secretvalue\n", encoding="utf-8")

    with caplog.at_level(logging.DEBUG):
        token = read_sync_token(path)

    assert token == "ghp_secretvalue"
    assert not any("ghp_secretvalue" in record.message for record in caplog.records)


def test_one_record_per_entry_never_a_running_total(hmac_key: Path):
    """A `balance` field would be last-write-wins and two devices would clobber
    each other's totals."""
    ledger = ledger_with_credits(3, day=MONDAY, key_file=hmac_key)

    log = records_from_ledger(ledger)

    assert len(log) == 3
    assert set(log) == set(ledger.entries)
    assert "balance" not in log


def test_the_clock_stamp_is_derived_from_the_entry_not_the_wall_clock(hmac_key: Path):
    """So re-pushing an unchanged ledger is byte-identical and produces no repo
    churn."""
    ledger = ledger_with_credits(2, day=MONDAY, key_file=hmac_key)

    first = records_from_ledger(ledger)
    second = records_from_ledger(ledger)

    for entry_id, record in first.items():
        assert record.fields["entry"][1] == second[entry_id].fields["entry"][1]


def test_an_unparsable_created_at_still_gets_a_deterministic_stamp(caplog):
    """A bad created_at gets a zero wall-time stamp and a warning."""
    ledger = Ledger()
    append(ledger, [LedgerEntry("ac:1", "credit", "2026-08-10", "not-a-time", 1)])

    with caplog.at_level(logging.WARNING):
        log = records_from_ledger(ledger)

    assert log["ac:1"].fields["entry"][1].wall_time_ms == 0
    assert any("unparsable created_at" in record.message for record in caplog.records)


def test_records_round_trip_back_into_entries(hmac_key: Path):
    """Converting a ledger to records and back keeps every entry id."""
    ledger = ledger_with_credits(2, day=MONDAY, key_file=hmac_key)

    restored = entries_from_records(records_from_ledger(ledger))

    assert {entry.entry_id for entry in restored} == set(ledger.entries)


def test_a_tombstoned_record_is_not_imported(hmac_key: Path):
    """Ledger entries are never deleted locally, so a tombstone came from
    elsewhere -- honour it by not importing rather than by deleting ours."""
    ledger = ledger_with_credits(1, day=MONDAY, key_file=hmac_key)
    log = records_from_ledger(ledger)
    only = next(iter(log))
    log[only] = Record(id=only, fields=log[only].fields, deleted=True)

    assert entries_from_records(log) == []


def test_a_record_with_no_payload_is_skipped(caplog):
    """A record without an entry field imports nothing."""
    log = {"x": Record(id="x", fields={})}

    with caplog.at_level(logging.WARNING):
        assert entries_from_records(log) == []


def test_a_record_that_is_not_an_entry_is_skipped(caplog):
    """A record whose payload is not a ledger entry imports nothing."""
    log = {"x": Record(id="x", fields={"entry": ({"junk": 1}, Hlc(0, 0, "pc"))})}

    with caplog.at_level(logging.WARNING):
        assert entries_from_records(log) == []


def test_no_token_means_sync_is_simply_off(tmp_path: Path, hmac_key: Path):
    """Without a token sync reports it did not push and says why."""
    path = tmp_path / "ledger.json"
    save_ledger(path, ledger_with_credits(1, day=MONDAY, key_file=hmac_key))

    result = sync_ledger(path, token_path=tmp_path / "absent", key_file=hmac_key)

    assert not result.pushed
    assert "no sync token" in result.reason


def test_a_successful_sync_reports_what_it_did(
    tmp_path: Path, hmac_key: Path, data_dir: Path, monkeypatch
):
    """A successful sync reports the push, the record count and its target.

    The folder it writes is this PC's own: with the one name "pc" on every
    PC each wrote over the other's file and read none (the Yoga, 2026-12-23).
    """
    path = tmp_path / "ledger.json"
    save_ledger(path, ledger_with_credits(2, day=MONDAY, key_file=hmac_key))
    seen = fake_sync_log(monkeypatch)

    result = sync_ledger(path, key_file=hmac_key, client=FakeSyncClient())

    assert result.pushed
    assert result.record_count == 2
    own_id = (data_dir / ".device_id").read_text(encoding="utf-8").strip()
    assert seen["target"].device_id == own_id != "pc"
    assert seen["codec"].filename == "ledger.json"
    assert seen["target"].path_prefix == "leetcode-guard-sync/devices-e2e"
    assert seen["revisions"].revs_path == "leetcode-guard-sync/revs-e2e"


def test_a_github_failure_is_reported_not_raised(
    tmp_path: Path, hmac_key: Path, monkeypatch, caplog
):
    """Sync must never be able to keep the lock shut."""
    path = tmp_path / "ledger.json"
    save_ledger(path, ledger_with_credits(1, day=MONDAY, key_file=hmac_key))
    fake_sync_log(monkeypatch, error=GitHubSyncError("500 from GitHub"))

    with caplog.at_level(logging.WARNING):
        result = sync_ledger(path, key_file=hmac_key, client=FakeSyncClient())

    assert not result.pushed
    assert "500 from GitHub" in result.reason


def test_remote_entries_are_merged_into_the_local_ledger(
    tmp_path: Path, hmac_key: Path, monkeypatch
):
    """A row only the remote has is saved here, signed with this PC's key."""
    path = tmp_path / "ledger.json"
    save_ledger(path, ledger_with_credits(1, day=MONDAY, key_file=hmac_key))
    remote_entry = LedgerEntry(
        "ac:from-phone", "credit", "2026-08-10", NOW.isoformat(), 1, device="phone"
    )
    merged = {
        "ac:from-phone": Record(
            id="ac:from-phone",
            fields={"entry": (to_json(remote_entry), Hlc(1, 0, "phone"))},
        )
    }
    fake_sync_log(monkeypatch, merged=merged)

    result = sync_ledger(path, key_file=hmac_key, client=FakeSyncClient())

    assert result.merged_in == 1
    taken = load_ledger(path, key_file=hmac_key).entries["ac:from-phone"]
    assert taken.verified
    assert taken.device == "phone"
