"""Tests for the watch that notices a window over the study strip.

X is faked: a stack of windows, bottom first. The real thing (i3 and picom) is
``scripts/verify_strip_compositor.py``.
"""

from __future__ import annotations

import logging
from types import SimpleNamespace
from unittest.mock import MagicMock

import pytest

from leetcode_guard import _strip_cover
from leetcode_guard._strip_cover import CoverWatch, is_covered
from leetcode_guard._study_strip_text import StripText
from leetcode_guard.tests.test_study_strip import build

X = SimpleNamespace(IsViewable=2, InputOutput=1, SubstructureNotifyMask=1 << 19)


class GoneError(Exception):
    """The window was closed while we looked."""


class Window:
    """One X window: where it is, whether it shows, and its parent."""

    def __init__(self, x: int = 0, *, state: int = 2, win_class: int = 1) -> None:
        self.box = SimpleNamespace(x=x, y=0, width=100, height=100)
        self.attributes = SimpleNamespace(map_state=state, win_class=win_class)
        self.tree = SimpleNamespace(parent=None, children=[])
        self.closed = False

    def query_tree(self) -> SimpleNamespace:
        """The parent and the children, bottom first."""
        return self.tree

    def get_attributes(self) -> SimpleNamespace:
        """The map state and the class, or the error of a closed window."""
        if self.closed:
            raise GoneError
        return self.attributes

    def get_geometry(self) -> SimpleNamespace:
        """The rectangle."""
        return self.box


def screen(*others: Window, below: bool = False) -> tuple[Window, Window]:
    """A root with the strip's wrapper and ``others`` above it; and Tk's window."""
    root, wrapper, inner = Window(), Window(), Window()
    root.tree.children = [*others, wrapper] if below else [wrapper, *others]
    wrapper.tree.parent = root
    inner.tree.parent = wrapper
    return root, inner


def closed() -> Window:
    """A window that is gone by the time it is looked at."""
    window = Window()
    window.closed = True
    return window


# -- what counts as covered ------------------------------------------------


@pytest.mark.parametrize(
    ("others", "below", "covered"),
    [
        ([], False, False),
        ([Window(x=50)], False, True),
        ([Window(x=50)], True, False),  # under the strip
        ([Window(x=100)], False, False),  # beside it, edges touching
        ([Window(state=0)], False, False),  # another workspace: not mapped
        ([Window(win_class=2)], False, False),  # an input-only window draws nothing
        ([closed()], False, False),
        ([closed(), Window()], False, True),  # one closing hides no other
    ],
)
def test_only_a_visible_window_above_and_over_the_strip_covers_it(
    others, below, covered
):
    """The strip is Tk's inner window: X stacks its wrapper."""
    root, inner = screen(*others, below=below)
    assert is_covered(root, inner, X, GoneError) is covered


# -- the thread ------------------------------------------------------------


@pytest.fixture
def xerror() -> SimpleNamespace:
    """The ``Xlib.error`` names the watch asks for."""
    names = ("DisplayError", "XauthError", "ConnectionClosedError", "XError")
    return SimpleNamespace(**dict.fromkeys(names, GoneError))


def fake_display(root: Window, inner: Window, pending: list[int]) -> MagicMock:
    """A connection whose ``pending_events`` answers from ``pending``."""
    root.change_attributes = MagicMock()
    display = MagicMock()
    display.screen.return_value.root = root
    display.create_resource_object.return_value = inner
    display.pending_events.side_effect = pending
    return display


def test_it_looks_at_the_start_and_after_each_change_only(monkeypatch, xerror):
    """No change, no look: a quiet screen costs X nothing."""
    root, inner = screen(Window())
    # Asked three times a round: round 1 is quiet, in round 2 two events come,
    # in round 3 one is waiting already, so it does not sleep in ``select``.
    display = fake_display(root, inner, [0, 0, 0, 0, 2, 2, 1, 1, 1, 0, 0, 0])
    monkeypatch.setattr(_strip_cover.select, "select", waits := MagicMock())
    monkeypatch.setattr(_strip_cover, "_SETTLE_S", 0)
    seen: list[int] = []

    def on_covered() -> None:
        seen.append(waits.call_count)
        if len(seen) == 3:
            watch.stop()

    watch = CoverWatch(7, on_covered)
    xdisplay = SimpleNamespace(Display=lambda: display)
    watch._run(xdisplay, X, xerror)

    assert seen == [0, 2, 2]  # at the start, and not again before the events
    assert display.next_event.call_count == 3
    root.change_attributes.assert_called_once_with(event_mask=X.SubstructureNotifyMask)
    display.close.assert_called_once()


@pytest.mark.parametrize(("stopped", "warned"), [(False, True), (True, False)])
def test_a_lost_connection_ends_the_watch(caplog, xerror, *, stopped, warned):
    """Said out loud, unless the strip was already coming down."""
    watch = CoverWatch(7, MagicMock())

    def refuse() -> None:
        if stopped:
            watch.stop()
        raise GoneError

    with caplog.at_level(logging.WARNING):
        watch._run(SimpleNamespace(Display=refuse), X, xerror)
    assert ("cover watch ended" in caplog.text) is warned


def test_start_runs_the_watch_on_its_own_thread(monkeypatch, xerror):
    """Never the Tk thread: an X stall there froze the lock."""
    modules = (MagicMock(), X, xerror)
    monkeypatch.setattr(_strip_cover, "load_xlib", lambda *_names: modules)
    monkeypatch.setattr(_strip_cover.threading, "Thread", thread := MagicMock())
    watch = CoverWatch(7, MagicMock())
    assert watch.start() is True
    assert thread.call_args.kwargs["target"] == watch._run
    assert thread.call_args.kwargs["args"] == modules
    assert thread.call_args.kwargs["daemon"] is True
    thread.return_value.start.assert_called_once()


def test_without_xlib_it_says_so_and_goes_on(caplog):
    """The suite's own default (conftest): no python-xlib."""
    with caplog.at_level(logging.WARNING):
        assert CoverWatch(7, MagicMock()).start() is False
    assert "no python-xlib" in caplog.text


# -- the strip it serves ---------------------------------------------------


def test_the_strip_lifts_once_on_the_tick_after_a_report(tk_mock):
    """The report comes off the Tk thread, so it may only set a flag. X calling
    the strip visible (always, under a compositor) must not undo it."""
    strip = build()
    strip.window.lift.reset_mock()
    strip._watch._on_covered()
    strip._on_visibility(SimpleNamespace(state="VisibilityUnobscured"))
    strip.window.lift.assert_not_called()
    strip.tick(StripText(needed=1))
    strip.tick(StripText(needed=1))
    strip.window.lift.assert_called_once()


def test_the_watch_lives_as_long_as_the_strip(tk_mock):
    """It starts with the tick and ends with the window."""
    strip = build()
    strip._watch.start = MagicMock()
    strip.schedule(lambda: StripText(needed=1))
    strip._watch.start.assert_called_once()
    assert not strip._watch._stop.is_set()
    strip.destroy()
    assert strip._watch._stop.is_set()
