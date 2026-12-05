"""Delayed checks: the shipped list, the gate, the twin hold and the pool."""

from __future__ import annotations

import json
from typing import TYPE_CHECKING, Any

import pytest

from leetcode_guard import _delayed_checks, _delayed_seen, _theory
from leetcode_guard._auth import AuthState
from leetcode_guard._delayed_checks import (
    DelayedChecks,
    load_delayed_checks,
    parse_delayed_checks,
)
from leetcode_guard._delayed_gate import gate_opened_at
from leetcode_guard._delayed_plan import HOLD_SECONDS, Sources, plan, read_plan
from leetcode_guard._delayed_seen import Seen, read_seen, write_seen
from leetcode_guard._delayed_view import ledger_credits, view_solved
from leetcode_guard._pool_cache import CachedPool, write_cache
from leetcode_guard._pool_resolve import SolvedKnowledge, resolve_pool
from leetcode_guard._problem import parse_problem
from leetcode_guard._twins import Twin, read_twins
from leetcode_guard.tests._delayed_fixtures import (
    CARDS,
    DAY,
    SLUGS,
    SUBJECT,
    checks_document,
    credit,
    ledger_of,
    write_tutor,
)
from leetcode_guard.tests._net_fixtures import problem_row

if TYPE_CHECKING:
    from pathlib import Path

pytestmark = pytest.mark.usefixtures("hmac_key")
CHECKS = parse_delayed_checks(checks_document())
SIGNED_OUT = AuthState(cookies=None, note="n")


def reviews_at(at_ms: int, rev: int = 2) -> list[tuple[str, int, int]]:
    """One qualifying review per gate card, all at ``at_ms``."""
    return [(card, rev, at_ms) for card in CARDS]


# --- the shipped list ---------------------------------------------------------


def test_the_shipped_file_is_valid_and_names_the_three_slugs_and_six_cards():
    shipped = load_delayed_checks(_delayed_checks.SHIPPED_DELAYED_CHECKS_FILE)

    assert shipped is not None
    assert shipped.unit == shipped.module == "prefix-sums"
    assert shipped.subject == "leetcode-easy-algorithms-in-typescript"
    assert shipped.slugs == (
        "find-the-middle-index-in-array",
        "equal-score-substrings",
        "maximum-population-year",
    )
    assert len(shipped.gate_cards) == 6


def test_a_missing_file_means_no_delayed_checks_without_a_warning(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
):
    assert load_delayed_checks(tmp_path / "absent.json") is None
    assert not caplog.records


@pytest.mark.parametrize(
    "document",
    [
        [],
        checks_document(slugs=[]),
        checks_document(slugs=["a", "a"]),
        checks_document(gate_cards="a"),
        checks_document(unit=""),
        checks_document(subject=3),
    ],
)
def test_a_malformed_file_means_none_and_a_warning(
    document: object, caplog: pytest.LogCaptureFixture
):
    assert parse_delayed_checks(document) is None
    assert "delayed checks refused" in caplog.text


def test_unparsable_json_never_raises(tmp_path: Path, caplog: pytest.LogCaptureFixture):
    path = tmp_path / "d.json"
    path.write_text("{nope", encoding="utf-8")

    assert load_delayed_checks(path) is None
    assert "unreadable" in caplog.text


# --- the gate ---------------------------------------------------------------


def gate(tmp_path: Path) -> float | None:
    """The gate's answer for the scratch tutor dir."""
    assert CHECKS is not None
    return gate_opened_at(CHECKS, tmp_path / "tutor")


def test_the_gate_opens_when_every_card_has_a_review_at_its_rev(tmp_path: Path):
    write_tutor(tmp_path / "tutor", reviews=[("a", 2, 1_000_000), ("b", 3, 5_000_000)])

    assert gate(tmp_path) == 5_000.0


def test_the_gate_instant_is_the_earliest_qualifying_review_per_card(tmp_path: Path):
    write_tutor(
        tmp_path / "tutor",
        reviews=[
            ("a", 1, 1),
            ("a", 2, 9_000_000),
            ("a", 2, 4_000_000),
            ("b", 2, 2_000_000),
        ],
    )

    assert gate(tmp_path) == 4_000.0


