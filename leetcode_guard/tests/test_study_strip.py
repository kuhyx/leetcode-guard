"""Tests for the study-mode strip widget (its text is in ``test_study_strip_text``).

Tk is a MagicMock, so these assert on what was asked of Tk. The placement test
uses two outputs on purpose: against a single output a bug that always picked
surface zero would pass.
"""

from __future__ import annotations

import logging
import tkinter as tk
from types import SimpleNamespace
from unittest.mock import MagicMock

from gatelock import LockConfig

from leetcode_guard import _glyphs as g
from leetcode_guard._study_strip import StudyStrip, build_strip
from leetcode_guard._study_strip_text import StripText

CONFIG = LockConfig()


def rect(x: int = 0, y: int = 0, width: int = 1920, height: int = 1080):
    """An output rectangle, full-HD at the origin unless told otherwise."""
    return SimpleNamespace(x=x, y=y, width=width, height=height)


def build(*, on_back=None, at=None, text: StripText | None = None) -> StudyStrip:
    """A strip on a mocked parent showing one owed solve."""
    return build_strip(
        MagicMock(),
        CONFIG,
        text if text is not None else StripText(needed=1),
        rect=at if at is not None else rect(),
        on_back=on_back or (lambda: None),
    )


def index_of(calls, needle: str) -> int:
    """Position of the first recorded call whose name matches exactly."""
    for position, call in enumerate(calls):
        if call[0] == needle:
            return position
    seen = [c[0] for c in calls]
    message = f"{needle} not called; got {seen}"
    raise AssertionError(message)


# -- construction ----------------------------------------------------------


def test_overrideredirect_is_set_before_the_geometry(tk_mock):
    """Set after mapping it is ignored, and the strip lands wherever the window
    manager feels like putting it."""
    build()

    calls = tk_mock.Toplevel.return_value.mock_calls
    assert index_of(calls, "withdraw") < index_of(calls, "overrideredirect")
    assert index_of(calls, "overrideredirect") < index_of(calls, "geometry")
    assert index_of(calls, "geometry") < index_of(calls, "deiconify")


def test_it_asks_to_stay_on_top(tk_mock):
    """The strip window asks Tk to stay topmost."""
    build()

    tk_mock.Toplevel.return_value.attributes.assert_called_with("-topmost", 1)


def test_it_sits_on_the_rectangle_it_was_given_not_the_whole_x_screen(tk_mock):
    """The root spans every display, so screen-width arithmetic would park this
    on the far monitor of a two-monitor desk."""
    build(at=rect(x=1920, y=0, width=2560, height=1440))

    geometry = tk_mock.Toplevel.return_value.geometry.call_args[0][0]
    _size, _, offset = geometry.partition("+")
    assert offset.startswith("41")  # 1920 + 2560 - 320 - 16 = 4144


def test_the_back_button_is_wired_and_is_not_styled_as_destructive(tk_mock):
    """Returning to the lock is the ordinary path; danger belongs to the
    escape hatch."""
    pressed: list[str] = []
    build(on_back=lambda: pressed.append("back"))

    back = next(
        call
        for call in tk_mock.Button.call_args_list
        if call.kwargs.get("text") == g.BACK
    )
    back.kwargs["command"]()

    assert pressed == ["back"]
    assert back.kwargs["bg"] == CONFIG.palette.accent
    assert back.kwargs["bg"] != CONFIG.palette.danger


def test_it_says_what_it_is_and_what_is_owed(tk_mock):
    """The title names study mode and the canvas draws one hollow dot per solve
    owed; no label carries a time."""
    build()

    texts = [str(call.kwargs.get("text", "")) for call in tk_mock.Label.call_args_list]
    assert g.WATCHING in texts
    assert not any(":" in text for text in texts)
    assert tk_mock.Canvas.return_value.create_oval.call_count == 1


# -- ticking ---------------------------------------------------------------


