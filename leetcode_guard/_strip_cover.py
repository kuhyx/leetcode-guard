"""Notice that a window went over the study strip, also under a compositor.

The strip used to lift itself on Tk's ``<Visibility>``. With a compositor
(picom) every window is drawn off-screen, so X never calls one covered and
that event never comes. An i3 restart makes every window frame anew above the
strip, so it showed on an empty workspace and vanished behind the first terminal
(laptop, 2026-12-24; ``scripts/verify_strip_compositor.py``). A ``lift()`` every
second is no way back: each is an X round trip on the Tk thread, and an X stall
froze it (c890f31a).

So a thread with its own X connection listens for windows of the root being
mapped, moved or restacked, then looks at what is stacked above the strip. It
sends nothing while no window changes, and an X stall blocks only the thread.

**It never touches Tk**: it only calls ``on_covered``, which must do no more
than set a flag. Without python-xlib the ``<Visibility>`` binding is all there is.
"""

from __future__ import annotations

import contextlib
import logging
import select
import threading
from typing import TYPE_CHECKING, Final, Protocol

from gatelock._xlib import load_xlib, xlib_failures

if TYPE_CHECKING:
    from collections.abc import Callable
    from types import ModuleType

_logger: Final = logging.getLogger(__name__)

_SELECT_TIMEOUT_S: Final = 0.5
"""How long the thread blocks before it looks at the stop flag again."""

_SETTLE_S: Final = 0.2
"""Wait this long after a change: dragging a window sends a flood of them."""


class _Box(Protocol):
    """An X window's geometry."""

    x: int
    y: int
    width: int
    height: int


class _Attributes(Protocol):
    """What X says about how a window shows."""

    map_state: int
    win_class: int


class _Tree(Protocol):
    """Where a window sits: ``children`` run from the bottom to the top."""

    parent: _Window
    children: list[_Window]


class _Window(Protocol):
    """The python-xlib window calls used here."""

    def query_tree(self) -> _Tree:
        """Its parent and its children."""

    def get_attributes(self) -> _Attributes:
        """Its map state and class."""

    def get_geometry(self) -> _Box:
        """Its rectangle."""

    def change_attributes(self, *, event_mask: int) -> None:
        """Choose which events this connection gets."""


class _Screen(Protocol):
    """The one field of a python-xlib screen used here."""

    root: _Window


class _Display(Protocol):
    """The python-xlib connection calls used here."""

    def screen(self) -> _Screen:
        """The default screen."""

    def create_resource_object(self, kind: str, rid: int) -> _Window:
        """A handle on the window ``rid``."""

    def pending_events(self) -> int:
        """How many events wait to be read."""

    def next_event(self) -> object:
        """Read one event."""

    def fileno(self) -> int:
        """The connection's socket."""


def _overlap(a: _Box, b: _Box) -> bool:
    """Whether two X geometries share a pixel."""
    return (
        a.x < b.x + b.width
        and b.x < a.x + a.width
        and a.y < b.y + b.height
        and b.y < a.y + a.height
    )


def is_covered(
    root: _Window, window: _Window, x_module: ModuleType, gone: type[Exception]
) -> bool:
    """Whether a visible window above ``window`` overlaps it.

    ``window`` is Tk's inner window: the one X stacks is its ancestor directly
    under the root. ``gone`` is the error for a window closed while we look.
    """
    top = window
    while (parent := top.query_tree().parent) != root:
        top = parent
    stack = root.query_tree().children
    mine = top.get_geometry()
    for other in stack[stack.index(top) + 1 :]:
        with contextlib.suppress(gone):
            shown = other.get_attributes()
            if (
                shown.map_state == x_module.IsViewable
                and shown.win_class == x_module.InputOutput
                and _overlap(mine, other.get_geometry())
            ):
                return True
    return False


class CoverWatch:
    """Calls ``on_covered`` from its thread when a window goes over the strip."""

    def __init__(self, window_id: int, on_covered: Callable[[], None]) -> None:
        """Prepare a watch on the X window ``window_id``; opens nothing yet."""
        self._window_id = window_id
        self._on_covered = on_covered
        self._stop = threading.Event()

    def start(self) -> bool:
        """Begin watching; False without python-xlib."""
        modules = load_xlib("Xlib.display", "Xlib.X", "Xlib.error")
        if modules is None:
            _logger.warning("no python-xlib: a compositor can hide the study strip")
            return False
        threading.Thread(
            target=self._run, args=modules, name="strip-cover", daemon=True
        ).start()
        return True

    def stop(self) -> None:
        """Ask the thread to end; never waits (this is the Tk thread)."""
        self._stop.set()

    def _run(
        self, xdisplay: ModuleType, x_module: ModuleType, xerror: ModuleType
    ) -> None:
        """Watch until stopped or until X or the strip goes away."""
        try:
            with contextlib.closing(xdisplay.Display()) as display:
                self._loop(display, x_module, xerror.XError)
        except xlib_failures(xerror) as exc:
            if not self._stop.is_set():
                _logger.warning("the strip's cover watch ended: %r", exc)

    def _loop(
        self, display: _Display, x_module: ModuleType, gone: type[Exception]
    ) -> None:
        """One look per batch of window changes, and one at the start."""
        root = display.screen().root
        root.change_attributes(event_mask=x_module.SubstructureNotifyMask)
        window = display.create_resource_object("window", self._window_id)
        changed = True
        while not self._stop.is_set():
            if changed and is_covered(root, window, x_module, gone):
                self._on_covered()
            if not display.pending_events():
                select.select([display.fileno()], [], [], _SELECT_TIMEOUT_S)
            if changed := display.pending_events() > 0:
                self._stop.wait(_SETTLE_S)
            for _ in range(display.pending_events()):
                display.next_event()
