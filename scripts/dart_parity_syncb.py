#!/usr/bin/env python3
"""Write what the Python sync modules answer, for the Dart port's tests.

No network and no real credentials: the backend is a dict, the passphrase and
the HMAC key are made up, and every path is in a temporary home.
"""

from __future__ import annotations

import base64
from datetime import datetime
import hashlib
import json
import logging
from pathlib import Path
import tempfile
from unittest import mock

from crdt_sync import (
    Argon2Params,
    E2eLayout,
    E2eLockedError,
    EncryptingStore,
    FileCredentialStore,
    FirebaseCredentials,
    RemoteSyncError,
    default_revs_path,
    merge_logs,
    open_encrypted_client,
    unlock_e2e,
)
from dart_parity_study import write_golden
from gatelock.log_integrity import compute_entry_hmac

from leetcode_guard import _e2e, _sync, _sync_merge, _sync_records, _sync_token
from leetcode_guard._ledger_io import load_ledger, save_ledger

_logger = logging.getLogger(__name__)

SECRET = b"secret"


def answer(call):
    """What ``call`` gives, or the name of the error it raises."""
    try:
        return {"ok": call()}
    except (ValueError, KeyError, TypeError) as error:
        _logger.warning("skipped: %r", error)
        return {"error": "skip"}
    except AttributeError as error:
        _logger.warning("raised: %r", error)
        return {"error": "raise"}


def row(entry_id, kind="credit", **more):
    """A stored ledger row."""
    return {
        "entry_id": entry_id,
        "kind": kind,
        "day": "2026-12-20",
        "created_at": "2026-12-20T10:11:12.345678+00:00",
        "amount": 1,
        "device": "pc",
        "detail": {"title_slug": "two-sum"},
        **more,
    }


def record(value, stamp="2026-12-20T10:11:12.345Z-0000-pc", rid=None, **more):
    """A sync record holding ``value``."""
    rid = rid or (value.get("entry_id", "x") if isinstance(value, dict) else "x")
    return {
        "id": rid,
        "fields": {"entry": [value, stamp]},
        "deleted": False,
        "deleted_hlc": None,
        **more,
    }


def log(*records):
    """The text of a device file."""
    return json.dumps({item["id"]: item for item in records})


TOKENS = [
    b"",
    b" \n\t",
    b"abc\n",
    b"  abc  \nsecond",
    b"abc\r\ndef",
    "abc def".encode(),
    "\x1c abc \x1cdef".encode(),
    "\ufeffabc".encode(),
    b"a b",
    b"\xff\xfe",
]

TIMES = [
    "2026-12-20T10:11:12.345678+00:00",
    "2026-12-20T10:11:12+01:00",
    "2026-12-20T10:11:12.5-03:30",
    "2026-12-20T10:11:12Z",
    "2026-12-20 10:11+0100",
    "2026-12-20T10+00",
    "2026-12-20T23:59:59.999999999+00:00",
    "2026-12-20T10:11:12,001+00:00:30",
    "1969-12-31T23:59:59.5+00:00",
    "2028-02-29T00:00:00+00:00",
    "2026-02-29T00:00:00+00:00",
    "2026-13-01T00:00:00+00:00",
    "2026-12-20T25:00:00+00:00",
    "2026-12-20T10:61:00+00:00",
    "0000-01-01T00:00:00+00:00",
    "yesterday",
    "",
    "None",
]

