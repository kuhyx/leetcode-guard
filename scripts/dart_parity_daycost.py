#!/usr/bin/env python3
"""Write how the Python describes a day's prices, for the Dart port's tests.

The part of ``dart_parity.py`` for the words of ``_daycost``; that script runs
this one.
"""

from __future__ import annotations

from datetime import date, timedelta
import sys

from dart_parity_study import write_golden

from leetcode_guard import _daycost

MONDAY = date(2026, 12, 21)


def pricing_words() -> list[object]:
    """Per base price its sentence; per weekday its terms in the base."""
    return [
        [_daycost.tiered(base).describe() for base in range(6)],
        [_daycost.base_terms(MONDAY + timedelta(days=n)) for n in range(7)],
    ]


def main() -> int:
    """Write the file."""
    write_golden("pricing_words", pricing_words())
    return 0


if __name__ == "__main__":
    sys.exit(main())
