"""The theory-first screens as data: which screen, its card or bar, how tall.

No Tk, like the rest of the view model. Everything here is derived from one
:class:`~leetcode_guard._phase_view.PhaseView` -- the rules side's verdict (SPEC
C5) -- so nothing on this path reads a file, decides a phase or mints a credit.

Three screens:

- ``theory``: a large card for the current unit leads, with the one button that
  opens the tutor on it. The unit's problems follow and Open still works: the
  lock must always offer a way to do what it demands (2026-08-05).
- ``solve``: a slim bar (check glyph, unit, solved / total) and the unit's
  problems. No theory control of any kind.
- ``none``: today's list exactly as before.

No words (textgate): glyphs, numbers, the unit id and problem titles, which are
data.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import TYPE_CHECKING, Final

from leetcode_guard import _glyphs as g
from leetcode_guard._constants import PROBLEM_DISPLAY_LIMIT
from leetcode_guard._review_due import DueStatus
from leetcode_guard._viewmodel_lines import ProblemLine

if TYPE_CHECKING:
    from leetcode_guard._phase_view import Phase, PhaseView
    from leetcode_guard._review_due import DueRead

PHASE_ROWS: Final = 5
"""Rows visible on a unit screen; the rest are reached by scrolling."""


@dataclass(frozen=True)
class TheoryCard:
    """The THEORY screen's lead action, ready to paint."""

    title: str
    """The pencil and the unit id."""
    ready_mark: str
    """:data:`~leetcode_guard._glyphs.NOT_READY` while no lessons exist, else ``""``."""
    counts: str
    """``taught / total`` cards (the unknown mark for each unreadable count), then
    the held never-reviewed and flagged counts when the tutor reports any."""
    fraction: float | None
    """How full the bar is drawn; ``None`` draws it empty (unknown or no cards)."""
    rate: str
    """The minutes that buy one credit; the running minutes are not shown."""
    button: str
    """:data:`~leetcode_guard._glyphs.LEARN`, the plan glyph while not ready,
    or the review / flagged glyph for that step (:func:`learn_route`)."""
    route: str | None
    """The tutor route the button opens; ``None`` when there is no target."""


@dataclass(frozen=True)
class ReviewRow:
    """SOLVE with tutor cards due: the one row that replaces the SOLVE rows."""

    route: str
    """The tutor route Open launches (:func:`review_route`)."""
    count: int
    """How many cards of the module are due now."""


@dataclass(frozen=True)
class PhaseScreen:
    """Which screen the surface shows and what leads it."""

    phase: Phase = "none"
    unit: str = ""
    card: TheoryCard | None = None
    """THEORY only."""
    unit_bar: str = ""
    """SOLVE only: the unit and ``solved / total``; the view adds the check."""
    rework: tuple[str, str] | None = None
    """SOLVE only: (subject, module) the rows' ``?`` sends the chat to."""
    review: ReviewRow | None = None
    """SOLVE only, cards due: the review row stands in for the SOLVE rows."""

    @property
    def unit_list(self) -> bool:
        """Whether the list is narrowed to one unit's problems."""
        return self.phase != "none" and bool(self.unit)

    @property
    def easy_only(self) -> bool:
        """SOLVE of a known unit: the list is that unit's unsolved free Easy only."""
        return self.phase == "solve" and bool(self.unit)

    @property
    def rows(self) -> int:
        """How many rows the viewport is tall."""
        return PHASE_ROWS if self.unit_list else PROBLEM_DISPLAY_LIMIT


NONE_SCREEN: Final = PhaseScreen()


def _count(value: int | None) -> str:
    return g.UNKNOWN if value is None else str(value)


def _fraction(taught: int | None, total: int | None) -> float | None:
    if taught is None or total is None or total <= 0:
        return None
    return min(1.0, max(0.0, taught / total))