GOOD = record(row("ac:1"))
BROKEN_LOGS = [
    "",
    "not json",
    "[]",
    "null",
    '"text"',
    "{}",
    json.dumps({"a": 1}),
    json.dumps({"a": "fields"}),
    json.dumps({"a": {}}),
    json.dumps({"a": {"fields": []}}),
    json.dumps({"a": {"fields": None}}),
    log({**GOOD, "fields": {"entry": 3}}),
    log({**GOOD, "fields": {"entry": [1]}}),
    log({**GOOD, "fields": {"entry": [1, 2, 3]}}),
    log(record(row("ac:1"), stamp=5)),
    log(record(row("ac:1"), stamp="2026-12-20")),
    log(record(row("ac:1"), stamp="2026-02-30T10:11:12.345Z-0000-pc")),
    log(record(row("ac:1"), stamp="2026-12-20T10:11:12.345Z-zz-pc")),
    log(record(row("ac:1"), stamp="2026-12-20T10:11:12.345Z-0000")),
    log({key: value for key, value in GOOD.items() if key != "id"} | {"id": "a"}),
    json.dumps({"a": {"fields": {}, "deleted": False}}),
    json.dumps({"a": {"id": "a", "fields": {}}}),
    log({**GOOD, "deleted_hlc": "bad"}),
    log({**GOOD, "deleted_hlc": 4}),
    log({**GOOD, "deleted": 1, "deleted_hlc": "2026-12-21T00:00:00.000Z-000a-pc"}),
    log({**GOOD, "deleted": []}),
    log({**GOOD, "fields": {}}),
    log(record("not a row", rid="a")),
    log(record(row("ac:1", amount=1.0))),
    log(record(row("ac:1", amount=True))),
    log(record({"entry_id": "ac:1"}, rid="ac:1")),
    log(record(row("ac:1", hmac="forged", extra=[1, 2.5, "ż\U0001f600"]))),
    log(GOOD, record(row("ac:2"), deleted=True)),
    log(GOOD, {"id": "b"}),
]


def signed_ledger(home: Path, rows: list, tail: list) -> Path:
    """A ledger of signed ``rows`` followed by the unsigned ``tail``."""
    key = home / "key"
    key.write_bytes(SECRET)
    path = home / "ledger.json"
    stored = [{**item, "hmac": compute_entry_hmac(item, key_file=key)} for item in rows]
    path.write_text(json.dumps({"version": 1, "entries": stored + tail}))
    return path


SEEN = row("ac:1", "seen", amount=0, device="pc")
MERGES = [
    # nothing anywhere
    ([], [], []),
    # our rows only; the unsigned and the forged one stay here, unpublished
    ([row("ac:1"), row("charge:d", "charge", amount=-3)],
     [row("ac:8"), row("ac:9", hmac="00")], []),
    # another PC's rows come in, signed with our key; its copy of ours does not
    ([row("ac:1")], [],
     [log(record(row("ac:1", amount=9, device="laptop")),
          record(row("ac:2", device="laptop", hmac="theirs")))]),
    # the same row from two peers is taken once
    ([], [], [log(record(row("ac:2"))), log(record(row("ac:2")))]),
    # a credit replaces our seen marker, whatever the peers say after
    ([SEEN], [], [log(record(row("ac:1", device="laptop")))]),
    # a peer's seen marker never replaces our credit
    ([row("ac:1")], [], [log(record(SEEN, "1970-01-01T00:00:00.000Z-0000-pc"))]),
    # a peer's charge never replaces our marker
    ([SEEN], [], [log(record(row("ac:1", "charge"), "2027-01-01T00:00:00.000Z-0000-z"))]),
    # tombstones, rows without the field and unreadable rows are not imported
    ([row("ac:1")], [],
     [log(record(row("ac:1"), deleted=True), record(row("ac:2"), deleted=True),
          {**record(row("ac:3")), "fields": {}},
          record("junk", rid="ac:4"), record(row("ac:5", day=5)))]),
    # empty device and a broken time of our own
    ([row("ac:1", device="", created_at="when?")], [], []),
    # the key of the record is not the id of the entry
    ([row("ac:1")], [], [log(record(row("ac:1", device="x"), rid="other"))]),
]  # fmt: skip


