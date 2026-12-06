"""The poll's disk work runs on the executor; the Tk thread only paints (c890f31a)."""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import sys
from typing import TYPE_CHECKING

from leetcode_guard._daycost import local_today
from leetcode_guard._ledger_entries import credit_entry
from leetcode_guard._ledger_io import (
    Ledger,
    append,
    load_ledger,
    save_ledger,
    share,
    snapshot,
)
from leetcode_guard._poll_worker import PolledWork
from leetcode_guard._submissions import ProbeStatus
from leetcode_guard.tests._guard_factories import probe_of
from leetcode_guard.tests._ledger_fixtures import submission
from leetcode_guard.tests.test_lock_progress import (
    MONDAY_NOW,
    MONDAY_ROW,
    shortfall_guard,
)

if TYPE_CHECKING:
    from pathlib import Path

_TK_OPENS: list[str] = []
_ARMED: list[bool] = [False]


def _audit(event: str, args: tuple[object, ...]) -> None:
    """Record a file open or rename made while armed (the test is the Tk thread)."""
    if _ARMED[0] and event in {"open", "os.rename"}:
        _TK_OPENS.append(f"{event} {args[0]}")


sys.addaudithook(_audit)


def _row(sid: str, key: Path):
    return credit_entry(
        submission(sid), day=local_today(now=MONDAY_NOW), now=MONDAY_NOW, key_file=key
    )


def test_a_tick_delivered_to_tk_touches_no_file(tmp_path: Path, hmac_key: Path):
    """Worked on the executor, then folded and decided on the Tk thread: no open."""
    guard = shortfall_guard(tmp_path, hmac_key, "new-1", demo_mode=False)
    with ThreadPoolExecutor(max_workers=1) as pool:
        polled = pool.submit(guard.poll_work).result()
    painted: list[object] = []
    guard.repaint = lambda probe, read=None: painted.append(read)
    _TK_OPENS.clear()
    _ARMED[0] = True
    try:
        guard.deliver_poll_result(polled)
        guard.root.after.call_args.args[1]()
    finally:
        _ARMED[0] = False

    assert _TK_OPENS == []
    assert painted
    assert MONDAY_ROW.format(1) in guard.ledger.entries


def test_the_worker_rows_reach_the_tk_ledger_and_the_file(
    tmp_path: Path, hmac_key: Path
):
    """A solve credit is saved by the worker and appended in memory by Tk."""
    guard = shortfall_guard(tmp_path, hmac_key, "n-1", "n-2", "n-3", demo_mode=False)

    polled = guard.poll_work()
    guard.deliver_poll_result(polled)

    assert polled.gained
    assert {"ac:n-1", "ac:n-2", "ac:n-3"} <= set(guard.ledger.entries)
    on_disk = load_ledger(tmp_path / "ledger.json", key_file=hmac_key)
    assert {"ac:n-1", "ac:n-2", "ac:n-3"} <= set(on_disk.entries)


def test_a_crashed_check_is_counted_as_unverifiable(tmp_path: Path, hmac_key: Path):
    """``check`` raising still gives a probe the blind-time count can use."""
    guard = shortfall_guard(tmp_path, hmac_key, demo_mode=False)

    def boom():
        raise RuntimeError("bad cookie jar")

    guard.check = boom
    polled = guard.poll_work()

    assert isinstance(polled, PolledWork)
    assert polled.probe.status is ProbeStatus.UNVERIFIABLE
    before = guard.poller.state.consecutive_unverifiable
    guard.deliver_poll_result(polled)
    assert guard.poller.state.consecutive_unverifiable == before + 1


def test_a_bare_probe_is_still_accepted(tmp_path: Path, hmac_key: Path):
    """The pre-worker hand-over (a probe, or ``None``) works, doing the work on Tk."""
    guard = shortfall_guard(tmp_path, hmac_key, "new-1", demo_mode=False)

    guard.on_poll_result(guard.check())
    guard.on_poll_result(None)

    assert MONDAY_ROW.format(1) in guard.ledger.entries


def test_a_tk_row_survives_the_workers_later_save(tmp_path: Path, hmac_key: Path):
    """Tk saves its copy (an escape row); the worker's older copy saves after."""
    path = tmp_path / "ledger.json"
    share(path)
    tk_copy = Ledger()
    worker_copy = snapshot(tk_copy)
    append(tk_copy, [_row("tk-1", hmac_key)])
    save_ledger(path, tk_copy)
    append(worker_copy, [_row("w-1", hmac_key)])

    save_ledger(path, worker_copy)

    assert set(load_ledger(path, key_file=hmac_key).entries) == {"ac:tk-1", "ac:w-1"}


def test_a_worker_row_survives_the_tks_later_save(tmp_path: Path, hmac_key: Path):
    """The reverse: the worker saves first, Tk's copy (without it) saves after."""
    path = tmp_path / "ledger.json"
    share(path)
    tk_copy = Ledger()
    worker_copy = snapshot(tk_copy)
    append(worker_copy, [_row("w-1", hmac_key)])
    save_ledger(path, worker_copy)
    append(tk_copy, [_row("tk-1", hmac_key)])

    save_ledger(path, tk_copy)

    assert set(load_ledger(path, key_file=hmac_key).entries) == {"ac:tk-1", "ac:w-1"}


def test_an_unshared_file_is_written_exactly_as_passed(tmp_path: Path, hmac_key: Path):
    """Only a file the lock shares keeps foreign rows; any other is overwritten."""
    path = tmp_path / "other.json"
    first = Ledger()
    append(first, [_row("a-1", hmac_key)])
    save_ledger(path, first)

    save_ledger(path, Ledger())

    assert not load_ledger(path, key_file=hmac_key).entries


def test_the_same_snapshot_is_independent_of_its_source():
    """Appending to the copy leaves the original alone."""
    source = Ledger()
    copy = snapshot(source)
    copy.entries.update(x=None)
    assert "x" not in source.entries