def learn_route(view: PhaseView) -> str | None:
    """The tutor route the learn button opens (SPEC C4).

    Not ready: the subject's plan screen, where the lessons get made. Ready,
    by ``view.step`` (the tutor's held cards, ``_tutor_held``): the next
    untaught card; else the module's review, where a never-reviewed card is
    due; else the first flagged card's editor, since the review queue skips a
    flagged card until it is edited. All taught looked "done" on the card
    while the tutor's review gate still held the module (2026-12-07).
    """
    if view.learn_target is None:
        return None
    subject, module = view.learn_target
    if not view.lessons_ready:
        return f"/plan/{subject}"
    if view.step == "review":
        return review_route(view.learn_target)
    if view.step == "edit" and view.fix_card:
        return edit_route(subject, view.fix_card)
    return f"/learn/{subject}/{module}"


def edit_route(subject: str, card_id: str) -> str:
    """The tutor route that opens one card for editing (a flagged card)."""
    return f"/edit/{subject}/{card_id}"


def _button(view: PhaseView) -> str:
    if not view.lessons_ready:
        return g.PLAN
    if view.step == "review":
        return g.REVIEW
    if view.step == "edit" and view.fix_card:
        return g.FLAGGED
    return g.LEARN


def _counts(view: PhaseView) -> str:
    """``taught / total``, then the held cards that are not untaught (``↻ 1  ⚑ 1``).

    A held count of 0 or ``None`` (the tutor's file unreadable) adds nothing:
    the bar reads as it did before the file existed.
    """
    text = f"{_count(view.cards_taught)} / {_count(view.cards_total)}"
    for glyph, held in (
        (g.REVIEW, view.cards_unreviewed),
        (g.FLAGGED, view.cards_flagged),
    ):
        if held:
            text += f"  {glyph} {held}"
    return text


def _card(view: PhaseView) -> TheoryCard:
    minutes = view.minutes_per_credit
    return TheoryCard(
        title=f"{g.THEORY_PENDING}  {view.unit}",
        ready_mark="" if view.lessons_ready else g.NOT_READY,
        counts=_counts(view),
        fraction=_fraction(view.cards_taught, view.cards_total),
        rate=f"{minutes}{g.MINUTES} {g.RATE} 1{g.CREDIT}",
        button=_button(view),
        route=learn_route(view),
    )


def review_route(target: tuple[str, str]) -> str:
    """The tutor route the review row opens: the module's due cards."""
    subject, module = target
    return f"/review/{subject}/{module}"


def review_line(row: ReviewRow) -> ProblemLine:
    """The one row for ``row``: the glyph and the count, Open on the route.

    ``url`` carries the tutor route (``is_review_route``); no slug, so nothing
    asks LeetCode about it and the rework ``?`` stays blank.
    """
    return ProblemLine(label=f"{g.REVIEW}  {row.count}", url=row.route)


def is_review_route(url: str) -> bool:
    """Whether an Open press is the review row's (a real problem URL is https)."""
    return url.startswith("/review/")


def build_phase_screen(
    view: PhaseView | None, review: DueRead | None = None
) -> PhaseScreen:
    """The screen for ``view``; ``None`` (no phase known) is today's list.

    ``review`` only matters on SOLVE, and only when it says cards are due:
    "nothing due" and "cannot check" both leave the SOLVE rows.
    """
    if view is None or view.phase == "none":
        return NONE_SCREEN
    if view.phase == "theory":
        return PhaseScreen(phase="theory", unit=view.unit, card=_card(view))
    due = review is not None and review.status is DueStatus.DUE
    row = (
        ReviewRow(review_route(review.target), review.count)
        if due and review.target is not None
        else None
    )
    return PhaseScreen(
        phase="solve",
        unit=view.unit,
        unit_bar=f"{view.unit}  {view.solved} / {view.total}",
        rework=None if row else view.rework_target,
        review=row,
    )


def rework_route(target: tuple[str, str], slug: str) -> str:
    """The tutor route a row's ``?`` opens: the chat that adds cards to ``target``."""
    subject, module = target
    return f"/rework/{subject}/{module}/{slug}"