def records_rows(home: Path) -> list:
    rows = []
    for number, data in enumerate(TOKENS):
        path = home / f"token{number}"
        path.write_bytes(data)
        rows.append(
            {
                "token": base64.b64encode(data).decode(),
                **answer(lambda path=path: _sync_token.read_sync_token(path)),
            }
        )
    for text in TIMES:
        entry = _sync_records.entries_from_records(
            _sync_records.decode_log(log(record(row("ac:1", created_at=text))))
        )[0]
        rows.append({"time": text, "stamp": _sync_records._hlc_for(entry).to_str()})
    for text in BROKEN_LOGS:

        def read(text=text):
            decoded = _sync_records.decode_log(text)
            entries = _sync_records.entries_from_records(decoded)
            return {
                "log": _sync_records.encode_log(decoded),
                "ids": [entry.entry_id for entry in entries],
            }

        rows.append({"peer": text, **answer(read)})
    for number, (ours, tail, peers) in enumerate(MERGES):
        folder = home / f"merge{number}"
        folder.mkdir()
        path = signed_ledger(folder, ours, tail)
        before = path.read_text()
        key = folder / "key"
        ledger = load_ledger(path, key_file=key)
        merged = _sync_records.records_from_ledger(_sync_merge.pushable(ledger))
        for peer in peers:
            merged = merge_logs(merged, _sync_records.decode_log(peer))
        taken = _sync_merge.take(
            ledger, _sync_records.entries_from_records(merged), key_file=key
        )
        save_ledger(path, ledger)
        rows.append(
            {
                "ledger": before,
                "peers": peers,
                "log": _sync_records.encode_log(merged),
                "taken": taken,
                "saved": path.read_text(),
            }
        )
    return rows


CHEAP = Argon2Params(memory_kib=8, iterations=1, parallelism=1)
PASSPHRASE = "made up passphrase"
OLD = "leetcode-guard-sync/devices"
LAYOUT = E2eLayout.of(OLD)

# Sealed once by the Dart port (``lib/guard/e2e.dart``), opened here.
DART_SEALED = {
    "leetcode-guard-sync/e2e": (
        '{"v":1,"kdf":"argon2id","salt":"nJc8FdaOSYOqIzgTHwzH7w==","m":8,"t":1,'
        '"p":1,"check":"cAJ/N5fr+6A0TrjihJ7wBYnDAAzvQ2HtGYR4QZ+vj98="}'
    ),
    "leetcode-guard-sync/devices-e2e/pc/ledger.json": (
        '{"v":1,"b":"AXahBEx77rIQrhpqLIOz0OO1VYQzdhhiqN32PvqznJbQYLJTzCJoeGXBSgn2At'
        '85oDZgOQtzBA6SUBYI/6FagjA="}'
    ),
}


class MemoryStore:
    """A sync backend in memory: path to text."""

    def __init__(self, files: dict | None = None) -> None:
        """Start with ``files``."""
        self.files = dict(files or {})

    def list_directory(self, path):
        """Names directly under ``path``."""
        start = f"{path}/"
        return sorted(
            {k[len(start) :].split("/")[0] for k in self.files if k.startswith(start)}
        )

    def get_file_text(self, path):
        """The text at ``path``."""
        return self.files.get(path)

    def put_file_text(self, path, text, *, message):
        """Keep ``text``."""
        del message
        self.files[path] = text

    def delete_file(self, path, *, message=""):
        """Drop ``path``."""
        del message
        self.files.pop(path, None)

    def can_access_remote(self):
        """Always."""
        return True

    def get_string_map(self, path):
        """The texts under ``path``."""
        start = f"{path}/"
        return {
            k[len(start) :]: v for k, v in self.files.items() if k.startswith(start)
        }


def plain(store, key):
    """What the sealed tree holds, opened."""
    view = EncryptingStore(store, key, LAYOUT)
    start = f"{LAYOUT.prefix}/"
    return {p: view.get_file_text(p) for p in store.files if p.startswith(start)}


def counted_bytes():
    """A stand-in for ``secrets.token_bytes`` that gives the same every run."""
    calls = iter(range(1, 250))
    return mock.patch("secrets.token_bytes", lambda size: bytes([next(calls)]) * size)