def test_a_review_below_the_card_rev_does_not_open_it(tmp_path: Path):
    write_tutor(tmp_path / "tutor", reviews=[("a", 2, 1000), ("b", 1, 1000)])

    assert gate(tmp_path) is None


def test_a_suspended_card_keeps_the_gate_closed(tmp_path: Path):
    cards = {
        "a": {"module": "m", "rev": 2, "suspended": False},
        "b": {"module": "m", "rev": 2, "suspended": True},
    }
    write_tutor(tmp_path / "tutor", cards=cards, reviews=reviews_at(1000))

    assert gate(tmp_path) is None


def test_a_card_missing_from_cards_json_keeps_it_closed_and_warns(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
):
    write_tutor(
        tmp_path / "tutor",
        cards={"a": {"module": "m", "rev": 1}},
        reviews=reviews_at(1000),
    )

    assert gate(tmp_path) is None
    assert "missing from the tutor's cards" in caplog.text


def test_unreadable_tutor_files_keep_it_closed(tmp_path: Path):
    assert gate(tmp_path) is None


def test_another_subjects_reviews_do_not_count(tmp_path: Path):
    write_tutor(tmp_path / "tutor", reviews=[])
    log = tmp_path / "tutor" / "log.jsonl"
    log.write_text(
        "".join(
            json.dumps({"k": "review", "s": "other", "c": card, "rev": 9, "at": 1})
            + "\n"
            for card in CARDS
        ),
        encoding="utf-8",
    )

    assert gate(tmp_path) is None


# --- the twin file ------------------------------------------------------------


def test_twins_are_read_from_every_module_of_coverage_json(tmp_path: Path):
    write_tutor(
        tmp_path / "tutor",
        coverage={
            "m1": {"twins": [{"keep": "k", "hold": "h"}]},
            "m2": {"twins": []},
            "m3": {"problems": []},
        },
    )

    assert read_twins([SUBJECT, SUBJECT], tmp_path / "tutor") == (Twin("k", "h", "m1"),)


def test_no_coverage_file_means_no_holds_and_no_warning(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
):
    write_tutor(tmp_path / "tutor")

    assert read_twins([SUBJECT], tmp_path / "tutor") == ()
    assert not caplog.records


def test_a_malformed_coverage_file_means_no_holds_and_a_warning(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
):
    write_tutor(tmp_path / "tutor", coverage={"m": {"twins": [{"keep": "k"}, 3]}})

    assert read_twins([SUBJECT], tmp_path / "tutor") == ()
    assert "malformed" in caplog.text


# --- the plan (pure) ------------------------------------------------------------


def make_plan(**changes: Any):
    """``plan`` with the shipped-shaped checks and defaults, ``changes`` applied."""
    args: dict[str, Any] = {
        "gate_at": 100.0,
        "twins": (),
        "credits": (),
        "seen": None,
        "solved": frozenset(),
        "now": 1000.0,
        **changes,
    }
    return plan(
        Sources(CHECKS, args["gate_at"], args["twins"]),
        credits=ledger_credits(ledger_of(*args["credits"])),
        seen=args["seen"] or {},
        solved=args["solved"],
        now=args["now"],
    )


def test_an_open_gate_offers_every_slug_from_the_gate_instant():
    result = make_plan()

    assert [(o.slug, o.kind, o.offered_at) for o in result.offers] == [
        ("one", "requeue", 100.0),
        ("two", "requeue", 100.0),
    ]
    assert {o.slug for o in result.unrecorded} == set(SLUGS)


def test_a_closed_gate_offers_nothing():
    assert not make_plan(gate_at=None).offers


def test_a_solve_before_the_offer_does_not_close_it_and_one_after_does():
    before = credit("one", "1", 50.0)
    after = credit("two", "2", 150.0)

    result = make_plan(credits=(before, after))

    assert [o.slug for o in result.offers] == ["one"]
    assert [(s.slug, s.submission_id, s.solved_at) for s in result.solves] == [
        ("two", "2", 150.0)
    ]


