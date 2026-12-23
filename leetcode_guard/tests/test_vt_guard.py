"""The VT re-assert runs off the Tk thread (leetcode-guard:c890f31a21)."""

from __future__ import annotations

import logging
import subprocess
import threading
from typing import TYPE_CHECKING
from unittest.mock import MagicMock

import gatelock._recovery
import gatelock._window
import pytest

from leetcode_guard import _vt_guard
from leetcode_guard.tests._vt_support import (
    _DISABLE,
    _OFF,
    _ON,
    _QUERY,
    _RESTORE,
    _SETXKBMAP,
    _WAIT,
    _calls,
    _join_worker,
    _keymap,
    _SlowSetxkbmap,
)

if TYPE_CHECKING:
    from collections.abc import Callable, Iterator
    from pathlib import Path


@pytest.fixture(autouse=True, scope="module")
def _which_is_given_back() -> Iterator[None]:
    """No test here may leave its ``shutil.which`` stand-in for the next file."""
    real = _vt_guard.shutil.which
    yield
    assert _vt_guard.shutil.which is real


@pytest.fixture(autouse=True)
def _devices(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> Iterator[None]:
    """A private input device list; free the in-flight slot afterwards."""
    devices = tmp_path / "devices"
    devices.write_text('N: Name="keyboard"\n')
    monkeypatch.setattr(_vt_guard, "_INPUT_DEVICES", devices)
    yield
    if _vt_guard._IN_FLIGHT.locked():
        _vt_guard._IN_FLIGHT.release()


@pytest.fixture
def run(monkeypatch: pytest.MonkeyPatch) -> MagicMock:
    """Stand-in for ``subprocess.run`` and a fixed ``setxkbmap`` path.

    Both go through ``monkeypatch``: a test that sets ``which`` again does it
    with ``monkeypatch`` too, and two undo lists gave the stand-in back last.
    """
    mock = MagicMock()
    monkeypatch.setattr(_vt_guard.shutil, "which", MagicMock(return_value=_SETXKBMAP))
    monkeypatch.setattr(_vt_guard.subprocess, "run", mock)
    return mock


def _twice() -> None:
    for _ in range(2):
        _vt_guard.reassert_in_background()
        _join_worker()


def test_reassert_returns_while_setxkbmap_is_still_running(run: MagicMock) -> None:
    """The Tk tick is not held for the keymap rebuild, nor do requests pile up."""
    slow = _SlowSetxkbmap()
    run.side_effect = slow
    assert _vt_guard.reassert_in_background() is True
    assert slow.started.wait(_WAIT)
    assert slow.calls == [_DISABLE]
    assert _vt_guard.reassert_in_background() is True  # no second setxkbmap
    slow.release.set()
    _join_worker()
    assert slow.calls == [_DISABLE]
    assert run.call_args.kwargs["timeout"] == _vt_guard._TIMEOUT_SECONDS
    assert not _vt_guard._IN_FLIGHT.locked()


def test_a_later_request_loads_no_keymap_while_vt_is_still_off(run: MagicMock) -> None:
    """A keymap load re-reads the EDID and froze X for 2 s: only read the options."""
    run.side_effect = _keymap(_OFF).side_effect
    _twice()
    assert _calls(run) == [_DISABLE, _QUERY]


def test_a_later_request_disables_again_once_the_option_is_gone(
    run: MagicMock, caplog: pytest.LogCaptureFixture
) -> None:
    """Something reset the keymap's options: VT is disabled again, loudly."""
    run.side_effect = _keymap(_ON).side_effect
    with caplog.at_level(logging.WARNING):
        _twice()
    assert _calls(run) == [_DISABLE, _QUERY, _DISABLE]
    assert "lost srvrkeys:none" in caplog.text


def test_a_new_input_device_disables_again_without_asking(run: MagicMock) -> None:
    """A keyboard plugged in mid-lock can carry the default keymap."""
    run.side_effect = _keymap(_OFF).side_effect
    _vt_guard.reassert_in_background()
    _join_worker()
    _vt_guard._INPUT_DEVICES.write_text('N: Name="keyboard"\nN: Name="usb"\n')
    _vt_guard.reassert_in_background()
    _join_worker()
    assert _calls(run) == [_DISABLE, _DISABLE]


@pytest.mark.parametrize(
    "failure", [OSError("no X"), subprocess.TimeoutExpired(_QUERY, 10)]
)
def test_a_failed_query_disables_again(
    run: MagicMock, caplog: pytest.LogCaptureFixture, failure: Exception
) -> None:
    """No answer is not proof VT is still off: re-assert, and say why."""
    _vt_guard.reassert_in_background()
    _join_worker()
    run.side_effect = [failure, None]
    with caplog.at_level(logging.WARNING):
        _vt_guard.reassert_in_background()
        _join_worker()
    assert _calls(run) == [_DISABLE, _QUERY, _DISABLE]
    assert "-query failed" in caplog.text


def test_an_unreadable_device_list_disables_every_time(
    run: MagicMock,
    caplog: pytest.LogCaptureFixture,
    monkeypatch: pytest.MonkeyPatch,
    tmp_path: Path,
) -> None:
    """Without the device list a hotplug cannot be seen: never skip."""
    monkeypatch.setattr(_vt_guard, "_INPUT_DEVICES", tmp_path / "missing")
    run.side_effect = _keymap(_OFF).side_effect
    with caplog.at_level(logging.WARNING):
        _twice()
    assert _calls(run) == [_DISABLE, _DISABLE]
    assert "Could not read" in caplog.text


def test_install_records_the_devices_the_arming_disable_covers(
    run: MagicMock,
) -> None:
    """The first tick after arming already skips the keymap load."""
    _vt_guard.install()
    run.side_effect = _keymap(_OFF).side_effect
    _vt_guard.reassert_in_background()
    _join_worker()
    assert _calls(run) == [_QUERY]


def test_a_hung_setxkbmap_is_cut_off_and_the_slot_freed(
    run: MagicMock, caplog: pytest.LogCaptureFixture
) -> None:
    """A timeout is logged, frees the slot and does not kill the worker."""
    run.side_effect = subprocess.TimeoutExpired(_DISABLE, 10)
    with caplog.at_level(logging.WARNING):
        _vt_guard.reassert_in_background()
        _join_worker()
    assert "did not finish" in caplog.text
    assert not _vt_guard._IN_FLIGHT.locked()


def test_missing_setxkbmap_is_logged_not_run(
    run: MagicMock,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    """No ``setxkbmap`` on the PC: say so, as gatelock does, and run nothing."""
    monkeypatch.setattr(_vt_guard.shutil, "which", MagicMock(return_value=None))
    with caplog.at_level(logging.WARNING):
        _vt_guard.reassert_in_background()
        _join_worker()
    assert "VT switching stays enabled" in caplog.text
    run.assert_not_called()


@pytest.mark.parametrize(
    ("finish", "expected"),
    [
        (_vt_guard.restore_after_reassert, [_DISABLE, _RESTORE]),
        (_vt_guard.wait_for_reassert, [_DISABLE]),
    ],
)
def test_restore_and_study_wait_for_a_reassert_in_flight(
    run: MagicMock, finish: Callable[[], None], expected: list[list[str]]
) -> None:
    """VT is restored after the worker, so a late worker cannot undo it."""
    slow = _SlowSetxkbmap()
    run.side_effect = slow
    _vt_guard.reassert_in_background()
    assert slow.started.wait(_WAIT)
    done = threading.Event()
    waiter = threading.Thread(target=lambda: (finish(), done.set()))
    waiter.start()
    assert not done.wait(0.2)
    slow.release.set()
    waiter.join(_WAIT)
    assert done.is_set()
    assert _calls(run) == expected


def test_a_thread_that_cannot_start_frees_the_slot(
    run: MagicMock, monkeypatch: pytest.MonkeyPatch
) -> None:
    """No worker means no one to release the slot: do it here and re-raise."""
    monkeypatch.setattr(
        _vt_guard.threading.Thread, "start", MagicMock(side_effect=RuntimeError("x"))
    )
    with pytest.raises(RuntimeError):
        _vt_guard.reassert_in_background()
    assert not _vt_guard._IN_FLIGHT.locked()
    run.assert_not_called()


def test_no_reassert_after_restore(run: MagicMock) -> None:
    """Once the lock restored VT switching, a late tick must not disable it."""
    _vt_guard.restore_after_reassert()
    run.reset_mock()
    _vt_guard.reassert_in_background()
    _join_worker()
    run.assert_not_called()
    assert not _vt_guard._IN_FLIGHT.locked()


def test_install_routes_gatelock_through_the_guard_and_reopens_it(
    run: MagicMock,
) -> None:
    """Both hooks are rebound; a new lock in the same process re-asserts again."""
    _vt_guard.restore_after_reassert()
    _vt_guard.install()
    assert gatelock._recovery.disable_vt_switching is _vt_guard.reassert_in_background
    assert gatelock._window.restore_vt_switching is _vt_guard.restore_after_reassert
    run.reset_mock()
    _vt_guard.reassert_in_background()
    _join_worker()
    assert _calls(run)[-1] == _DISABLE
