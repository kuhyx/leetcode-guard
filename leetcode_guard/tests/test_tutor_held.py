"""The tutor's held cards on the theory card (``_tutor_held``, 2026-12-07).

The incident: stack-queue read 25 / 25 taught, yet stayed THEORY, because the
tutor's review gate held one card that was taught, never reviewed, and flagged
(so the review queue skipped it). The learn button opened a module with nothing
left to teach. Now the card shows what holds the module and the button goes to
the step that clears it: learn, then review, then edit the flagged card.
"""

from __future__ import annotations

from dataclasses import replace
import json
import logging
from typing import TYPE_CHECKING

from leetcode_guard import _glyphs as g
from leetcode_guard import _theory
from leetcode_guard._status_unit import UnitStatus, unit_dict
from leetcode_guard._tutor_held import (
    HELD_FILE,
    Held,
    held_counts,
    read_held,
    step_for,
)
from leetcode_guard._viewmodel_phase import build_phase_screen
from leetcode_guard.tests._phase_fixtures import SUBJECT, THEORY
from leetcode_guard.tests._theory_scenario import states, world
from leetcode_guard.tests._tutor_fixtures import ALGO
from leetcode_guard.tests.test_unit_view import display_files, view

if TYPE_CHECKING:
    from pathlib import Path


def _write(root: Path, document: object) -> None:
    root.mkdir(parents=True, exist_ok=True)
    (root / HELD_FILE).write_text(json.dumps(document), encoding="utf-8")


def _held_file(root: Path, modules: dict[str, dict[str, list[str]]]) -> None:
    _write(root, {"version": 1, "subjects": {ALGO: modules}})


# --- the reader -------------------------------------------------------------


def test_reads_each_modules_three_lists(tmp_path: Path):
    """A missing list is empty; a subject the file leaves out holds nothing."""
    _held_file(tmp_path, {"a": {"unreviewed": ["a-1"], "flagged": ["a-2"]}})

    assert read_held(tmp_path, ALGO) == {
        "a": Held(untaught=(), unreviewed=("a-1",), flagged=("a-2",))
    }
    assert read_held(tmp_path, "another-subject") == {}


def test_an_absent_file_is_cannot_check_and_quiet(tmp_path: Path, caplog):
    """A tutor older than the file: ``None``, and no warning on every repaint."""
    with caplog.at_level(logging.WARNING):
        assert read_held(tmp_path, ALGO) is None
    assert not caplog.records


def test_a_bad_file_is_cannot_check_never_nothing_held(tmp_path: Path, caplog):
    """Wrong version, no subjects, a wrong-typed list: ``None``, logged."""
    for document in (
        {"version": 2, "subjects": {}},
        {"version": 1},
        {"version": 1, "subjects": {ALGO: []}},
        {"version": 1, "subjects": {ALGO: {"a": {"flagged": "a-1"}}}},
        {"version": 1, "subjects": {ALGO: {"a": {"flagged": [1]}}}},
        {"version": 1, "subjects": {ALGO: {"a": "not an object"}}},
        ["not", "an", "object"],
    ):
        _write(tmp_path, document)
        with caplog.at_level(logging.WARNING):
            assert read_held(tmp_path, ALGO) is None, document
    (tmp_path / HELD_FILE).write_text("{torn", encoding="utf-8")
    with caplog.at_level(logging.WARNING):
        assert read_held(tmp_path, ALGO) is None
    assert len(caplog.records) == 8


def test_the_step_is_learn_then_review_then_edit():
    """Teach first, then review, then fix the flagged card; nothing held = learn."""
    assert step_for(Held(untaught=("u",), unreviewed=("r",))) == ("learn", None)
    assert step_for(Held(unreviewed=("r",), flagged=("f",))) == ("review", None)
    assert step_for(Held(flagged=("f1", "f2"))) == ("edit", "f1")
    assert step_for(Held()) == ("learn", None)


def test_counts_cover_only_the_units_modules():
    """A module of another unit adds nothing to this unit's counts."""
    held = {"a": Held(unreviewed=("1", "2")), "x": Held(flagged=("3",))}

    assert held_counts(held, ("a", "b")) == (2, 0)


# --- the unit view ----------------------------------------------------------


def test_theory_takes_the_counts_and_step_from_the_tutors_file(
    tmp_path, monkeypatch, data_dir: Path, hmac_key: Path
):
    """All taught but held by one flagged card: ``⚑ 1`` and the edit step."""
    world(tmp_path, monkeypatch)
    states(hmac_key)
    display_files("a-1", "a-2")
    _held_file(_theory.TUTOR_DATA_DIR, {"a": {"flagged": ["a-2"]}})

    shown = view(data_dir, hmac_key)

    assert (shown.unit, shown.phase) == ("a", "theory")
    assert (shown.cards_taught, shown.cards_total) == (2, 2)
    assert (shown.cards_unreviewed, shown.cards_flagged) == (0, 1)
    assert (shown.step, shown.fix_card) == ("edit", "a-2")


def test_no_file_leaves_the_card_as_it_was(
    tmp_path, monkeypatch, data_dir: Path, hmac_key: Path
):
    """Cannot check: counts unknown (no marks) and the button keeps ``learn``."""
    world(tmp_path, monkeypatch)
    states(hmac_key)
    display_files("a-1")

    shown = view(data_dir, hmac_key)

    assert (shown.cards_unreviewed, shown.cards_flagged) == (None, None)
    assert (shown.step, shown.fix_card) == ("learn", None)


# --- the card ---------------------------------------------------------------


def test_review_step_opens_the_modules_review():
    """All taught, one never reviewed: ``↻ 1`` and the module's review."""
    card = build_phase_screen(
        replace(
            THEORY, cards_taught=12, cards_unreviewed=1, cards_flagged=0, step="review"
        )
    ).card

    assert card is not None
    assert card.counts == f"12 / 12  {g.REVIEW} 1"
    assert card.button == g.REVIEW
    assert card.route == f"/review/{SUBJECT}/prefix-sums"


def test_edit_step_opens_the_flagged_card():
    """Only flagged cards left: the button opens the first one's editor."""
    card = build_phase_screen(
        replace(
            THEORY, cards_flagged=1, cards_unreviewed=2, step="edit", fix_card="c-7"
        )
    ).card

    assert card is not None
    assert card.counts == f"3 / 12  {g.REVIEW} 2  {g.FLAGGED} 1"
    assert card.button == g.FLAGGED
    assert card.route == f"/edit/{SUBJECT}/c-7"


def test_lessons_not_ready_still_win_over_any_step():
    """No lessons at all: the plan screen, whatever the held file says."""
    card = build_phase_screen(replace(THEORY, lessons_ready=False, step="review")).card

    assert card is not None
    assert (card.button, card.route) == (g.PLAN, f"/plan/{SUBJECT}")


def test_the_snapshot_carries_the_counts():
    """The status app and the MCP get the counts and the step's route."""
    status = UnitStatus(
        view=replace(THEORY, cards_unreviewed=1, cards_flagged=1, step="review"),
        source="live",
        minutes=7,
        credits_today=0,
        credits_total=0,
    )

    data = unit_dict(status)

    assert (data["cards_unreviewed"], data["cards_flagged"]) == (1, 1)
    assert data["learn_route"] == f"/review/{SUBJECT}/prefix-sums"
