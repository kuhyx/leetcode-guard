"""The study strip's buttons: back to the lock, and the extra tab.

Split out of ``_study_strip.py``. The extra tab exists only
while the exercise screen holds LeetCode (``_hold``), so its button comes and
goes with it. ``DOCS-unclosable-screen.md``.
"""

from __future__ import annotations

import tkinter as tk
from typing import TYPE_CHECKING

from leetcode_guard import _glyphs as g
from leetcode_guard._tooltip import add_tooltip

if TYPE_CHECKING:
    from collections.abc import Callable

    from gatelock import LockConfig


class StripButtons:
    """One row: the extra tab (only when there is one) and the way back."""

    def __init__(
        self,
        window: tk.Misc,
        config: LockConfig,
        *,
        on_back: Callable[[], None],
        on_tab: Callable[[], None],
    ) -> None:
        """Build the row; the extra tab's button stays off until :meth:`offer_tab`."""
        self._gap = config.space("sm")
        self._tab_shown = False
        row = tk.Frame(window, bg=config.palette.field_bg)

        def button(glyph: str, tip: str, command: Callable[[], None]) -> tk.Button:
            made = tk.Button(
                row,
                text=glyph,
                font=config.font("body"),
                width=3,
                # accent, not danger: returning to the lock is the ordinary path,
                # not a destructive one. danger belongs to the escape hatch.
                fg=config.palette.on_fill,
                bg=config.palette.accent,
                command=command,
                relief="flat",
            )
            add_tooltip(made, tip)
            return made

        self._tab = button(g.OTHER_TAB, "tab", on_tab)
        self._back = button(g.BACK, "relock", on_back)
        self._back.pack(side="left")
        row.pack(pady=(config.space("xs"), config.space("sm")))

    def offer_tab(self, *, wanted: bool) -> None:
        """Show or remove the extra tab's button; no change sends X nothing."""
        if wanted == self._tab_shown:
            return
        self._tab_shown = wanted
        if wanted:
            self._tab.pack(side="left", padx=(0, self._gap), before=self._back)
        else:
            self._tab.pack_forget()
