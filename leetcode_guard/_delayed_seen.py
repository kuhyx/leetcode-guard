"""``delayed_checks_seen.json``: what was offered as a delayed check, and when it was solved.

The report the tutor's post-mortem reads, so that a solve of a delayed check is
told apart from a fresh one-shot. Deliberately NOT in ``attempts.json`` (its
shape stays as it is) and NOT signed: it is display data, written by the
harvester's fenced ``delayed_line`` only, never by ``--status`` or the MCP
server (those are read-only).

Shape (``version`` 1; times are unix seconds, floats)::

    {
        "version": 1,
        "checks": {
            "<title-slug>": {
                "kind": "requeue" | "twin",
                "unit": "<curriculum unit or tutor module>",
                "offered_at": 1795890804.38,
                "accepted_submission_id": "2205341679" | null,
                "solved_at": 1795999999.0 | null,
            }
        },
    }

``offered_at`` is when the check became visible: the moment the last gate card
got its qualifying review (``requeue``), or the ``keep`` problem's accepted
time plus 7 days (``twin``). ``accepted_submission_id`` and ``solved_at`` come
from the signed ledger's credit (``ac:<id>``, ``submitted_at``) for the first
accepted submission at or after ``offered_at``; both are ``null`` until then. A
tutor that finds a slug here with ``solved_at`` set treats that solve as a
delayed check, not a fresh one-shot.

Read fail-open: a missing or malformed file is an empty record (WARNING when
malformed), never an exception. Display-only, like the rest of the delayed
checks (``test_display_only_imports.py``).
"""

from __future__ import annotations

from contextlib import contextmanager
from dataclasses import asdict, dataclass
import fcntl
import logging
from typing import TYPE_CHECKING, Final

from leetcode_guard import _constants
from leetcode_guard._atomic_json import write_json
from leetcode_guard._read_json import MISSING, read_json

if TYPE_CHECKING:
    from collections.abc import Iterator, Mapping
    from pathlib import Path

_logger: Final = logging.getLogger(__name__)

_VERSION: Final = 1
DELAYED_SEEN_FILE: Final = _constants.DATA_DIR / "delayed_checks_seen.json"
"""Rebound by the test fixture; read as a module attribute, at call time."""
_KINDS: Final = frozenset({"requeue", "twin"})


@dataclass(frozen=True)
class Seen:
    """One recorded delayed check."""

    kind: str
    unit: str
    offered_at: float
    accepted_submission_id: str | None = None
    solved_at: float | None = None


def _number(value: object) -> float | None:
    """``value`` as a float when it is a real number, else ``None``."""
    if isinstance(value, bool) or not isinstance(value, int | float):
        return None
    return float(value)


def _row(row: object) -> Seen | None:
    """One record, or ``None`` for anything not exactly the shape written."""
    if not isinstance(row, dict):
        return None
    offered = _number(row.get("offered_at"))
    kind, unit = row.get("kind"), row.get("unit")
    accepted = row.get("accepted_submission_id")
    if offered is None or kind not in _KINDS or not isinstance(unit, str):
        return None
    if accepted is not None and not isinstance(accepted, str):
        return None
    return Seen(
        kind=str(kind),
        unit=unit,
        offered_at=offered,
        accepted_submission_id=accepted,
        solved_at=_number(row.get("solved_at")),
    )


def read_seen(path: Path | None = None) -> dict[str, Seen]:
    """Every readable record by slug; ``{}`` when absent or malformed."""
    target = DELAYED_SEEN_FILE if path is None else path
    document = read_json(
        target, _logger, "delayed checks record %s unreadable, ignored: %s", target
    )
    if document is MISSING:
        return {}
    checks = document.get("checks") if isinstance(document, dict) else None
    if not isinstance(checks, dict):
        _logger.warning("delayed checks record %s has no checks, ignored", target)
        return {}
    found: dict[str, Seen] = {}
    for slug, raw in checks.items():
        row = _row(raw)
        if row is None:
            _logger.warning(
                "delayed checks record %s: %s malformed, ignored", target, slug
            )
        elif isinstance(slug, str):
            found[slug] = row
    return found


@contextmanager
def locked(path: Path | None = None) -> Iterator[None]:
    """Hold an exclusive ``flock`` for a read-modify-write of the record."""
    target = DELAYED_SEEN_FILE if path is None else path
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.with_suffix(".lock").open("a+") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(handle, fcntl.LOCK_UN)


def write_seen(records: Mapping[str, Seen], path: Path | None = None) -> None:
    """Atomically replace the record. Raises ``OSError`` like ``write_json``."""
    target = DELAYED_SEEN_FILE if path is None else path
    payload = {
        "version": _VERSION,
        "checks": {slug: asdict(row) for slug, row in sorted(records.items())},
    }
    write_json(target, payload, indent=2)
