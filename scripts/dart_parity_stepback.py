#!/usr/bin/env python3
"""Write when gatelock steps back for a stronger lock, for the Dart port's tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from itertools import product
import sys
from types import SimpleNamespace
from unittest import mock

from dart_parity_study import write_golden
from gatelock import _stepback
from gatelock._claims import Claim

HOUR = 3600.0
WAKE = ["wake_alarm", 300, "global", True]
WORK = ["screen_locker", 200, "global", True]
SOFT = ["screen_locker", 200, "local", True]
OPEN = ["screen_locker", 200, "global", False]
PEER = ["other", 125, "global", True]


def _claim(app: str, rank: int, grab: str, vt: object) -> Claim:
    """A live claim of `app`."""
    return Claim(app, rank, 1, "s", grab, bool(vt), app)


def strengths() -> list[dict[str, object]]:
    """Which claim locks at least as firmly as which."""
    kinds = list(product(("none", "local", "global", "odd"), (False, True)))
    return [
        {
            "one": one,
            "other": other,
            "strong": _claim("a", 1, *one).at_least_as_strong_as(
                _claim("b", 1, *other)
            ),
        }
        for one, other in product(kinds, kinds)
    ]


def _run(steps: list[tuple[float, bool, list[list[object]]]]) -> dict[str, object]:
    """One lock; each step has the time, whether it is armed, and who lives."""
    mine = _claim("leetcode_guard", 125, "global", vt=True)
    now = SimpleNamespace(at=0.0, armed=True, others=[])
    did: list[str] = []
    jobs: list[object] = []
    arbiter = SimpleNamespace(
        claim=mine,
        live_claims=lambda: (mine, *(_claim(*other) for other in now.others)),
        set_grab_held=lambda *, held: did.append(f"held {held}"),
        drop_holder=lambda: did.append("drop"),
        acquire_holder=lambda: did.append("acquire"),
    )
    arming = mock.Mock()
    arming.surfaces.set_visible = lambda *, visible: (
        None if visible else did.append("hide")
    )
    root = mock.Mock()
    root.after = lambda _ms, job: jobs.append(job)
    rows = []
    with (
        mock.patch.object(_stepback, "_logger") as logger,
        mock.patch.object(_stepback, "disable_vt_switching"),
    ):
        lock = _stepback.StepBack(
            root, arming, arbiter, lambda: did.append("rearm"), clock=lambda: now.at
        )
        lock.start()
        for at, armed, others in steps:
            now.at, now.others = at, others
            arming.recovery.running = armed
            jobs.pop()()
            log = [call.args[0] % call.args[1:] for call in logger.method_calls]
            row = {"at": at, "armed": armed, "others": others, "did": [*did]}
            rows.append(row | {"log": log, "suspended": lock.suspended})
            did.clear()
            logger.reset_mock()
    return {"steps": rows}


def runs() -> list[dict[str, object]]:
    """Every way a lock gives way, or does not."""
    return [
        _run([(0, True, []), (1, True, [WORK]), (2.5, True, [WORK]), (9.5, True, [])]),
        _run([(0, True, [SOFT]), (1, True, [OPEN]), (2, True, [PEER])]),
        _run([(0, False, [WORK]), (1, True, [WORK, SOFT, WAKE]), (2, False, [])]),
        _run(
            [
                (0, True, [WAKE]),
                (6 * HOUR - 1, True, [WAKE]),
                (6 * HOUR, True, [WAKE]),
                (6 * HOUR + 1, True, [WAKE]),
            ]
        ),
    ]


def main() -> int:
    """Write the golden files of the step back."""
    write_golden("claim_strengths", strengths())
    write_golden("step_back", runs())
    return 0


if __name__ == "__main__":
    sys.exit(main())
