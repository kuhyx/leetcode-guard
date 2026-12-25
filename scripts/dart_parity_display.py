#!/usr/bin/env python3
"""Write the signs and settings the Python guard uses, for the Dart port's tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from pathlib import Path
import sys
import tempfile

from dart_parity_study import write_golden

from leetcode_guard import _glyphs
from leetcode_guard._settings import load_username

USERNAME_FILES = [None, "", "  \n", "kuhy\n", "  one two \nthree\n", "a\r\nb"]
RATES = [0.0, 0.4, 0.5, 1.5, 2.5, 48.5, 48.51, 49.5, 99.9, 100.0]


def glyphs() -> list[dict[str, object]]:
    """Every sign, then the lines built from them."""
    signs = {
        name: value
        for name, value in vars(_glyphs).items()
        if name.isupper() and isinstance(value, str)
    }
    rows: list[dict[str, object]] = [{"signs": signs}]
    rows.extend({"dots": n, "text": _glyphs.dots(n)} for n in range(-1, 11))
    for difficulty in ("Easy", "Medium", "Hard", "Other"):
        for rate in RATES:
            for waits in (False, True):
                for delayed in (False, True):
                    text = _glyphs.problem_mark(
                        difficulty, rate, waits=waits, delayed=delayed
                    )
                    asked = {"difficulty": difficulty, "rate": rate}
                    rows.append(
                        asked | {"waits": waits, "delayed": delayed, "text": text}
                    )
    return rows


def usernames() -> list[dict[str, object]]:
    """The name read from each file."""
    rows: list[dict[str, object]] = []
    with tempfile.TemporaryDirectory() as folder:
        for text in USERNAME_FILES:
            path = Path(folder) / "username"
            path.unlink(missing_ok=True)
            if text is not None:
                path.write_bytes(text.encode())
            rows.append({"file": text, "name": load_username(path)})
    return rows


def main() -> int:
    """Write the golden files of the signs and the settings."""
    write_golden("glyphs", glyphs())
    write_golden("usernames", usernames())
    return 0


if __name__ == "__main__":
    sys.exit(main())
