"""What the lock shows about the current unit."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Literal

Phase = Literal["theory", "solve", "none"]
Step = Literal["learn", "review", "edit"]
"""What the THEORY button does for the learn target's module, from the tutor's
held file (``_tutor_held``): teach an untaught card, review a never-reviewed
one, or fix a flagged one. ``learn`` too when the file cannot be read."""


# One record per repaint, flat on purpose: it is the C5 contract the status
# surfaces serialise field by field, so nesting it would change their shape.
@dataclass(frozen=True)
class PhaseView:  # pylint: disable=too-many-instance-attributes
    """The current unit and what the lock leads with."""

    unit: str
    phase: Phase
    cards_taught: int | None
    cards_total: int | None
    lessons_ready: bool
    minutes_per_credit: int
    theory_minutes_today: int
    solved: int
    total: int
    learn_target: tuple[str, str] | None
    rework_target: tuple[str, str] | None = None
    """SOLVE only: (subject, the unit's first module), where rework cards go."""
    review_targets: tuple[tuple[str, str], ...] = ()
    """SOLVE only: (subject, module) of every module of the unit, in the unit's
    order. Review first looks for due cards in these (``_review_due``)."""
    cards_unreviewed: int | None = None
    """THEORY: taught cards of the unit with no kept review, which hold their
    module back from done (the tutor's review gate). ``None`` = cannot check."""
    cards_flagged: int | None = None
    """THEORY: like ``cards_unreviewed``, but flagged as a bad card; the review
    queue skips them until they are edited. ``None`` = cannot check."""
    step: Step = "learn"
    """THEORY: what the button does for ``learn_target``'s module."""
    fix_card: str | None = None
    """``step == "edit"``: the first flagged card of that module."""
