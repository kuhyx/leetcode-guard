"""``history/<slug>.json``: the mirrored submissions of one problem.

Display-only, like ``attempts.json``: a coaching Claude (the tutor's rework
chat, the ``/leetcode`` coach, lesson generation) reads it as context; nothing
that decides, charges or credits may (``test_display_only_imports``). Read the
directory as ``_history_store.HISTORY_DIR`` (never ``from ... import``): the
test fixture rebinds it.

Shape (one file per slug, newest submission first)::

    {
        "slug": "two-sum",
        "fetched_at": 1795287060,
        "complete": true,
        "next_offset": 0,
        "submissions": [
            {
                "id": "2",
                "status": "Accepted",
                "lang": "python3",
                "timestamp": 1795287000,
                "runtime": "40 ms",
                "memory": "17 MB",
                "code": "...",
            }
        ],
    }

``code`` is absent until fetched. ``complete`` turns true once the oldest page
(``hasNext`` false) has been merged; ``next_offset`` is the page still owed.

Reader contract for the tutor's ``postmortem/evidence.py`` (``failure``)
-----------------------------------------------------------------------
Every row whose ``status`` is not ``Accepted`` may carry one optional nested
``failure`` object, read from LeetCode's ``submissionDetails``::

    "failure": {
        "kind": "Wrong Answer",
        "lastTestcase": "[[1950,1961],[1960,1971]]",
        "expectedOutput": "1960",
        "codeOutput": "1950",
        "totalCorrect": 36,
        "totalTestcases": 53,
    }

* ``failure`` is OPTIONAL. Absent means "not read yet, or a row written before
  2026-11-30"; it never means "no failure". An Accepted row never has one.
  Older files without it stay valid.
* ``kind`` is always present and first: LeetCode's ``statusDisplay`` of the row
  (``Compile Error``, ``Runtime Error``, ``Wrong Answer``, ``Time Limit
  Exceeded``, ...). Every other key is present only when LeetCode filled it, so
  ``{"kind": ...}`` alone is a row that was read and had nothing to say.
* The other keys keep LeetCode's names: ``compileError`` (the compiler
  message), ``runtimeError``, ``fullCodeOutput``, ``lastTestcase`` (the failing
  input), ``expectedOutput``, ``codeOutput`` (actual output), ``stdOutput``
  (text, each at most ``TEXT_CAP`` = 2000 characters) and ``totalCorrect`` /
  ``totalTestcases`` (ints, only when ``totalTestcases`` > 0).
* A text field longer than 2000 characters is cut to exactly 2000, ending with
  a newline and ``[...]``, and the object then carries ``"truncated": true``.
  The flag is absent otherwise.
* ``failure_tries`` (int, optional) counts failed reads; after ``FAILURE_TRIES``
  the row is not asked again and has no ``failure``. Ignore it.
"""

from __future__ import annotations

from dataclasses import dataclass, field
import logging
import re
from typing import TYPE_CHECKING, Final

from leetcode_guard import _constants
from leetcode_guard._atomic_json import write_json
from leetcode_guard._history_failure import build
from leetcode_guard._read_json import MISSING, read_json

if TYPE_CHECKING:
    from pathlib import Path

    from leetcode_guard._history_queries import Detail, HistoryRow

_logger: Final = logging.getLogger(__name__)

HISTORY_DIR: Final = _constants.DATA_DIR / "history"
CODE_TRIES: Final = 3
"""A submission whose code failed this many reads is not asked for again."""
FAILURE_TRIES: Final = 3
"""Same cap for the failure detail, counted apart (``failure_tries``)."""
ACCEPTED: Final = "Accepted"
_SLUG: Final = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)*")


def valid_slug(slug: str) -> bool:
    """Whether ``slug`` can name a file (attempts.json is editable: no ``../x``)."""
    return _SLUG.fullmatch(slug) is not None


