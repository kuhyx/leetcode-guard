"""``failure``: the compiler message / failing test of every failed submission.

kuhy's prefix-sums post-mortem (tutor task c96b7ce5-0) could not explain 17
Compile Errors: the mirror kept code and status only. The shape is the contract
in ``_history_store``'s docstring; these tests pin it.
"""

from __future__ import annotations

import json
from typing import TYPE_CHECKING

from leetcode_guard import _history_store
from leetcode_guard._attempt_store import merge_submissions
from leetcode_guard._history_failure import TEXT_CAP
from leetcode_guard._history_queries import HistoryPage
from leetcode_guard.tests._attempt_helpers import T0
from leetcode_guard.tests._history_helpers import Remote, mirror, row, run

if TYPE_CHECKING:
    from pathlib import Path

    import pytest


def _failures(slug: str) -> dict[str, object]:
    """Submission id -> its stored ``failure`` (``None`` when absent)."""
    return {item["id"]: item.get("failure") for item in mirror(slug)["submissions"]}


def _seed(*statuses: str) -> HistoryPage:
    """A page of ids 1..n (newest last in the list = highest id) with these statuses."""
    rows = [row(n, T0 - 100 + n, status) for n, status in enumerate(statuses, 1)]
    return HistoryPage(tuple(reversed(rows)), has_next=False)


def test_each_failed_status_stores_its_own_detail_and_accepted_none(hmac_key: Path):
    """Compile Error, Runtime Error, Wrong Answer: only what LeetCode filled."""
    merge_submissions([("4", "two-sum", "Accepted", T0)], now=T0)
    page = _seed("Compile Error", "Runtime Error", "Wrong Answer", "Accepted")
    remote = Remote(
        {0: page},
        failure={
            "1": {"compileError": "Line 6: error TS2364"},
            "2": {"runtimeError": "Line 33 in solution.ts", "lastTestcase": "[1]"},
            "3": {
                "lastTestcase": "[[1950,1961]]",
                "expectedOutput": "1960",
                "codeOutput": "1950",
                "totalCorrect": 36,
                "totalTestcases": 53,
            },
        },
    )

    line = run(remote, hmac_key)

    assert line == "two-sum: 4 submissions, 4 with code, 3/3 failed with detail"
    assert _failures("two-sum") == {
        "4": None,
        "3": {
            "kind": "Wrong Answer",
            "lastTestcase": "[[1950,1961]]",
            "expectedOutput": "1960",
            "codeOutput": "1950",
            "totalCorrect": 36,
            "totalTestcases": 53,
        },
        "2": {
            "kind": "Runtime Error",
            "runtimeError": "Line 33 in solution.ts",
            "lastTestcase": "[1]",
        },
        "1": {"kind": "Compile Error", "compileError": "Line 6: error TS2364"},
    }


def test_a_long_message_is_cut_to_the_cap_and_flagged(hmac_key: Path):
    """5000 characters in, exactly 2000 out ending ``\\n[...]``; short ones whole."""
    merge_submissions([("2", "two-sum", "Wrong Answer", T0)], now=T0)
    remote = Remote(
        {0: _seed("Compile Error", "Compile Error")},
        failure={"1": {"compileError": "x" * 5000}, "2": {"compileError": "short"}},
    )

    run(remote, hmac_key)

    cut, whole = _failures("two-sum")["1"], _failures("two-sum")["2"]
    assert isinstance(cut, dict)
    assert len(cut["compileError"]) == TEXT_CAP
    assert cut["compileError"].endswith("\n[...]")
    assert cut["truncated"] is True
    assert whole == {"kind": "Compile Error", "compileError": "short"}


def test_a_text_of_exactly_the_cap_is_not_cut(hmac_key: Path):
    """Only longer text counts as truncated."""
    merge_submissions([("1", "two-sum", "Wrong Answer", T0)], now=T0)
    exact = "y" * TEXT_CAP
    remote = Remote({0: _seed("Wrong Answer")}, failure={"1": {"codeOutput": exact}})

    run(remote, hmac_key)

    assert _failures("two-sum")["1"] == {"kind": "Wrong Answer", "codeOutput": exact}


