"""Keep gatelock's per-output machinery off the real machine.

Patching ``tk`` inside :mod:`leetcode_guard` is not enough. Since gatelock
v0.2.0 ``LockWindow`` builds one real ``tk.Toplevel`` per live output through
*gatelock's own* ``tk``. Over a MagicMock root that sends real tkinter into
unbounded mock recursion, so the suite **hangs** instead of failing -- far
harder to diagnose than an error, and exactly what this module prevents.

Copied from screen-locker, which hit the hang first.
"""

from __future__ import annotations

from typing import TYPE_CHECKING
from unittest.mock import MagicMock, patch

from gatelock import Output, OutputRect
import pytest

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

FAKE_OUTPUTS = (
    Output("DP-0", connected=True, rect=OutputRect(0, 0, 1920, 1080), primary=True),
)
"""One live output by default, so the Tk-screen fallback -- which would call
``int()`` on a MagicMock -- is never reached."""

TWO_OUTPUTS = (
    Output("DP-0", connected=True, rect=OutputRect(0, 0, 3840, 2160), primary=True),
    Output("HDMI-0", connected=True, rect=OutputRect(3840, 0, 2560, 1440)),
)
"""The real desk. Opt in with ``dual_output`` for anything asserting that work
fans out across monitors: against ``FAKE_OUTPUTS`` a loop that only ever
touched the primary passes every assertion."""


def _make_toplevel(_parent: object = None, **_kwargs: object) -> MagicMock:
    """A Toplevel stand-in for gatelock's per-output surfaces."""
    window = MagicMock()
    window.winfo_children.return_value = []
    return window


@pytest.fixture(autouse=True)
def _hermetic_gatelock(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> Iterator[None]:
    """Block every path from the lock to the real display or machine.

    The runtime dir is redirected too, so a test can never reach the real
    ``$XDG_RUNTIME_DIR`` and stand a *production* locker down through the
    arbiter.
    """
    monkeypatch.setenv("GATELOCK_RUNTIME_DIR", str(tmp_path / "gatelock-runtime"))
    # gatelock sleeps 1.5 s at every startup; hundreds of tests pay it.
    monkeypatch.setattr("gatelock._queue.STARTUP_GRACE_SECONDS", 0.0)
    # ``_vt_guard.install`` rebinds two gatelock names; undone after each test.
    monkeypatch.setattr("gatelock._recovery.disable_vt_switching", MagicMock())
    monkeypatch.setattr("gatelock._window.restore_vt_switching", MagicMock())
    monkeypatch.setattr("leetcode_guard._vt_guard._State.restored", False)
    monkeypatch.setattr("leetcode_guard._vt_guard._State.devices", None)
    with (
        patch("gatelock._surfaces.tk.Toplevel", side_effect=_make_toplevel),
        patch("gatelock._outputs.RandrBackend.create", return_value=None),
        patch("gatelock._outputs.scan_xrandr", return_value=FAKE_OUTPUTS),
        patch("gatelock._detect._RandrEventSource.start", return_value=False),
        # The production run waits for an X server before its first fetch, and
        # the default probe opens a real Tk root through gatelock's own
        # tkinter -- the one module the stub does not cover. Unpatched, a
        # production-path test would wait forever on a headless runner.
        patch("leetcode_guard._cli.wait_for_x_server", return_value=True),
    ):
        yield


@pytest.fixture
def dual_output(_hermetic_gatelock: None) -> Iterator[None]:
    """Re-scan as a two-monitor desk, layered over the single-output default.

    Depends on ``_hermetic_gatelock`` so pytest applies it second; the
    ``scan_xrandr`` patch here has to be the one that wins.
    """
    with patch("gatelock._outputs.scan_xrandr", return_value=TWO_OUTPUTS):
        yield