@dataclass
class Mirror:
    """One problem's mirrored submissions, keyed by submission id."""

    slug: str
    fetched_at: int = 0
    complete: bool = False
    next_offset: int = 0
    rows: dict[str, dict[str, object]] = field(default_factory=dict)

    def newest(self) -> int:
        """The newest mirrored submission's Unix seconds; 0 when none."""
        return max((_stamp(item) for item in self.rows.values()), default=0)

    def owed(self) -> list[str]:
        """Ids still lacking code or (failed rows) failure detail, newest first."""
        order = sorted(self.rows.values(), key=_stamp, reverse=True)
        return [
            str(item["id"]) for item in order if _owes_code(item) or _owes_failure(item)
        ]

    def set_detail(self, sub_id: str, detail: Detail | None) -> None:
        """Store what one read gave, or count a failed read of what was owed."""
        item = self.rows[sub_id]
        owes_code, owes_failure = _owes_code(item), _owes_failure(item)
        if detail is not None and detail.code is not None:
            item["code"] = detail.code
            item.pop("code_tries", None)
        elif owes_code:
            item["code_tries"] = _tries(item, "code_tries") + 1
        if owes_failure and detail is not None:
            item["failure"] = build(str(item["status"]), detail.failure)
            item.pop("failure_tries", None)
        elif owes_failure:
            item["failure_tries"] = _tries(item, "failure_tries") + 1

    def with_failure(self) -> tuple[int, int]:
        """(failed rows holding ``failure``, failed rows)."""
        failed = [item for item in self.rows.values() if _failed(item)]
        return sum("failure" in item for item in failed), len(failed)

    def with_code(self) -> int:
        """How many rows hold their code."""
        return sum("code" in item for item in self.rows.values())

    def merge(self, rows: tuple[HistoryRow, ...]) -> None:
        """Add or refresh rows; a stored ``code`` survives the refresh."""
        for got in rows:
            item = self.rows.setdefault(got.submission_id, {"id": got.submission_id})
            item.update(
                status=got.status,
                lang=got.lang,
                timestamp=got.at,
                runtime=got.runtime,
                memory=got.memory,
            )


def _tries(item: dict[str, object], key: str) -> int:
    """Failed reads so far, counted under ``key``."""
    value = item.get(key)
    return value if isinstance(value, int) and not isinstance(value, bool) else 0


def _failed(item: dict[str, object]) -> bool:
    """Whether the row is any status but Accepted."""
    return item.get("status") != ACCEPTED


def _owes_code(item: dict[str, object]) -> bool:
    """Whether the row still wants a code read."""
    return "code" not in item and _tries(item, "code_tries") < CODE_TRIES


def _owes_failure(item: dict[str, object]) -> bool:
    """Whether a failed row still wants its failure detail."""
    return (
        _failed(item)
        and "failure" not in item
        and _tries(item, "failure_tries") < FAILURE_TRIES
    )


def _stamp(item: dict[str, object]) -> int:
    """A row's timestamp; 0 when off."""
    value = item.get("timestamp")
    return value if isinstance(value, int) and not isinstance(value, bool) else 0


def path_of(slug: str) -> Path:
    """Where the slug's mirror lives."""
    return HISTORY_DIR / f"{slug}.json"


def load(slug: str) -> Mirror:
    """The slug's mirror; an empty one when absent or unreadable."""
    raw = read_json(path_of(slug), _logger, "history for %s is unreadable: %s", slug)
    if raw is MISSING:
        return Mirror(slug)
    if not isinstance(raw, dict) or not isinstance(raw.get("submissions"), list):
        _logger.warning("history for %s is unreadable; starting it again", slug)
        return Mirror(slug)
    rows = {
        str(item["id"]): item
        for item in raw["submissions"]
        if isinstance(item, dict) and isinstance(item.get("id"), str)
    }
    offset = raw.get("next_offset")
    return Mirror(
        slug,
        fetched_at=_stamp({"timestamp": raw.get("fetched_at")}),
        complete=raw.get("complete") is True,
        next_offset=offset if isinstance(offset, int) and offset > 0 else 0,
        rows=rows,
    )


def save(mirror: Mirror) -> None:
    """Write the mirror atomically, newest submission first."""
    write_json(
        path_of(mirror.slug),
        {
            "slug": mirror.slug,
            "fetched_at": mirror.fetched_at,
            "complete": mirror.complete,
            "next_offset": mirror.next_offset,
            "submissions": sorted(mirror.rows.values(), key=_stamp, reverse=True),
        },
        indent=1,
    )
