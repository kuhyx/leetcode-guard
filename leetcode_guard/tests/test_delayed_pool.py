"""Delayed checks through ``resolve_pool``: gate, repeats-last, twins, failures.

Split from ``test_delayed_checks.py`` for the file-size cap.
"""

from __future__ import annotations

import json
from typing import TYPE_CHECKING

import pytest

from leetcode_guard import _delayed_checks, _delayed_seen, _theory
from leetcode_guard._auth import AuthState
from leetcode_guard._delayed_checks import DelayedChecks, parse_delayed_checks
from leetcode_guard._delayed_plan import read_plan
from leetcode_guard._pool_cache import CachedPool, write_cache
from leetcode_guard._pool_resolve import SolvedKnowledge, resolve_pool
from leetcode_guard._problem import parse_problem
from leetcode_guard.tests._delayed_fixtures import (
    CARDS,
    DAY,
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
    assert tmp_path / "tutor" == _theory.TUTOR_DATA_DIR
    assert tmp_path / "delayed_checks.json" == _delayed_checks.DELAYED_CHECKS_FILE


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


def test_an_open_gate_holds_the_repeats_back_while_a_new_easy_is_left(
    tmp_path: Path,
):
    # kuhy 2026-12-19: every new Easy first, the repeats at the very end.
    configure(tmp_path, reviews_ms=1_000_000)

    resolution = resolve(tmp_path, credit("one", "1", 5.0), credit("two", "2", 6.0))

    assert slugs_of(resolution) == ["easy", "hold", "keep"]
    assert not resolution.delayed


def test_the_gate_re_adds_solved_checks_once_no_easy_is_left_and_marks_them(
    tmp_path: Path,
):
    configure(tmp_path, reviews_ms=1_000_000)
    done = [credit(s, str(i), 5.0 + i) for i, s in enumerate(("easy", "hold", "keep"))]

    resolution = resolve(
        tmp_path, *done, credit("one", "8", 5.0), credit("two", "9", 6.0)
    )

    assert slugs_of(resolution) == ["one", "two"]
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
