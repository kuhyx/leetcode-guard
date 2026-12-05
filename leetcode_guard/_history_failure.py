"""The failure detail of one submission, as ``submissionDetails`` gives it.

Display-only, like ``_history_store`` (``test_display_only_imports`` bans every
decider from it). Measured 2026-11-30 with a live cookie, one Compile Error, one
Wrong Answer and one Runtime Error of ``maximum-population-year``:

* Compile Error: ``compileError`` holds the compiler message; ``codeOutput`` is
  a JSON copy of it; ``totalTestcases`` is 0 and ``totalCorrect`` null.
* Wrong Answer: ``lastTestcase`` (the failing input), ``expectedOutput``,
  ``codeOutput``, ``stdOutput`` (``""`` when the code printed nothing) and
  ``totalCorrect`` / ``totalTestcases``.
* Runtime Error: ``runtimeError`` (the stack text), plus the same test fields.

Unused fields come back as ``null`` or ``""``; they are not stored. The stored
keys keep LeetCode's own names, so the mapping to the API needs no table.
"""

from __future__ import annotations

from typing import Final

TEXT_FIELDS: Final = (
    "compileError",
    "runtimeError",
    "fullCodeOutput",
    "lastTestcase",
    "expectedOutput",
    "codeOutput",
    "stdOutput",
)
"""Free-text fields of ``submissionDetails`` that explain a failure."""

COUNT_FIELDS: Final = ("totalCorrect", "totalTestcases")
"""Test counts; stored only next to a ``totalTestcases`` above zero."""

FIELDS: Final = (*TEXT_FIELDS, *COUNT_FIELDS)
"""What ``DETAIL_QUERY`` asks for besides the code."""

TEXT_CAP: Final = 2000
"""Longest stored text field, the ``\\n[...]`` marker included."""

_CUT: Final = "\n[...]"


def parse(payload: dict[str, object]) -> dict[str, str | int]:
    """The filled failure fields of one ``submissionDetails`` object."""
    found: dict[str, str | int] = {}
    for key in TEXT_FIELDS:
        value = payload.get(key)
        if isinstance(value, str) and value:
            found[key] = value
    total = payload.get("totalTestcases")
    if isinstance(total, int) and not isinstance(total, bool) and total > 0:
        correct = payload.get("totalCorrect")
        if isinstance(correct, int) and not isinstance(correct, bool):
            found["totalCorrect"] = correct
        found["totalTestcases"] = total
    return found


def build(kind: str, fields: dict[str, str | int]) -> dict[str, object]:
    """The ``failure`` object of a row: ``kind`` first, text capped.

    ``kind`` alone (nothing filled) still marks the row as read.
    """
    failure: dict[str, object] = {"kind": kind}
    cut = False
    for key, value in fields.items():
        stored = value
        if isinstance(value, str) and len(value) > TEXT_CAP:
            stored = value[: TEXT_CAP - len(_CUT)] + _CUT
            cut = True
        failure[key] = stored
    if cut:
        failure["truncated"] = True
    return failure