def test_the_tick_refreshes_the_dots_and_re_lifts(tk_mock):
    """Nothing else is keeping this on top: the recovery loop is stopped, which
    is the entire reason study mode works at all."""
    strip = build()
    canvas = tk_mock.Canvas.return_value
    canvas.create_oval.reset_mock()
    strip.window.lift.reset_mock()

    strip.tick(StripText(needed=2, earned=1))

    assert canvas.create_oval.call_count == 3
    strip.window.lift.assert_not_called()  # nothing covers it: no X round trip
    strip._on_visibility(SimpleNamespace(state="VisibilityPartiallyObscured"))
    strip.tick(StripText(needed=2, earned=1))
    strip.window.lift.assert_called_once()
    strip.tick(StripText(needed=2, earned=1))
    strip.window.lift.assert_called_once()  # lifted once per cover, not per tick


def test_a_steady_tick_leaves_the_title_alone(tk_mock):
    """Reconfiguring an unchanged title still redraws it: an X request a second."""
    strip = build()
    label = strip._title.label
    label.configure.reset_mock()

    strip.tick(StripText(needed=1))
    strip.tick(StripText(needed=1))
    label.configure.assert_not_called()
    strip.tick(StripText(needed=1, fast_path_down=True))
    label.configure.assert_called_once()


def test_a_cleared_cover_is_noted(tk_mock):
    """Only a fully visible strip stops asking to be lifted."""
    strip = build()
    strip._on_visibility(SimpleNamespace(state="VisibilityUnobscured"))
    assert strip._covered is False


def test_scheduling_drives_the_tick_from_a_supplier():
    """schedule() keeps ticking with fresh text from the supplier until stopped."""
    strip = build()
    strip.window.after = MagicMock(side_effect=lambda _ms, fn: fn() or "job")

    calls = {"n": 0}

    def supply() -> StripText:
        calls["n"] += 1
        if calls["n"] > 2:
            strip.destroy()
        return StripText(needed=1)

    strip.schedule(supply)

    assert calls["n"] >= 2


def test_a_tick_after_destroy_does_nothing(tk_mock):
    """A destroyed strip ignores a late tick and writes no label."""
    strip = build()
    strip.destroy()
    label = tk_mock.Label.return_value
    label.reset_mock()
    tk_mock.Canvas.return_value.reset_mock()

    strip.tick(StripText(needed=3))

    label.configure.assert_not_called()
    tk_mock.Canvas.return_value.create_oval.assert_not_called()


def test_scheduling_after_destroy_does_nothing():
    """A destroyed strip books no further tick."""
    strip = build()
    strip.destroy()
    strip.window.after.reset_mock()

    strip.schedule(lambda: StripText(needed=1))

    strip.window.after.assert_not_called()


def test_a_tick_that_raises_stops_the_strip_rather_than_the_lock(caplog):
    """A raised exception inside a Tk callback while the lock is stood down is
    not something to find out about later."""
    strip = build()
    strip._covered = True
    strip.window.lift.side_effect = tk.TclError("window is gone")

    with caplog.at_level(logging.WARNING):
        strip.tick(StripText(needed=1))

    # Stopped: a later schedule() no longer books a tick.
    strip.window.after.reset_mock()
    strip.schedule(lambda: StripText(needed=1))
    strip.window.after.assert_not_called()
    assert caplog.records


# -- teardown --------------------------------------------------------------


def test_destroy_cancels_the_tick_and_the_window():
    """destroy() cancels the pending tick and destroys the window."""
    strip = build()
    strip.window.after.return_value = "job-1"
    strip.schedule(lambda: StripText(needed=1))

    strip.destroy()

    strip.window.after_cancel.assert_called_once_with("job-1")
    strip.window.destroy.assert_called_once()


def test_destroy_is_idempotent():
    """A second destroy() does not destroy the window again."""
    strip = build()

    strip.destroy()
    strip.destroy()

    strip.window.destroy.assert_called_once()


def test_a_destroy_that_raises_is_logged_not_propagated(caplog):
    """A Tk error during destroy is logged and swallowed."""
    strip = build()
    strip.window.destroy.side_effect = tk.TclError("already gone")

    with caplog.at_level(logging.WARNING):
        strip.destroy()

    assert caplog.records