def opened(folder: Path, before: dict, passphrase, cached=None) -> dict:
    """One ``open_encrypted_client`` run on a store holding ``before``."""
    folder.mkdir()
    state = folder / "state"
    slug = hashlib.sha256(OLD.encode()).hexdigest()[:16]
    if cached is not None:
        state.mkdir()
        (state / f"e2e-{slug}.key").write_text(cached)
    store = MemoryStore(before)
    row = {"before": before, "passphrase": passphrase, "cached": cached}
    try:
        view, _ = open_encrypted_client(
            store, OLD, passphrase=passphrase, params=CHEAP, state_dir=state
        )
    except E2eLockedError as error:
        _logger.warning("locked: %s", error)
        return row | {"error": "locked"}
    except ValueError as error:
        _logger.warning("unreadable header: %s", error)
        return row | {"error": "header"}
    return row | {
        "key": (state / f"e2e-{slug}.key").read_text(),
        "memo": (state / f"e2e-{slug}.copied").read_text(),
        "after": store.files,
        "plain": plain(store, view.key),
    }


def e2e_rows(home: Path) -> list:
    old_log = log(record(row("ac:1", device="laptop", detail={"t": "żółć"})))
    old = {
        f"{OLD}/laptop/ledger.json": old_log,
        f"{default_revs_path(OLD)}/laptop": "r1",
        f"{default_revs_path(OLD)}/abc": "r2",
    }
    with counted_bytes():
        fresh = opened(home / "fresh", old, PASSPHRASE)
        header = {LAYOUT.e2e_path: fresh["after"][LAYOUT.e2e_path]}
        broken = {LAYOUT.e2e_path: "not a header"}
        key = fresh["key"]
        rows = [
            fresh,
            opened(home / "again", fresh["after"], "", key),
            opened(home / "upper", header, "", f" {key.upper()}\n"),
            opened(home / "stale", header, PASSPHRASE, "00" * 32),
            opened(home / "short", header, PASSPHRASE, "00"),
            opened(home / "nothex", header, PASSPHRASE, "zz" * 32),
            opened(home / "empty", header, ""),
            opened(home / "wrong", header, "not it"),
            opened(home / "stale-nopass", header, "", "00" * 32),
            opened(home / "gone", {}, "", key),
            opened(home / "broken", broken, PASSPHRASE),
            opened(home / "broken-cached", broken, PASSPHRASE, key),
        ]
    dart = MemoryStore(DART_SEALED)
    theirs = unlock_e2e(
        dart, path_prefix=LAYOUT.prefix, passphrase=PASSPHRASE, e2e_path=LAYOUT.e2e_path
    )
    rows.append({"dart": DART_SEALED, "plain": plain(dart, theirs)})
    secret = home / "password"
    for data in (None, b"", b"  pass word \n", b"\xef\xbb\xbfx\n"):
        if data is not None:
            secret.write_bytes(data)
        _e2e.PASSWORD_PATH = secret
        rows.append(
            {
                "file": None if data is None else base64.b64encode(data).decode(),
                "read": _e2e.read_passphrase(),
            }
        )
    return rows


EXPIRIES = [
    "2026-12-20T10:11:12+00:00",
    "2026-12-20T10:11:12.000007+00:00",
    "2026-12-20T10:11:12.345000+00:00",
    "1970-01-01T00:00:00+00:00",
]

SESSIONS = [
    "",
    "not json",
    "[]",
    "null",
    "{}",
    '{"id_token": "i", "refresh_token": "r"}',
    '{"id_token": "i", "refresh_token": "r", "expires_at": "soon"}',
    '{"id_token": "i", "refresh_token": "r", "expires_at": 4}',
    '{"id_token": "i", "refresh_token": "r", "expires_at": "2026-12-20T10:11:12Z"}',
    '{"id_token":"i","refresh_token":"r","expires_at":"2026-12-20T10:11+02:00","x":1}',
]


def session_rows(home: Path) -> list:
    """What Python writes into and reads from a session cache."""
    path = home / "app" / "firebase_auth.json"
    store = FileCredentialStore(path)
    rows = []
    for text in EXPIRIES:
        store.save(
            FirebaseCredentials(
                id_token="made-up-id \u017c",
                refresh_token="made-up-refresh",
                expires_at=datetime.fromisoformat(text),
            )
        )
        rows.append({"expires": text, "written": path.read_text()})
    for text in SESSIONS:
        path.write_text(text)
        read = store.load()
        rows.append({"cache": text, "read": None if read is None else read.to_json()})
    return rows


