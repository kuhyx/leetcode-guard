"""The tutor's twin problems: ``keep`` is practised, ``hold`` waits.

The tutor writes ``subjects/<subject>/coverage.json`` per module::

    {"<module>": {"twins": [{"keep": "<slug>", "hold": "<slug>"}], ...}, ...}

Two problems that teach the same thing back to back are one lesson; so the
``hold`` twin stays off the suggestion list until the ``keep`` has aged
(``_delayed_plan.HOLD_SECONDS``) and then comes back as a delayed check.

**Display-only**: an unsigned tutor file that only hides suggestions. A subject
without the file has no holds (silently: most do not have one); an unreadable
or malformed one has none either, with a WARNING. Nothing raises.
"""

from __future__ import annotations

from dataclasses import dataclass
import logging
from typing import TYPE_CHECKING, Final

from leetcode_guard._read_json import MISSING
from leetcode_guard._tutor_read import read_tutor_json

if TYPE_CHECKING:
    from collections.abc import Iterable
    from pathlib import Path

_logger: Final = logging.getLogger(__name__)


@dataclass(frozen=True)
class Twin:
    """One pair: practise ``keep``, hold ``hold`` back."""

    keep: str
    hold: str
    module: str


def _module_twins(module: str, row: object, source: Path) -> list[Twin]:
    """The well-formed twins of one module's row; bad entries are warned and skipped."""
    pairs = row.get("twins") if isinstance(row, dict) else None
    if not isinstance(pairs, list):
        return []
    found: list[Twin] = []
    for pair in pairs:
        keep = pair.get("keep") if isinstance(pair, dict) else None
        hold = pair.get("hold") if isinstance(pair, dict) else None
        if isinstance(keep, str) and isinstance(hold, str) and keep and hold:
            found.append(Twin(keep=keep, hold=hold, module=module))
        else:
            _logger.warning("twin in %s (%s) is malformed, skipped", source, module)
    return found


def read_twins(subjects: Iterable[str], root: Path) -> tuple[Twin, ...]:
    """Every twin pair of every subject's ``coverage.json`` under ``root``."""
    found: list[Twin] = []
    for subject in dict.fromkeys(subjects):
        path = root / "subjects" / subject / "coverage.json"
        if not path.exists():
            continue
        document = read_tutor_json(path, _logger)
        if document is MISSING:
            continue
        if not isinstance(document, dict):
            _logger.warning("tutor coverage %s is not an object, no holds", path)
            continue
        for module, row in document.items():
            found.extend(_module_twins(str(module), row, path))
    return tuple(found)