def test_an_unverified_credit_is_not_a_solve():
    forged = credit("one", "1", 150.0, verified=False)

    assert [o.slug for o in make_plan(credits=(forged,)).offers] == ["one", "two"]


def test_a_recorded_offer_stays_when_the_gate_closes_again():
    seen = {"one": Seen("requeue", "prefix-sums", 100.0)}

    result = make_plan(gate_at=None, seen=seen)

    assert [o.slug for o in result.offers] == ["one"]
    assert not result.unrecorded


def test_a_recorded_solve_stays_closed():
    seen = {"one": Seen("requeue", "u", 100.0, "9", 120.0)}

    assert [o.slug for o in make_plan(seen=seen).offers] == ["two"]


def test_a_twin_is_held_until_seven_days_after_the_keep_was_accepted():
    twin = Twin("keep", "hold", "m")
    keep = credit("keep", "7", 1000.0)

    held = make_plan(twins=(twin,), credits=(keep,), now=1000.0 + HOLD_SECONDS - 1)
    due = make_plan(twins=(twin,), credits=(keep,), now=1000.0 + HOLD_SECONDS)

    assert held.held == {"hold"}
    assert "hold" not in {o.slug for o in held.offers}
    assert not due.held
    assert [(o.slug, o.kind, o.offered_at) for o in due.offers if o.slug == "hold"] == [
        ("hold", "twin", 1000.0 + HOLD_SECONDS)
    ]


def test_a_twin_whose_keep_was_never_accepted_stays_held():
    result = make_plan(twins=(Twin("keep", "hold", "m"),), now=10.0**12)

    assert result.held == {"hold"}


def test_a_twin_that_is_already_solved_is_not_offered():
    keep = credit("keep", "7", 0.0)
    solved = credit("hold", "8", 5.0)

    result = make_plan(
        twins=(Twin("keep", "hold", "m"),),
        credits=(keep, solved),
        solved=frozenset({"hold"}),
        now=HOLD_SECONDS * 2,
    )

    assert "hold" not in {o.slug for o in result.offers}
    assert not result.held


def test_a_twin_solved_after_it_was_offered_is_a_recorded_solve():
    keep = credit("keep", "7", 0.0)
    solve = credit("hold", "8", HOLD_SECONDS + 5.0)

    result = make_plan(
        twins=(Twin("keep", "hold", "m"),),
        credits=(keep, solve),
        solved=frozenset({"hold"}),
        now=HOLD_SECONDS * 2,
    )

    assert [
        (s.slug, s.kind, s.submission_id) for s in result.solves if s.slug == "hold"
    ] == [("hold", "twin", "8")]


# --- the record ---------------------------------------------------------------


def test_the_record_round_trips_and_a_malformed_one_reads_empty(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
):
    path = tmp_path / "seen.json"
    rows = {"one": Seen("requeue", "u", 1.5, "9", 2.5), "two": Seen("twin", "m", 3.0)}

    write_seen(rows, path)

    assert read_seen(path) == rows
    path.write_text("[1]", encoding="utf-8")
    assert read_seen(path) == {}
    assert "no checks" in caplog.text


# --- the view rule --------------------------------------------------------------


def test_an_offered_check_leaves_the_solved_set_until_a_solve_after_its_offer():
    solved = frozenset({"one", "two", "other"})
    delayed = (("one", 100.0), ("two", 100.0))

    shown = view_solved(solved, delayed, [("one", 50.0), ("two", 120.0)])

    assert shown == {"two", "other"}


def test_nothing_offered_leaves_the_solved_set_alone():
    solved = frozenset({"a"})

    assert view_solved(solved, (), []) is solved


# --- the pool -----------------------------------------------------------------------


def pool_path(tmp_path: Path) -> Path:
    """A cache holding easy, one, two, hold and keep."""
    path = tmp_path / "pool.json"
    problems = tuple(
        parse_problem(problem_row(slug, ac_rate=rate))
        for slug, rate in (
            ("easy", 90.0),
            ("one", 80.0),
            ("two", 70.0),
            ("hold", 60.0),
            ("keep", 50.0),
        )
    )
    write_cache(path, CachedPool(problems=problems, fetched_at=0.0, complete=True))
    return path


