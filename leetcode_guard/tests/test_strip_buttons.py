"""The strip's two buttons; the extra tab's one comes and goes with the hold."""

from __future__ import annotations

from typing import TYPE_CHECKING
from unittest.mock import MagicMock

from gatelock import LockConfig
import pytest

from leetcode_guard import _glyphs as g
from leetcode_guard._strip_buttons import StripButtons
from leetcode_guard._study_strip import build_strip
from leetcode_guard._study_strip_text import StripText
from leetcode_guard.tests.test_lock_open import FakeHold, held_guard
from leetcode_guard.tests.test_lock_study import URL

if TYPE_CHECKING:
    from pathlib import Path


@pytest.fixture(name="made")
def _made(tk_mock) -> dict[str, MagicMock]:
    """Every button by its glyph; ``tk_mock`` hands out one mock for all."""
    made: dict[str, MagicMock] = {}

    def button(*_args: object, **options: object) -> MagicMock:
        made[str(options["text"])] = MagicMock(options=options)
        return made[str(options["text"])]

    tk_mock.Button.side_effect = button
    return made


def test_the_extra_tab_is_offered_only_while_there_is_one(made):
    """It appears left of the way back, once, and goes again."""
    pressed: list[str] = []
    buttons = StripButtons(
        MagicMock(),
        LockConfig(),
        on_back=lambda: pressed.append("back"),
        on_tab=lambda: pressed.append("tab"),
    )
    tab, back = made[g.OTHER_TAB], made[g.BACK]
    back.pack.assert_called_once()
    buttons.offer_tab(wanted=False)
    tab.pack.assert_not_called()
    tab.pack_forget.assert_not_called()
    buttons.offer_tab(wanted=True)
    buttons.offer_tab(wanted=True)
    tab.pack.assert_called_once()
    assert tab.pack.call_args.kwargs["before"] is back
    buttons.offer_tab(wanted=False)
    tab.pack_forget.assert_called_once()
    tab.options["command"]()
    back.options["command"]()
    assert pressed == ["tab", "back"]


def test_a_tick_follows_the_hold(made):
    """The strip outlives a hold that ends by itself."""
    strip = build_strip(
        MagicMock(),
        LockConfig(),
        StripText(needed=1, extra_tab=True),
        rect=MagicMock(x=0, y=0, width=1920, height=1080),
        on_back=lambda: None,
    )
    made[g.OTHER_TAB].pack.assert_called_once()
    made[g.OTHER_TAB].options["command"]()  # wired to nothing here: no harm
    strip.tick(StripText(needed=1))
    made[g.OTHER_TAB].pack_forget.assert_called_once()


@pytest.mark.usefixtures("no_spawn")
def test_the_lock_turns_the_tab_of_its_hold(made, tmp_path: Path, hmac_key: Path):
    """From the press on the strip to the hold."""
    hold = FakeHold()
    guard = held_guard(tmp_path, hmac_key, hold)
    guard.open_problem(URL)
    assert guard.strip_text().extra_tab
    made[g.OTHER_TAB].options["command"]()
    assert hold.turned == 1
    guard.back_to_lock()
    assert not guard.strip_text().extra_tab
