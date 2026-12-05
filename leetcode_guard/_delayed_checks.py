"""The shipped list of delayed checks: problems re-queued after a post-mortem.

A tutor post-mortem of a unit (``prefix-sums``, rev 1, 2026-11) edits some of
its cards and asks for a few problems to be solved again AFTER those cards were
reviewed once: a *delayed check* of whether the repaired idea holds. The list
ships beside ``curriculum.json`` as ``delayed_checks.json``::

    {
        "version": 1,
        "unit": "prefix-sums",
        "subject": "<tutor subject>",
        "module": "<tutor module>",
        "slugs": ["<title-slug>", ...],
        "gate_cards": ["<card id>", ...],
    }

``gate_cards`` are the edited cards: the checks are *offered* (``_delayed_gate``)
only once every one of them has a review at ``rev >= card.rev``.

**Display-only**, like ``_curriculum``'s sibling readers: the offer decides which
rows the suggestion list shows and nothing else. Credits, charges, the lock and
the phase never read it (``test_display_only_imports.py``). A missing file means
no delayed checks; a malformed one means none too, with a WARNING. Nothing here
raises.
"""

from __future__ import annotations

from dataclasses import dataclass
import logging
from pathlib import Path
from typing import Final

from leetcode_guard._read_json import MISSING, read_json

_logger: Final = logging.getLogger(__name__)

SHIPPED_DELAYED_CHECKS_FILE: Final = Path(__file__).parent / "delayed_checks.json"
DELAYED_CHECKS_FILE = SHIPPED_DELAYED_CHECKS_FILE
"""Read at call time, so the test suite can point it away from the shipped list."""


@dataclass(frozen=True)
class DelayedChecks:
    """One unit's delayed checks and the cards that gate them."""

    unit: str
    subject: str
    module: str
    slugs: tuple[str, ...]
    gate_cards: tuple[str, ...]


def _strings(value: object, name: str) -> tuple[str, ...]:
    """A non-empty list of distinct non-empty strings, or ``ValueError``."""
    if (
        not isinstance(value, list)
        or not value
        or not all(isinstance(item, str) and item for item in value)
        or len(set(value)) != len(value)
    ):
        message = f"{name} must be a non-empty list of distinct strings"
        raise ValueError(message)
    return tuple(value)


def _text(document: dict[str, object], name: str) -> str:
    """A non-empty string field, or ``ValueError``."""
    value = document.get(name)
    if not isinstance(value, str) or not value:
        message = f"{name} must be a non-empty string"
        raise ValueError(message)
    return value


def parse_delayed_checks(document: object) -> DelayedChecks | None:
    """The delayed checks in ``document``, or ``None`` (WARNING) when malformed."""
    if not isinstance(document, dict):
        _logger.warning("delayed checks refused, offering none: not an object")
        return None
    try:
        return DelayedChecks(
            unit=_text(document, "unit"),
            subject=_text(document, "subject"),
            module=_text(document, "module"),
            slugs=_strings(document.get("slugs"), "slugs"),
            gate_cards=_strings(document.get("gate_cards"), "gate_cards"),
        )
    except ValueError as exc:
        _logger.warning("delayed checks refused, offering none: %s", exc)
        return None


def load_delayed_checks(path: Path | None = None) -> DelayedChecks | None:
    """Read the delayed-checks file; ``None`` when absent, unreadable or malformed."""
    target = DELAYED_CHECKS_FILE if path is None else path
    document = read_json(
        target, _logger, "delayed checks %s unreadable, offering none: %s", target
    )
    if document is MISSING:
        return None
    return parse_delayed_checks(document)
