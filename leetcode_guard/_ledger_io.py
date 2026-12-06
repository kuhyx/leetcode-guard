"""Reading and writing the ledger file.

The load path follows ``gatelock.EscapeTracker.load()``'s structure -- missing
file is empty, corrupt file is empty plus a loud warning, every entry verified
and every problem reported -- with one rule inherited exactly:

**An entry that fails verification is kept in the file, never dropped.**

Whether it is *counted* is a separate decision, and the one place the two
designs diverge. See :mod:`leetcode_guard._balance`.
"""

from __future__ import annotations

from dataclasses import dataclass, field, replace
import json
import logging
import threading
from typing import TYPE_CHECKING, Final

from leetcode_guard._atomic_json import write_json
from leetcode_guard._content_memo import ContentMemo, digest, key_digest
from leetcode_guard._ledger import (
    CREDIT,
    SEEN,
    LedgerEntry,
    from_json,
    key_available,
    to_json,
    verify,
)
from leetcode_guard._push_trigger import request_push

if TYPE_CHECKING:
    from pathlib import Path

_logger: Final = logging.getLogger(__name__)

_VERSION: Final = 1

_SAVE_LOCK: Final = threading.RLock()
"""One writer at a time, and the read-merge-write inside it (:func:`save_ledger`)."""

_SHARED: Final[set[Path]] = set()
"""Ledger files two threads of this process save copies of (:func:`share`)."""


def share(path: Path) -> None:
    """Mark ``path`` as saved from two copies at once: the lock's worker and Tk.

    From then on :func:`save_ledger` keeps rows the file holds and the saving
    copy lacks. Any other file is overwritten with exactly what is passed, as
    before; a fixture or a repair tool may rely on that.
    """
    _SHARED.add(path)


_VERDICTS: ContentMemo[tuple[bool | None, ...]] = ContentMemo()
"""Per-row verdicts by (file digest, key digest), ``None`` for an unparsable row.

The lock's poll loads the ledger and ``difficulty.json`` on the Tk thread every
tick; re-verifying every row each time was the bulk of what was left of its CPU
after the pool and tutor-ledger memos (c890f31a). The verdict is a function of
the file's bytes and the key's bytes, so those are the memo's key."""


@dataclass
class Ledger:
    """Every entry, plus what could be established about their integrity."""

    entries: dict[str, LedgerEntry] = field(default_factory=dict)
    tampered: int = 0
    """Entries whose signature failed against a **readable** key. Real
    evidence of editing, not an infrastructure problem."""

    integrity_ok: bool = True
    """Whether the HMAC key could be read at all. ``False`` means every
    signature check was meaningless, so verdicts based on them must not be
    trusted in either direction."""

    unparsable: int = 0
    """Rows that could not be read as entries. Reported, never silently zero."""

    def has(self, entry_id: str) -> bool:
        """Whether an entry with this id is already recorded."""
        return entry_id in self.entries

    def of_kind(self, kind: str) -> list[LedgerEntry]:
        """Every entry of one kind."""
        return [entry for entry in self.entries.values() if entry.kind == kind]


def solved_slugs(ledger: Ledger) -> frozenset[str]:
    """Every problem this device has recorded as solved, from the ledger alone.

    Independent of the LeetCode session, which is the whole point: cookies
    expire about every two weeks with no refresh flow, and the pool query is
    public, so an expired session yields a full problem list whose ``status``
    is uniformly ``null``. That silently disables LeetCode's own solved-filter
    while the surface still claims to be filtering. The ledger needs no
    cookies and no network, so it keeps working across that failure.

    Both ``CREDIT`` and ``SEEN`` carry a ``title_slug`` and both mean solved:
    ``SEEN`` is a submission that predates the gate, not one that failed. Keyed
    on ``kind`` rather than an ``ac:`` id prefix so the id format stays free to
    change. This is a filtering judgement only -- ``SEEN`` is still worth zero
    credits, and nothing here touches the balance.

    Returns:
        The slugs, as a **lower bound**: the ledger only ever saw the handful
        of submissions the recent-AC feed returns, so this means "solved and
        recorded here", never "everything you have ever solved".
    """
    slugs = set()
    for entry in ledger.entries.values():
        if entry.kind not in {CREDIT, SEEN}:
            # charge/bootstrap entries carry no title_slug at all.
            continue
        slug = entry.detail.get("title_slug")
        if slug:
            slugs.add(slug)
    return frozenset(slugs)


