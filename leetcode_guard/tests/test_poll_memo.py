"""The poll's file work is remembered by content, never by timestamp (c890f31a).

The lock's poll parsed the 1.2 MB pool cache twice and re-verified every tutor
ledger row on the Tk thread each tick. Both are now remembered by the digest of
the file's bytes and the key's bytes. These tests pin both halves: an unchanged
file costs no parse and no HMAC, and any change in the bytes (a rewrite of the
same size included) or in the key is a miss.
"""

from __future__ import annotations

from datetime import datetime
import logging
from typing import TYPE_CHECKING

import pytest

from leetcode_guard import _ledger_io, _pool_cache, _tutor_signed
from leetcode_guard._pool_cache import read_cache, write_cache
from leetcode_guard.tests._forgery_fixtures import reload_with_forgery
from leetcode_guard.tests._ledger_fixtures import MONDAY, ledger_with_credits
from leetcode_guard.tests._tutor_fixtures import teaching_row, write_tutor
from leetcode_guard.tests.test_pool_cache import make_pool

if TYPE_CHECKING:
    from pathlib import Path

NOON = datetime(2026, 11, 22, 12, 0).astimezone()


@pytest.fixture(autouse=True)
def _fresh_memos():
    _pool_cache._READS.clear()
    _tutor_signed._VERDICTS.clear()


def test_an_unchanged_pool_file_is_parsed_once(
    tmp_path: Path, hmac_key: Path, monkeypatch: pytest.MonkeyPatch
):
    """The second read is the same object, with no parse."""
    path = tmp_path / "pool.json"
    write_cache(path, make_pool(), key_file=hmac_key)
    first = read_cache(path, key_file=hmac_key)
    parses: list[Path] = []
    real = _pool_cache._parse_cache
    monkeypatch.setattr(
        _pool_cache,
        "_parse_cache",
        lambda p, k: parses.append(p) or real(p, k),
    )

    second = read_cache(path, key_file=hmac_key)

    assert second is first
    assert first is not None
    assert first.verified
    assert not parses


def test_a_same_size_rewrite_is_a_miss(tmp_path: Path, hmac_key: Path):
    """Stat could not tell these apart inside one mtime tick; the bytes can."""
    path = tmp_path / "pool.json"
    write_cache(path, make_pool(fetched_at=1000.0), key_file=hmac_key)
    before = read_cache(path, key_file=hmac_key)
    write_cache(path, make_pool(fetched_at=2000.0), key_file=hmac_key)

    after = read_cache(path, key_file=hmac_key)

    assert before is not None
    assert after is not None
    assert (before.fetched_at, after.fetched_at) == (1000.0, 2000.0)


def test_a_new_key_re_verifies_the_pool(tmp_path: Path, hmac_key: Path):
    """The same bytes under another key are unverified, not a stale hit."""
    path = tmp_path / "pool.json"
    write_cache(path, make_pool(), key_file=hmac_key)
    other = tmp_path / "other.key"
    other.write_bytes(b"x" * 32)

    verified = read_cache(path, key_file=hmac_key)
    foreign = read_cache(path, key_file=other)

    assert verified is not None
    assert verified.verified
    assert foreign is not None
    assert not foreign.verified


def test_a_bad_file_is_never_remembered(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
):
    """A corrupt file warns on every read, as before."""
    path = tmp_path / "pool.json"
    path.write_text("{not json", encoding="utf-8")

    with caplog.at_level(logging.WARNING):
        assert read_cache(path) is None
        assert read_cache(path) is None

    assert caplog.text.count("unreadable") == 2


def test_tutor_rows_are_verified_once_per_content(
    hmac_key: Path, monkeypatch: pytest.MonkeyPatch
):
    """An unchanged ledger costs no HMAC the second time."""
    write_tutor(
        "ledger.json", [teaching_row("s-m12", 12, ended=NOON, key_file=hmac_key)]
    )
    assert signed_ids(hmac_key) == ["s-m12"]
    checks: list[object] = []
    real = _tutor_signed.verify_entry_hmac
    monkeypatch.setattr(
        _tutor_signed,
        "verify_entry_hmac",
        lambda row, **kw: checks.append(row) or real(row, **kw),
    )

    assert signed_ids(hmac_key) == ["s-m12"]
    assert not checks


def signed_ids(key: Path) -> list[object]:
    """The entry ids ``signed_rows`` keeps."""
    rows = _tutor_signed.signed_rows("ledger.json", key_file=key)
    assert rows is not None
    return [row["entry_id"] for row in rows]


def test_an_edit_is_caught_even_when_the_file_is_the_same_size(hmac_key: Path):
    """The forged row fails after a verified read of the same-size original."""
    good = teaching_row("s-m12", 12, ended=NOON, key_file=hmac_key)
    write_tutor("ledger.json", [good])
    assert signed_ids(hmac_key) == ["s-m12"]
    forged = teaching_row("s-m12", 12, ended=NOON, key_file=hmac_key)
    detail = forged["detail"]
    assert isinstance(detail, dict)
    detail["minutes"] = 99
    write_tutor("ledger.json", [forged])

    assert signed_ids(hmac_key) == []


def test_the_warning_is_replayed_on_a_cached_read(
    hmac_key: Path, caplog: pytest.LogCaptureFixture
):
    """A planted row warns on every read, not just the first."""
    write_tutor("ledger.json", ["not a row"])

    with caplog.at_level(logging.WARNING):
        signed_ids(hmac_key)
        signed_ids(hmac_key)

    assert caplog.text.count("1 unverified rows ignored") == 2


def test_strict_and_lenient_reads_do_not_share_a_verdict(hmac_key: Path):
    """``strict`` turns a bad row into "cannot check"; the memo keeps them apart."""
    write_tutor("module_state.json", ["not a row"])

    lenient = _tutor_signed.signed_rows("module_state.json", key_file=hmac_key)
    strict = _tutor_signed.signed_rows(
        "module_state.json", key_file=hmac_key, strict=True
    )

    assert lenient == []
    assert strict is None


def test_an_unchanged_ledger_is_verified_once_and_forgery_still_counts(
    tmp_path: Path, hmac_key: Path, monkeypatch: pytest.MonkeyPatch
):
    """The second load re-verifies nothing but reports the same tampering."""
    _ledger_io._VERDICTS.clear()
    reload_with_forgery(tmp_path, hmac_key)
    calls: list[object] = []
    real = _ledger_io.verify
    monkeypatch.setattr(
        _ledger_io, "verify", lambda e, **kw: calls.append(e) or real(e, **kw)
    )

    again = _ledger_io.load_ledger(tmp_path / "ledger.json", key_file=hmac_key)

    assert not calls
    assert again.tampered == 1
    assert again.entries["ac:forged"].verified is False
    assert [e.verified for e in again.entries.values()].count(True) == 1


def test_an_edited_ledger_row_is_re_verified(tmp_path: Path, hmac_key: Path):
    """Editing a verified row after a cached load fails it on the next load."""
    _ledger_io._VERDICTS.clear()
    ledger = ledger_with_credits(2, day=MONDAY, key_file=hmac_key)
    path = tmp_path / "ledger.json"
    _ledger_io.save_ledger(path, ledger)
    assert _ledger_io.load_ledger(path, key_file=hmac_key).tampered == 0
    text = path.read_text(encoding="utf-8")
    path.write_text(text.replace('"amount": 1', '"amount": 9', 1), encoding="utf-8")

    assert _ledger_io.load_ledger(path, key_file=hmac_key).tampered == 1