def _old_mirror(slug: str, *, extra: dict[str, object] | None = None) -> None:
    """A mirror written before ``failure``: three failed rows with code."""
    submissions = [
        {
            "id": str(n),
            "status": "Compile Error",
            "lang": "python3",
            "timestamp": T0 - 100 + n,
            "runtime": "N/A",
            "memory": "N/A",
            "code": f"old-{n}",
            **(extra or {}),
        }
        for n in (3, 2, 1)
    ]
    _history_store.HISTORY_DIR.mkdir(parents=True, exist_ok=True)
    path = _history_store.HISTORY_DIR / f"{slug}.json"
    path.write_text(
        json.dumps(
            {
                "slug": slug,
                "fetched_at": T0 + 10,
                "complete": True,
                "next_offset": 0,
                "submissions": submissions,
            }
        ),
        encoding="utf-8",
    )


def test_an_old_failed_row_with_code_is_backfilled_newest_first(
    monkeypatch: pytest.MonkeyPatch, hmac_key: Path
):
    """The budget bounds each run; the oldest rows wait for the next one."""
    monkeypatch.setattr("leetcode_guard._history_sync.CODE_BUDGET", 2)
    merge_submissions([("3", "two-sum", "Compile Error", T0 - 97)], now=T0)
    _old_mirror("two-sum")
    remote = Remote({}, failure={n: {"compileError": f"msg-{n}"} for n in "123"})

    first = run(remote, hmac_key)
    second = run(remote, hmac_key)

    assert remote.code_calls == ["3", "2", "1"]
    assert first == "two-sum: 3 submissions, 3 with code, 2/3 failed with detail"
    assert second == "two-sum: 3 submissions, 3 with code, 3/3 failed with detail"
    assert _failures("two-sum")["3"] == {
        "kind": "Compile Error",
        "compileError": "msg-3",
    }
    assert run(remote, hmac_key) == "idle"


def test_an_empty_detail_marks_the_row_read_and_is_not_asked_again(hmac_key: Path):
    """``{"kind": ...}`` alone: LeetCode had nothing to say."""
    merge_submissions([("1", "two-sum", "Time Limit Exceeded", T0)], now=T0)
    remote = Remote({0: _seed("Time Limit Exceeded")}, failure={"1": {}})

    run(remote, hmac_key)
    assert run(remote, hmac_key) == "idle"

    assert _failures("two-sum")["1"] == {"kind": "Time Limit Exceeded"}
    assert remote.code_calls == ["1"]


def test_failure_reads_that_keep_failing_stop_at_three_apart_from_code(
    hmac_key: Path,
):
    """``failure_tries`` caps at 3 and leaves a held code (and its tries) alone."""
    merge_submissions([("3", "two-sum", "Compile Error", T0 - 97)], now=T0)
    _old_mirror("two-sum")
    remote = Remote({}, failure={"1": None, "2": None, "3": None})

    lines = [run(remote, hmac_key) for _ in range(5)]

    assert remote.code_calls == ["3", "2", "1"] * 3
    assert lines[-1] == "idle"
    rows = mirror("two-sum")["submissions"]
    assert {item["failure_tries"] for item in rows} == {3}
    assert all("code_tries" not in item and "failure" not in item for item in rows)


def test_a_mirror_without_failure_loads_and_saves_unchanged(data_dir: Path):
    """A file from before this change: no ``failure`` anywhere, nothing breaks."""
    _old_mirror("two-sum")
    before = json.loads((_history_store.path_of("two-sum")).read_text("utf-8"))

    _history_store.save(_history_store.load("two-sum"))

    after = json.loads((_history_store.path_of("two-sum")).read_text("utf-8"))
    assert after == before
    assert _history_store.load("two-sum").with_failure() == (0, 3)


def test_an_accepted_row_is_never_asked_for_failure_detail(hmac_key: Path):
    """Accepted rows owe code only; with code held they owe nothing."""
    merge_submissions([("1", "two-sum", "Accepted", T0)], now=T0)
    remote = Remote({0: _seed("Accepted")}, failure={"1": {"compileError": "odd"}})

    assert run(remote, hmac_key) == "two-sum: 1 submission, 1 with code"
    assert _failures("two-sum") == {"1": None}
