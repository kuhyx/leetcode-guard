"""Is a unit's delayed check offered yet? A read-only look at the tutor's files.

The gate is **open** when every card of ``gate_cards`` exists in the subject's
``cards.json``, is not suspended, and has a ``review`` event in ``log.jsonl``
with ``rev >= card.rev`` -- a review of the card as it stands after its edit
(``review.rev`` is the card revision the review was taken against; measured
2026-11-28 on the real log). Anything else keeps it closed: a card missing from
``cards.json`` is a WARNING, an unreadable file too. "Cannot check" is never
"open".

The answer is the **instant it opened**: for each card the earliest qualifying
review, and of those the latest. That is the delayed check's ``offered_at``.

**Display-only**: both files are unsigned and editable, so nothing that decides,
charges or credits may import this (``test_display_only_imports.py``). Files go
through ``_tutor_read`` (regular, size-capped, never raises).
"""

from __future__ import annotations

import json
import logging
from pathlib import Path
from typing import TYPE_CHECKING, Final

from leetcode_guard._read_json import MISSING
from leetcode_guard._tutor_read import read_tutor_bytes, read_tutor_json

if TYPE_CHECKING:
    from leetcode_guard._delayed_checks import DelayedChecks

_logger: Final = logging.getLogger(__name__)

_REVIEW: Final = "review"
_DEFAULT_REV: Final = 1
"""A card with no ``rev`` has never been edited."""


def _reviews(root: Path, subject: str) -> dict[str, list[tuple[int, float]]] | None:
    """``card -> [(rev, seconds)]`` of every review of ``subject``; ``None`` if unreadable."""
    data = read_tutor_bytes(root / "log.jsonl", _logger)
    if data is None:
        return None
    found: dict[str, list[tuple[int, float]]] = {}
    for raw in data.split(b"\n"):
        if not raw.strip():
            continue
        try:
            event = json.loads(raw.decode("utf-8"))
        except ValueError, RecursionError:
            _logger.warning("tutor log %s: skipping an unreadable line", root)
            continue
        if not isinstance(event, dict) or event.get("k") != _REVIEW:
            continue
        card, rev, at = event.get("c"), event.get("rev"), event.get("at")
        if event.get("s") != subject or not isinstance(card, str):
            continue
        if isinstance(rev, int) and isinstance(at, int | float):
            if not isinstance(rev, bool) and not isinstance(at, bool):
                found.setdefault(card, []).append((rev, at / 1000))
    return found


def _cards(root: Path, subject: str) -> dict[str, object] | None:
    """The subject's ``cards.json`` as an object, or ``None`` (warned)."""
    path = root / "subjects" / subject / "cards.json"
    document = read_tutor_json(path, _logger)
    if document is MISSING:
        return None
    if not isinstance(document, dict):
        _logger.warning("tutor cards %s are not an object, delayed checks closed", path)
        return None
    return document


def gate_opened_at(checks: DelayedChecks, root: Path) -> float | None:
    """When every gate card had its first review since its edit; ``None`` = closed."""
    cards = _cards(root, checks.subject)
    reviews = _reviews(root, checks.subject)
    if cards is None or reviews is None:
        return None
    opened = 0.0
    for card_id in checks.gate_cards:
        row = cards.get(card_id)
        if not isinstance(row, dict):
            _logger.warning(
                "delayed-check gate card %s is missing from the tutor's cards "
                "(subject %s): the gate stays closed",
                card_id,
                checks.subject,
            )
            return None
        if row.get("suspended") is True:
            return None
        rev = row.get("rev", _DEFAULT_REV)
        if not isinstance(rev, int) or isinstance(rev, bool):
            return None
        since = [at for seen, at in reviews.get(card_id, ()) if seen >= rev]
        if not since:
            return None
        opened = max(opened, min(since))
    return opened