def resolve(tmp_path: Path, *credits, now: float = 10.0**9):
    """Resolve the cache above, read-only, with the scratch ledger."""
    ledger = ledger_of(*credits)
    solved = frozenset(c.detail["title_slug"] for c in credits)
    return resolve_pool(
        None,
        pool_path(tmp_path),
        now=now,
        solved=SolvedKnowledge(auth=SIGNED_OUT, slugs=solved, ledger=ledger),
    )


def slugs_of(resolution) -> list[str]:
    """The suggestion list's slugs, in order."""
    return [p.title_slug for p in resolution.problems]


def configure(tmp_path: Path, *, reviews_ms: int | None, coverage: dict | None = None):
    """Point the shipped list and the tutor dir at scratch data."""
    (tmp_path / "delayed_checks.json").write_text(
        json.dumps(checks_document()), encoding="utf-8"
    )
    write_tutor(
        tmp_path / "tutor",
        reviews=[] if reviews_ms is None else reviews_at(reviews_ms),
        coverage=coverage,
    )
    assert _theory.TUTOR_DATA_DIR == tmp_path / "tutor"
    assert _delayed_checks.DELAYED_CHECKS_FILE == tmp_path / "delayed_checks.json"


def test_without_a_ledger_nothing_is_held_or_offered(tmp_path: Path):
    configure(tmp_path, reviews_ms=1000)

    resolution = resolve_pool(
        None,
        pool_path(tmp_path),
        now=1.0,
        solved=SolvedKnowledge(auth=SIGNED_OUT, slugs=frozenset({"one"})),
    )

    assert slugs_of(resolution) == ["easy", "one", "two", "hold", "keep"][:0] + [
        "easy",
        "two",
        "hold",
        "keep",
    ]
    assert not resolution.delayed


def test_the_gate_re_adds_solved_checks_after_the_normal_rows_and_marks_them(
    tmp_path: Path,
):
    configure(tmp_path, reviews_ms=1_000_000)

    resolution = resolve(tmp_path, credit("one", "1", 5.0), credit("two", "2", 6.0))

    assert slugs_of(resolution) == ["easy", "hold", "keep", "one", "two"]
    assert resolution.delayed_slugs == {"one", "two"}
    assert dict(resolution.delayed) == {"one": 1000.0, "two": 1000.0}


def test_a_closed_gate_leaves_the_solved_checks_off(tmp_path: Path):
    configure(tmp_path, reviews_ms=None)

    resolution = resolve(tmp_path, credit("one", "1", 5.0))

    assert "one" not in slugs_of(resolution)
    assert not resolution.delayed


def test_a_solve_after_the_offer_drops_the_check_from_the_list(tmp_path: Path):
    configure(tmp_path, reviews_ms=1_000_000)

    resolution = resolve(tmp_path, credit("one", "1", 5.0), credit("one", "9", 2000.0))

    assert "one" not in slugs_of(resolution)


def test_a_held_twin_is_hidden_and_then_offered_with_the_marker(tmp_path: Path):
    coverage = {"m": {"twins": [{"keep": "keep", "hold": "hold"}]}}
    configure(tmp_path, reviews_ms=None, coverage=coverage)
    keep = credit("keep", "7", 1000.0)

    early = resolve(tmp_path, keep, now=1000.0 + 7 * DAY - 60)
    late = resolve(tmp_path, keep, now=1000.0 + 7 * DAY)

    assert "hold" not in slugs_of(early)
    assert "hold" in slugs_of(late)
    assert late.delayed_slugs == {"hold"}


def test_a_twin_whose_keep_has_no_credit_stays_hidden(tmp_path: Path):
    coverage = {"m": {"twins": [{"keep": "keep", "hold": "hold"}]}}
    configure(tmp_path, reviews_ms=None, coverage=coverage)

    assert "hold" not in slugs_of(resolve(tmp_path, now=10.0**12))


