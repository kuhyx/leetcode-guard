"""A window path that does not wait for X exits 3 when there is none (99bc07ea).

2026-12-19 a demo screenshot ran the lock on ``DISPLAY=:81`` with no Xvfb
there: ``GateRoot()`` raised ``TclError: couldn't connect to display`` uncaught,
and the error reporter filed it as a crash. The demo and ``--tomorrow`` now ask
the quiet probe once first; the production wait is untouched (unbounded).
"""

from __future__ import annotations

import tkinter as tk
from typing import TYPE_CHECKING

import pytest

from leetcode_guard import _cli, _tomorrow
from leetcode_guard._evening import EXIT_NO_X
from leetcode_guard._gate import decide
from leetcode_guard._ledger_io import Ledger
from leetcode_guard.tests._ledger_fixtures import NOW

if TYPE_CHECKING:
    from unittest.mock import MagicMock


def _refuse(tk_mock: MagicMock, monkeypatch: pytest.MonkeyPatch) -> None:
    """No X server on ``:81``: every ``tk.Tk()`` raises as libX11 does."""
    tk_mock.Tk.side_effect = tk.TclError('couldn\'t connect to display ":81"')
    monkeypatch.setenv("DISPLAY", ":81")


@pytest.mark.usefixtures("data_dir")
def test_the_demo_with_no_x_server_exits_3_and_builds_no_window(
    tk_mock, monkeypatch, capsys
) -> None:
    """No crash, no instance lock, no guard: one line saying why."""
    _refuse(tk_mock, monkeypatch)
    monkeypatch.setattr(
        _cli, "acquire_instance", lambda _path: pytest.fail("took the lock")
    )
    monkeypatch.setattr(
        _cli, "LeetcodeGuard", lambda **_kw: pytest.fail("built a window")
    )

    assert _cli.main([]) == EXIT_NO_X
    assert "demo lock: no X server on :81; no window opened" in capsys.readouterr().err


@pytest.mark.usefixtures("data_dir")
def test_tomorrows_preview_with_no_x_server_exits_3_and_builds_no_window(
    tk_mock, monkeypatch, capsys
) -> None:
    """A locked tomorrow with no display: no client, no guard, exit 3."""
    _refuse(tk_mock, monkeypatch)
    locked = decide(Ledger(), day=NOW.date(), now=NOW)
    assert locked.locked
    monkeypatch.setattr(_tomorrow, "decide_tomorrow", lambda: locked)
    monkeypatch.setattr(
        _tomorrow, "build_client", lambda: pytest.fail("should not reach out")
    )
    monkeypatch.setattr(
        _tomorrow, "TomorrowGuard", lambda **_kw: pytest.fail("built a window")
    )

    assert _cli.main(["--tomorrow"]) == EXIT_NO_X
    assert "tomorrow's preview: no X server on :81" in capsys.readouterr().err


def test_production_still_waits_rather_than_probing_once(monkeypatch) -> None:
    """The arming run keeps the unbounded wait: it never takes the exit-3 path."""
    monkeypatch.setattr(
        _cli, "no_display", lambda _what: pytest.fail("production probed once")
    )
    waited: list[bool] = []

    class _StopError(Exception):
        pass

    def stop(**_kw: object) -> None:
        waited.append(True)
        raise _StopError

    monkeypatch.setattr(_cli, "wait_for_x_server", stop)
    with pytest.raises(_StopError):
        _cli.main(["--production"])
    assert waited == [True]