def load_ledger(path: Path, *, key_file: Path | None = None) -> Ledger:
    """Read the ledger, verifying every entry.

    Never raises. An unreadable ledger has to degrade to an empty one rather
    than abort, but note what that costs: an empty ledger is a zero balance, so
    a corrupt file locks rather than unlocks. That is the correct direction to
    fail, and it is why every corruption path here logs loudly enough to
    diagnose from the journal.
    """
    ledger = Ledger(integrity_ok=key_available(key_file=key_file))
    if not ledger.integrity_ok:
        _logger.warning(
            "HMAC key at %s is unreadable -- ledger integrity checking is OFF",
            key_file,
        )

    if not path.exists():
        return ledger

    try:
        data = path.read_bytes()
        raw = json.loads(data)
    except OSError, ValueError:
        # .exception() already attaches the traceback, so the exception object
        # must not also be interpolated into the message.
        _logger.exception("ledger at %s is unreadable -- treating it as empty", path)
        return ledger

    rows = raw.get("entries") if isinstance(raw, dict) else None
    if not isinstance(rows, list):
        _logger.error("ledger at %s has no entries array -- treating it as empty", path)
        return ledger

    memo_key = (digest(data), key_digest(key_file))
    known = _VERDICTS.get(memo_key) if ledger.integrity_ok else None
    seen: list[bool | None] = []
    for index, row in enumerate(rows):
        entry = from_json(row)
        if entry is None:
            ledger.unparsable += 1
            _logger.error("ledger at %s holds an unreadable entry: %r", path, row)
            seen.append(None)
            continue
        verdict = known[index] if known is not None and index < len(known) else None
        if verdict is None:
            checked = _with_verification(entry, ledger=ledger, key_file=key_file)
        else:
            checked = _with_verdict(entry, verified=verdict, ledger=ledger)
        seen.append(checked.verified)
        ledger.entries[checked.entry_id] = checked
    if ledger.integrity_ok and known is None:
        _VERDICTS.put(memo_key, tuple(seen))

    if ledger.tampered:
        _logger.error(
            "%d ledger entries failed their signature check -- they are kept on "
            "disk and reported, and forged credits will not be counted",
            ledger.tampered,
        )
    return ledger


def _with_verdict(
    entry: LedgerEntry,
    *,
    verified: bool,
    ledger: Ledger,
) -> LedgerEntry:
    """Attach a remembered verdict, counting tampering as a fresh check would."""
    if not verified:
        ledger.tampered += 1
    return replace(entry, detail=dict(entry.detail), verified=verified)


def _with_verification(
    entry: LedgerEntry, *, ledger: Ledger, key_file: Path | None
) -> LedgerEntry:
    """Attach a verification verdict, counting genuine tampering."""
    if not ledger.integrity_ok:
        return entry
    verified = verify(entry, key_file=key_file)
    if not verified:
        ledger.tampered += 1
    return replace(entry, detail=dict(entry.detail), verified=verified)


def _rows_on_disk_only(path: Path, known: set[str]) -> list[object]:
    """Rows in the file whose ``entry_id`` the in-memory ledger does not hold.

    The ledger is append-only, so a row on disk that this copy lacks was added
    by another holder of the same file (the lock's poll worker saves a private
    copy while the Tk thread saves its own). Writing the file from one copy
    alone would drop that row for good. Rows without a string ``entry_id`` are
    not kept: they were never part of an in-memory ledger either.
    """
    try:
        raw = json.loads(path.read_bytes())
    except OSError, ValueError:
        _logger.warning("could not read %s to keep the other copy's rows", path)
        return []
    rows = raw.get("entries") if isinstance(raw, dict) else None
    if not isinstance(rows, list):
        return []
    return [
        row
        for row in rows
        if isinstance(row, dict)
        and isinstance(row.get("entry_id"), str)
        and row["entry_id"] not in known
    ]


def snapshot(ledger: Ledger) -> Ledger:
    """A private copy a worker thread may append to while the Tk thread reads.

    ``dict.copy`` is one atomic step under the GIL, so no lock is needed even
    while the other thread appends. Entries are never mutated, only added.
    """
    return Ledger(
        entries=ledger.entries.copy(),
        tampered=ledger.tampered,
        integrity_ok=ledger.integrity_ok,
        unparsable=ledger.unparsable,
    )


def save_ledger(path: Path, ledger: Ledger) -> bool:
    """Persist the ledger atomically.

    Under one process-wide lock. For a file marked by :func:`share`, rows the file holds
    and ``ledger`` lacks are kept (:func:`_rows_on_disk_only`): the poll worker
    and the Tk thread each save their own copy, and neither may drop the
    other's rows.

    Returns:
        Whether the write succeeded. Reported rather than raised, because the
        caller is usually a lock window mid-unlock.
    """
    with _SAVE_LOCK:
        rows: list[object] = [to_json(entry) for entry in ledger.entries.values()]
        if path in _SHARED and path.exists():
            rows += _rows_on_disk_only(path, set(ledger.entries))
        payload = {"version": _VERSION, "entries": rows}
        try:
            write_json(path, payload, indent=2)
        except OSError:
            _logger.exception("could not write the ledger to %s", path)
            return False
    # Every ledger change republishes the status app's snapshot. A detached
    # request that cannot wait or raise -- and that imports nothing of the
    # snapshot, so nothing on this path can ever read it.
    request_push(path)
    return True


def append(ledger: Ledger, entries: list[LedgerEntry]) -> int:
    """Add entries that are not already present.

    Returns:
        How many were actually new. Existing ids are left untouched -- the
        ledger is append-only, and re-writing an entry would let a later run
        change the ``day`` a credit was earned on.
    """
    added = 0
    for entry in entries:
        if ledger.has(entry.entry_id):
            continue
        ledger.entries[entry.entry_id] = entry
        added += 1
    return added
