"""Where a delayed check lands on the suggestion list, and that it stays visible.

Pure ordering, split from ``test_delayed_checks.py`` for the file-size cap. The
rule since 2026-12-19: a re-queued check (a repeat of a solved problem) waits
until no free Easy is left; a twin is a new problem and is not held.
"""

from __future__ import annotations

from dataclasses import replace

from leetcode_guard._problem import parse_problem
from leetcode_guard.tests._net_fixtures import problem_row


def test_a_requeued_check_sorts_by_the_rank_key_not_at_the_end_of_the_list():
    from leetcode_guard._delayed_plan import DelayedPlan, Offer
    from leetcode_guard._pool_delayed import with_requeued

    def row(slug: str, rate: float):
        return parse_problem(problem_row(slug, ac_rate=rate))

    focus = [row("f1", 90.0), row("f2", 80.0)]
    later = [row("l1", 70.0)]
    check = row("check", 60.0)
    # No Easy left on the list, so the repeat is due back (``easy_left``).
    focus = [replace(p, difficulty="Medium") for p in focus]
    later = [replace(p, difficulty="Medium") for p in later]
    check = replace(check, difficulty="Medium")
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


def test_a_requeued_check_waits_while_any_free_easy_is_on_the_list():
    from leetcode_guard._delayed_plan import DelayedPlan, Offer
    from leetcode_guard._pool_delayed import with_requeued

    new_easy = parse_problem(problem_row("new", ac_rate=10.0))
    medium = replace(parse_problem(problem_row("m", ac_rate=90.0)), difficulty="Medium")
    check = parse_problem(problem_row("check", ac_rate=60.0))
    plan_ = DelayedPlan(offers=(Offer("check", "requeue", "u", 5.0),))

    ranked, shown = with_requeued(
        [new_easy, medium], [new_easy, medium, check], plan_, None
    )

    assert [p.title_slug for p in ranked] == ["new", "m"]
    assert shown == ()


def test_a_paid_easy_does_not_hold_the_repeats_back():
    from leetcode_guard._pool_delayed import easy_left

    paid = replace(parse_problem(problem_row("p")), paid_only=True)
    medium = replace(parse_problem(problem_row("m")), difficulty="Medium")

    assert not easy_left([paid, medium])
    assert easy_left([medium, parse_problem(problem_row("e"))])


def test_a_twin_is_not_a_repeat_and_is_not_held_behind_the_easy_rows():
    from leetcode_guard._delayed_plan import DelayedPlan, Offer
    from leetcode_guard._pool_delayed import with_requeued

    twin = parse_problem(problem_row("twin"))
    easy = parse_problem(problem_row("e"))
    plan_ = DelayedPlan(offers=(Offer("twin", "twin", "u", 5.0),))

    _, shown = with_requeued([easy, twin], [easy, twin], plan_, None)

    assert shown == (("twin", 5.0),)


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