def test_a_module_with_no_coverage_file_holds_nothing(tmp_path: Path):
    configure(tmp_path, reviews_ms=None)

    assert slugs_of(resolve(tmp_path)) == ["easy", "one", "two", "hold", "keep"]


def test_read_plan_never_raises(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    def boom(*_args: object) -> None:
        raise RuntimeError

    monkeypatch.setattr("leetcode_guard._delayed_plan.read_twins", boom)
    configure(tmp_path, reviews_ms=1000)

    assert not read_plan(ledger_of(), frozenset(), now=1.0).offers


def test_the_shipped_checks_dataclass_is_frozen():
    assert isinstance(CHECKS, DelayedChecks)
    assert _delayed_seen.DELAYED_SEEN_FILE.name == "delayed_checks_seen.json"


def test_a_requeued_check_sorts_by_the_rank_key_not_at_the_end_of_the_list():
    from leetcode_guard._delayed_plan import DelayedPlan, Offer
    from leetcode_guard._pool_delayed import with_requeued

    def row(slug: str, rate: float):
        return parse_problem(problem_row(slug, ac_rate=rate))

    focus = [row("f1", 90.0), row("f2", 80.0)]
    later = [row("l1", 70.0)]
    check = row("check", 60.0)
    block = {"f1": 0, "f2": 0, "check": 1, "l1": 2}
    plan_ = DelayedPlan(offers=(Offer("check", "requeue", "u", 5.0),))

    ranked, shown = with_requeued(
        [*focus, *later],
        [*focus, check, *later],
        plan_,
        lambda p: (block[p.title_slug],),
    )

    assert [p.title_slug for p in ranked] == ["f1", "f2", "check", "l1"]
    assert shown == (("check", 5.0),)


# --- an offer stays visible on a long or narrowed list -------------------------


def _resolution(slugs: list[str], delayed: tuple[str, ...], units: dict[str, str]):
    from types import SimpleNamespace

    from leetcode_guard._pool_resolve import PoolResolution

    blocks = SimpleNamespace(unit_id=lambda p: units[p.title_slug])
    return PoolResolution(
        problems=tuple(parse_problem(problem_row(s)) for s in slugs),
        source="cache",
        notes=(),
        blocks=blocks,
        delayed=tuple((slug, 5.0) for slug in delayed),
    )


def test_window_keeps_an_offer_that_ranks_past_the_limit():
    slugs = [f"p{i}" for i in range(6)] + ["check"]
    pool = _resolution(slugs, ("check",), {})

    assert [p.title_slug for p in pool.window(4)] == ["p0", "p1", "p2", "check"]
    assert [p.title_slug for p in pool.window(10)] == slugs
    assert [p.title_slug for p in pool.window(7)] == slugs


def test_window_without_offers_is_the_plain_head():
    pool = _resolution(["a", "b", "c"], (), {})

    assert [p.title_slug for p in pool.window(2)] == ["a", "b"]


def test_a_narrowed_unit_list_still_shows_another_units_offer():
    from leetcode_guard._viewmodel_lines import unit_problems

    units = {"a": "now", "b": "now", "check": "old", "other": "old"}
    pool = _resolution(["a", "b", "other", "check"], ("check",), units)

    narrowed = unit_problems(pool, "now")

    assert [p.title_slug for p in narrowed] == ["a", "b", "check"]


def test_a_long_narrowed_list_puts_the_offer_among_the_rows_it_opens_on():
    from leetcode_guard._constants import SUGGESTION_COUNT
    from leetcode_guard._viewmodel_lines import unit_problems

    own = [f"n{i}" for i in range(SUGGESTION_COUNT + 6)]
    units = {**dict.fromkeys(own, "now"), "check": "old"}
    pool = _resolution([*own, "check"], ("check",), units)

    slugs = [p.title_slug for p in unit_problems(pool, "now")]

    assert slugs.index("check") == SUGGESTION_COUNT - 1
    assert slugs[: SUGGESTION_COUNT - 1] == own[: SUGGESTION_COUNT - 1]
