"""Builders for the delayed-check tests: a scratch tutor dir and a scratch ledger."""

from __future__ import annotations

import json
from typing import TYPE_CHECKING

from leetcode_guard._ledger import LedgerEntry
from leetcode_guard._ledger_io import Ledger

if TYPE_CHECKING:
    from pathlib import Path

SUBJECT = "subj"
CARDS = ("a", "b")
SLUGS = ("one", "two")
DAY = 24 * 3600


def checks_document(**changes: object) -> dict[str, object]:
    """A valid ``delayed_checks.json`` document, with ``changes`` applied."""
    document: dict[str, object] = {
        "version": 1,
        "unit": "prefix-sums",
        "subject": SUBJECT,
        "module": "prefix-sums",
        "slugs": list(SLUGS),
        "gate_cards": list(CARDS),
    }
    document.update(changes)
    return document


def write_tutor(
    root: Path,
    *,
    cards: dict[str, dict[str, object]] | None = None,
    reviews: list[tuple[str, int, int]] | None = None,
    coverage: dict[str, object] | None = None,
) -> None:
    """Write ``cards.json``, ``log.jsonl`` and ``coverage.json`` under ``root``.

    ``reviews`` are ``(card, rev, at_ms)``.
    """
    folder = root / "subjects" / SUBJECT
    folder.mkdir(parents=True, exist_ok=True)
    rows = (
        {
            card: {"module": "prefix-sums", "rev": 2, "suspended": False}
            for card in CARDS
        }
        if cards is None
        else cards
    )
    (folder / "cards.json").write_text(json.dumps(rows), encoding="utf-8")
    lines = [
        json.dumps({"k": "review", "s": SUBJECT, "c": card, "rev": rev, "at": at})
        for card, rev, at in (reviews or [])
    ]
    (root / "log.jsonl").write_text("\n".join(lines) + "\n", encoding="utf-8")
    if coverage is not None:
        (folder / "coverage.json").write_text(json.dumps(coverage), encoding="utf-8")


def credit(
    slug: str, submission_id: str, at: float, *, verified: bool = True
) -> LedgerEntry:
    """A ``credit`` row for one accepted submission at ``at`` (unix seconds)."""
    return LedgerEntry(
        entry_id=f"ac:{submission_id}",
        kind="credit",
        day="2026-11-01",
        created_at="2026-11-01T00:00:00+00:00",
        amount=1,
        detail={"title_slug": slug, "submitted_at": str(int(at))},
        verified=verified,
    )


def ledger_of(*entries: LedgerEntry) -> Ledger:
    """A ledger holding exactly ``entries``."""
    return Ledger(entries={entry.entry_id: entry for entry in entries})
