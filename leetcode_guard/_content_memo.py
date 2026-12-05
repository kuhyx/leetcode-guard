"""Memo of work derived from a file's bytes and the HMAC key's bytes.

The lock's poll re-read the 1.2 MB pool cache twice and re-verified every
tutor-ledger row (~2,300 HMACs) on the Tk thread each tick: ~100 ms of CPU that
stretched past 1 s on a loaded host (``perf.slow: slow wait: tk.mainloop``,
c890f31a). The files almost never change, so the parse and the verification are
remembered, keyed on a digest of the file's *bytes* and of the key's bytes: an
edited row, a rewritten file or a rotated key is a different key, never a stale
hit (a stat-based key could miss a same-size rewrite inside one mtime tick).
"""

from __future__ import annotations

import hashlib
import logging
import threading
from typing import TYPE_CHECKING, Final

from gatelock import log_integrity

if TYPE_CHECKING:
    from pathlib import Path

_logger: Final = logging.getLogger(__name__)

_MAX_ENTRIES: Final = 8
"""Entries kept per memo: the live files, plus a superseded generation or two."""


def digest(data: bytes) -> str:
    """Hex digest of ``data``."""
    return hashlib.sha256(data).hexdigest()


def key_digest(key_file: Path | None) -> str:
    """Digest of the HMAC key's bytes; ``"unreadable"`` when it cannot be read.

    Read fresh on every call, like ``gatelock.log_integrity`` does, so a key
    swapped under a running lock is honoured on the next poll.
    """
    target = key_file if key_file is not None else log_integrity.DEFAULT_HMAC_KEY_FILE
    try:
        return digest(target.read_bytes())
    except OSError:
        _logger.warning("cannot read the HMAC key %s", target)
        return "unreadable"


def file_digest(path: Path) -> str | None:
    """Digest of ``path``'s bytes, or ``None`` when it cannot be read."""
    try:
        return digest(path.read_bytes())
    except OSError:
        _logger.warning("cannot read %s; going without the memo", path)
        return None


class ContentMemo[T]:
    """A small, thread-safe, bounded map from a content key to a result."""

    def __init__(self) -> None:
        """Start empty."""
        self._items: dict[tuple[object, ...], T] = {}
        self._lock = threading.Lock()

    def get(self, key: tuple[object, ...]) -> T | None:
        """The remembered result for ``key``, or ``None``."""
        with self._lock:
            return self._items.get(key)

    def put(self, key: tuple[object, ...], value: T) -> None:
        """Remember ``value``; the oldest entry goes past the bound."""
        with self._lock:
            self._items.pop(key, None)
            self._items[key] = value
            while len(self._items) > _MAX_ENTRIES:
                del self._items[next(iter(self._items))]

    def clear(self) -> None:
        """Forget everything (tests)."""
        with self._lock:
            self._items.clear()