DEVICE = "11111111-1111-4111-8111-111111111111"


class DeadStore(MemoryStore):
    """A backend that refuses every call."""

    def get_file_text(self, path):
        """Refuse."""
        del path
        message = "refused"
        raise RemoteSyncError(message)


def peer_file(store, key, name, text, rev):
    """Another PC publishes ``text``, sealed, under ``name``."""
    view = EncryptingStore(store, key, LAYOUT)
    view.put_file_text(f"{LAYOUT.prefix}/{name}/ledger.json", text, message="m")
    store.files[f"{LAYOUT.revs_path}/{name}"] = rev


def synced(folder: Path, store, ledger: str, *, hmac_key=True) -> dict:
    """One ``sync_quietly`` run over ``store``."""
    path = folder / "ledger.json"
    path.write_text(ledger)
    state = folder / "sync_state-e2e.json"
    row_ = {
        "files": dict(store.files),
        "ledger": ledger,
        "state": state.read_text() if state.exists() else None,
        "hmac": hmac_key,
        "dead": isinstance(store, DeadStore),
    }
    key_file = folder / ("key" if hmac_key else "nokey")
    result = _sync.sync_quietly(path, key_file=key_file, client=store)
    return row_ | {
        "result": [result.pushed, result.record_count, result.merged_in],
        "reason": result.reason,
        "saved": path.read_text(),
        "state_after": state.read_text() if state.exists() else None,
        "revs": store.get_string_map(LAYOUT.revs_path),
        "after": dict(store.files),
    }


def sync_rows(home: Path) -> list:
    folder = home / "sync"
    folder.mkdir()
    ledger = signed_ledger(
        folder, [row("ac:1"), row("charge:d", "charge", amount=-3)], [row("ac:8")]
    ).read_text()
    (folder / ".device_id").write_text(f" {DEVICE}\n")
    (folder / "password").write_text(f"{PASSPHRASE}\n")
    _e2e.PASSWORD_PATH = folder / "password"
    _e2e.STATE_DIR = folder / "e2e"
    _e2e.PARAMS = CHEAP
    _sync.SYNC_STATE_FILE = folder / "sync_state.json"
    store = MemoryStore()
    rows = []
    with counted_bytes():
        key = unlock_e2e(
            store,
            path_prefix=LAYOUT.prefix,
            passphrase=PASSPHRASE,
            params=CHEAP,
            e2e_path=LAYOUT.e2e_path,
        )
        theirs = log(record(row("ac:2", device="laptop", hmac="theirs")))
        peer_file(store, key, "laptop", theirs, "r1")
        store.files[f"{LAYOUT.prefix}/garbage/ledger.json"] = "not sealed"
        peer_file(store, key, "broken", "not json", "r2")
        rows.append(synced(folder, store, ledger))
        rows.append(synced(folder, store, rows[-1]["saved"]))
        more = log(record(row("ac:3", device="laptop")))
        peer_file(store, key, "laptop", more, "r3")
        rows.append(synced(folder, store, rows[-1]["saved"]))
        rows.append(synced(folder, store, ledger, hmac_key=False))
        rows.append(synced(folder, DeadStore(store.files), ledger))
        peer_file(store, key, "bad", '{"a": {"fields": 3}}', "r4")
        rows.append(synced(folder, store, ledger))
        (folder / "password").write_text("")
        for cached in (folder / "e2e").glob("*.key"):
            cached.unlink()
        rows.append(synced(folder, store, ledger))
    for item in rows:
        sealed_store = MemoryStore(item.pop("after"))
        item["plain"] = plain(sealed_store, key)
    rows[0]["key"] = key.master.hex()
    return rows


def main() -> None:
    """Write every golden of the group."""
    logging.disable(logging.CRITICAL)
    with tempfile.TemporaryDirectory() as folder:
        write_golden("syncb_records", records_rows(Path(folder)))
        write_golden("syncb_e2e", e2e_rows(Path(folder)))
        write_golden("syncb_sessions", session_rows(Path(folder)))
        write_golden("syncb_sync", sync_rows(Path(folder)))


if __name__ == "__main__":
    main()
