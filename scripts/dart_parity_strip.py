#!/usr/bin/env python3
"""Write what the Python study strip says in each state, for the Dart port's tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from itertools import product
import sys

from dart_parity_study import write_golden

from leetcode_guard._constants import (
    POLL_INTERVAL_MS_DEMO,
    POLL_INTERVAL_MS_PRODUCTION,
)
from leetcode_guard._network_incident import NETWORK_INCIDENT_POLICY as INCIDENT
from leetcode_guard._study_strip_text import StripText

FLAGS = (False, True)


def strips() -> list[dict[str, object]]:
    """One row for each state of the strip."""
    rows: list[dict[str, object]] = []
    for needed, earned, verifying, down in product(
        (-1, 0, 1, 3), (None, 0, 2), FLAGS, FLAGS
    ):
        text = StripText(needed, earned, verifying, down)
        rows.append(
            {
                "needed": needed,
                "earned": earned,
                "verifying": verifying,
                "down": down,
                "title": text.title,
                "headline": text.headline,
                "paid": text.paid,
                "filled": text.filled,
                "hollow": text.hollow,
            }
        )
    return rows


def main() -> int:
    """Write the golden files of the strip, the poll's pauses and one budget."""
    write_golden("strip_text", strips())
    write_golden(
        "poll_intervals",
        [{"demo": POLL_INTERVAL_MS_DEMO, "real": POLL_INTERVAL_MS_PRODUCTION}],
    )
    write_golden(
        "incident_escape",
        [
            {
                "limits": [
                    INCIDENT.name,
                    INCIDENT.budget_per_7_days,
                    INCIDENT.budget_per_30_days,
                    INCIDENT.budget_per_90_days,
                    INCIDENT.lockout_seconds,
                ],
                "form": [
                    INCIDENT.justification_min_chars,
                    INCIDENT.history_review_count,
                ],
            }
        ],
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
