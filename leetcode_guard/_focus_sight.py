"""Is the exercise the window kuhy is working in? Asked once a second.

The study leash (``_study_leash``) needs one fact: whether the focused window is
the LeetCode page or the tutor. A thread with its own X connection reads it, so
an X stall never reaches the Tk thread (c890f31a), and it looks in the same pass
for another lock on the screen.

**"Cannot check" is not "away".** Without python-xlib, after an X error, or with
no window manager to say what is focused, the answer is ``UNKNOWN``.
"""

from __future__ import annotations

import contextlib
from enum import Enum
import logging
import re
import threading
from typing import TYPE_CHECKING, Any, Final, Protocol

from gatelock._xlib import load_xlib, xlib_failures

if TYPE_CHECKING:
    from collections.abc import Callable
    from types import ModuleType

_logger: Final = logging.getLogger(__name__)

LOOK_EVERY_S: Final = 1.0

_TUTOR_CLASS: Final = "tutor"  # tutor/run.sh: --class=tutor
_BESIDE_CLASSES: Final = frozenset(
    # app/lib/hold: hold_commands.dart, search_tab.dart
    {"leetcode-coach", "leetcode-search"}
)
_EXERCISE_TITLE: Final = re.compile(
    r"^leetcode\.com/|\S - LeetCode(?: [-\u2014] [^-\u2014]+)?$"
)
"""A LeetCode page ("Print in Order - LeetCode", measured 2026-12-24) plus at
most the browser's own name, so a video called "... - LeetCode - YouTube" is
not one; or the bare address a tab shows while it loads."""


class Sight(Enum):
    """What the last look found."""

    ON_TASK = "on task"
    AWAY = "away"
    BESIDE = "Claude or the extra tab, on the held exercise screen"
    UNKNOWN = "cannot check"
    OTHER_LOCK = "another lock is up"


class _Property(Protocol):
    """An X property: bytes for text, integers for window ids."""

    value: Any


class _Window(Protocol):
    """The part of an X window this module reads."""

    def get_full_property(self, atom: int, kind: int) -> _Property | None:
        """One property, or ``None`` when it is not set."""

    def get_wm_class(self) -> tuple[str, ...] | None:
        """Instance and class."""


class _Screen(Protocol):
    """The default screen."""

    root: _Window


class _Display(Protocol):
    """An X connection."""

    def screen(self) -> _Screen:
        """The default screen."""

    def intern_atom(self, name: str) -> int:
        """The number of a named atom."""

    def create_resource_object(self, kind: str, rid: int) -> _Window:
        """Wrap a window id."""


def is_exercise(wm_class: tuple[str, ...], title: str) -> bool:
    """Whether a window with this class and title is the exercise."""
    return _TUTOR_CLASS in wm_class or _EXERCISE_TITLE.search(title) is not None


def _text(window: _Window, atom: int) -> str:
    """A text property, or an empty string when the window has none."""
    found = window.get_full_property(atom, 0)
    if found is None:
        return ""
    raw = found.value
    return raw.decode("utf-8", "replace") if isinstance(raw, bytes) else str(raw)


def look(display: _Display, gone: type[Exception], *, held: bool = False) -> Sight:
    """What is focused now. No focused window (the page was closed) is away.

    ``held``: only then are Claude and the extra tab part of the exercise screen.
    The hold keeps the page on LeetCode (``hold_plan.dart``), and the extra tab
    opens only its listed sites (``search_tab.dart``).
    """
    root = display.screen().root
    if (
        root.get_full_property(display.intern_atom("_NET_SUPPORTING_WM_CHECK"), 0)
        is None
    ):
        return Sight.UNKNOWN
    active = root.get_full_property(display.intern_atom("_NET_ACTIVE_WINDOW"), 0)
    if active is None or not active.value or not active.value[0]:
        return Sight.AWAY
    window = display.create_resource_object("window", active.value[0])
    with contextlib.suppress(gone):  # closed while we looked: away
        title = _text(window, display.intern_atom("_NET_WM_NAME"))
        wm_class = tuple(window.get_wm_class() or ())
        if is_exercise(wm_class, title):
            return Sight.ON_TASK
        if held and not _BESIDE_CLASSES.isdisjoint(wm_class):
            return Sight.BESIDE
    return Sight.AWAY


class FocusWatch:
    """Keeps :attr:`sight` current from its own thread."""

    def __init__(
        self,
        other_lock: Callable[[], bool],
        held: Callable[[], bool] = lambda: False,
    ) -> None:
        """Whether a stronger lock owns the screen, and whether ``_hold`` holds it."""
        self.sight = Sight.UNKNOWN
        self._other_lock = other_lock
        self._held = held
        self._stop = threading.Event()

    def start(self) -> bool:
        """Begin looking; False without python-xlib."""
        modules = load_xlib("Xlib.display", "Xlib.error")
        if modules is None:
            _logger.warning("no python-xlib: leaving the exercise goes unnoticed")
            return False
        threading.Thread(
            target=self.run, args=modules, name="study-focus", daemon=True
        ).start()
        return True

    def stop(self) -> None:
        """Ask the thread to end; never waits (this is the Tk thread)."""
        self._stop.set()

    def run(self, xdisplay: ModuleType, xerror: ModuleType) -> None:
        """Look until stopped, or until X goes away."""
        try:
            with contextlib.closing(xdisplay.Display()) as display:
                while not self._stop.is_set():
                    self.sight = (
                        Sight.OTHER_LOCK
                        if self._other_lock()
                        else look(display, xerror.XError, held=self._held())
                    )
                    self._stop.wait(LOOK_EVERY_S)
        except xlib_failures(xerror) as exc:
            _logger.warning("the study focus watch ended: %r", exc)
        finally:
            self.sight = Sight.UNKNOWN
