"""Which cards hold a tutor module back from done, as the tutor itself reports it.

The tutor rewrites ``<tutor dir>/module_held.json`` under its
``module_state.lock`` every time it reconciles its signed C2 rows
(``tutor/curriculum/module_state.py``)::

    {
        "version": 1,
        "subjects": {
            "<subject>": {
                "<module>": {"untaught": [ids], "unreviewed": [ids], "flagged": [ids]}
            }
        },
    }

A module that holds nothing is left out. The three lists are disjoint: live
and not taught; taught with no kept review; taught with no kept review and
flagged at the card's current rev. "Kept review" is the tutor's fold (undo,
re-teach resets, revs), so the guard reads its answer rather than mirroring it
(agreed with the tutor session, 2026-12-07).

**Display-only.** The file is unsigned and anyone can edit it. It only chooses
the lock's held counts and where the learn button goes; nothing that decides,
charges or credits may import this module (``test_display_only_imports.py``).
The signed C2 rows alone say whether a module is done.

A missing, oversized, malformed or unknown-version file reads ``None``
(logged; absent only at debug, as every repaint reads it): cannot check, so
the lock shows the card as it did before this file existed, never "nothing
held".
"""

from __future__ import annotations

from dataclasses import dataclass
import logging
from typing import TYPE_CHECKING, Final, cast

from leetcode_guard._read_json import MISSING
from leetcode_guard._tutor_read import read_tutor_json

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping
    from pathlib import Path

    from leetcode_guard._phase_view import Step

_logger: Final = logging.getLogger(__name__)

HELD_FILE: Final = "module_held.json"
VERSION: Final = 1
_LISTS: Final = ("untaught", "unreviewed", "flagged")


@dataclass(frozen=True)
class Held:
    """One module's holding cards, each list in the tutor's order."""

    untaught: tuple[str, ...] = ()
    unreviewed: tuple[str, ...] = ()
    flagged: tuple[str, ...] = ()


NOTHING_HELD: Final = Held()
"""A module the file leaves out: the tutor holds nothing in it."""


def _ids(value: object) -> tuple[str, ...] | None:
    """A list of card ids, or ``None`` if it is not one."""
    if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
        return None
    return tuple(value)


def _module(value: object) -> Held | None:
    """One module's entry; a missing list is empty, a wrong-typed one refuses."""
    if not isinstance(value, dict):
        return None
    lists: dict[str, tuple[str, ...]] = {}
    for name in _LISTS:
        ids = _ids(value.get(name, []))
        if ids is None:
            return None
        lists[name] = ids
    return Held(**lists)


def _subject(path: Path, subject: str) -> dict[str, object] | None:
    """The object for ``subject`` (``{}`` if absent); ``None`` (logged) if bad."""
    if not path.exists():
        # A tutor older than the file: normal, and read on every repaint, so
        # it is not worth a warning each time. Unreadable files still warn.
        _logger.debug("tutor held file %s is absent", path)
        return None
    document = read_tutor_json(path, _logger)
    if document is MISSING:
        return None
    if not isinstance(document, dict) or document.get("version") != VERSION:
        _logger.warning("tutor held file %s has an unknown shape or version", path)
        return None
    subjects = document.get("subjects")
    modules = subjects.get(subject, {}) if isinstance(subjects, dict) else None
    if not isinstance(modules, dict):
        _logger.warning("tutor held file %s has no object for %s", path, subject)
        return None
    # JSON object keys are always strings.
    return cast("dict[str, object]", modules)


def read_held(root: Path, subject: str) -> dict[str, Held] | None:
    """Module id -> :class:`Held` for ``subject``; ``None`` (logged) = cannot check.

    A subject the file does not name holds nothing (``{}``). One bad module
    entry refuses the whole file: a half-read file could point the button at
    the wrong step.
    """
    path = root / HELD_FILE
    modules = _subject(path, subject)
    if modules is None:
        return None
    out: dict[str, Held] = {}
    for module, entry in modules.items():
        held = _module(entry)
        if held is None:
            _logger.warning(
                "tutor held file %s: %s/%s is malformed", path, subject, module
            )
            return None
        out[module] = held
    return out


def step_for(held: Held) -> tuple[Step, str | None]:
    """What the button does for one module, and the card to fix for ``edit``.

    Teach before review, review before fix: an untaught card has no review to
    give, and a flagged card is the one step the review queue cannot reach.
    A module holding nothing keeps ``learn``, the button as it always was.
    """
    if held.untaught:
        return "learn", None
    if held.unreviewed:
        return "review", None
    if held.flagged:
        return "edit", held.flagged[0]
    return "learn", None


def held_counts(held: Mapping[str, Held], modules: Iterable[str]) -> tuple[int, int]:
    """(unreviewed, flagged) cards over ``modules``; a module left out holds 0."""
    found = [held.get(module, NOTHING_HELD) for module in modules]
    return sum(len(h.unreviewed) for h in found), sum(len(h.flagged) for h in found)
