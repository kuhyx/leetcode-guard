#!/usr/bin/env python3
"""Write what the Python theory rules answer, for the Dart port's tests.

The part of ``dart_parity.py`` for the tutor's minutes, its due cards and the
credits both pay; that script runs this one. ``poll_theory`` runs twice on a
random home, with more minutes the second time, and each case keeps the files
as they were before and after.
"""

from __future__ import annotations

from dataclasses import astuple
from datetime import date, datetime, timedelta, timezone
import json
from pathlib import Path
import random
import sys
import tempfile
from typing import TYPE_CHECKING, Any
from unittest import mock

from dart_parity_study import (
    SUBJECT,
    UNITS,
    Home,
    _old_phase,
    _pool,
    _solves,
    write_golden,
)

from leetcode_guard import _review_due, _theory, _tutor_held, _unit_finish
from leetcode_guard._curriculum import load_curriculum
from leetcode_guard._ledger import LedgerEntry, sign, to_json
from leetcode_guard._ledger_io import load_ledger
from leetcode_guard._phase_inputs import gather_phase
from leetcode_guard._theory_credit import (
    minutes_into_credit,
    poll_theory,
    theory_credits,
)

if TYPE_CHECKING:
    from contextlib import ExitStack

TODAY = date(2026, 12, 24)
NOW = datetime(2026, 12, 24, 12, 30, 1, 250, tzinfo=timezone(timedelta(hours=1)))
LATER = NOW + timedelta(minutes=95)
PAIRS = [(SUBJECT, "m1"), (SUBJECT, "m2"), (SUBJECT, "m3")]
UNIT_IDS = [str(unit["id"]) for unit in UNITS["units"]]


class TutorHome(Home):
    """A home whose guard ledger is not the tutor's file of the same name."""

    def patched(self) -> ExitStack[bool | None]:
        """Point the theory modules at this home too."""
        stack = super().patched()
        for module, name, path in (
            (_unit_finish, "FINISH_FILE", self.path("unit_finish")),
            (_unit_finish, "PREVIEW_FILE", self.path("postmortem_dry_run")),
            (_theory, "TUTOR_DATA_DIR", self.folder),
        ):
            stack.enter_context(mock.patch.object(module, name, path))
        return stack

    def put_rows(self, name: str, rows: list[dict[str, object]]) -> None:
        """Sign ``rows`` and write them as one of the tutor's files."""
        signed = [row if "hmac" in row else self.signed(row) for row in rows]
        self.put(name, json.dumps({"version": 1, "entries": signed}))

    def text(self, name: str) -> str | None:
        """What the case's file ``name`` holds now."""
        path = self.path(name)
        return path.read_text(encoding="utf-8") if path.exists() else None


def _ago(rng: random.Random, hours: float) -> float:
    """A moment in the last ``hours``, in seconds since 1970."""
    return round(NOW.timestamp() - rng.random() * hours * 3600, 6)


def _states(rng: random.Random) -> list[dict[str, object]]:
    """Modules finished, taken back and finished again, on this day or before."""
    rows: list[dict[str, object]] = []
    for subject, module in PAIRS:
        if rng.random() < 0.15:
            continue
        done, at = True, _ago(rng, 40)
        for _ in range(rng.choice([1, 1, 1, 2, 3, 3, 3])):
            day = str(TODAY) if rng.random() < 0.7 else "2026-12-20"
            detail = {"subject": subject, "module": module, "done": done, "at": at}
            rows.append({"kind": "module_state", "day": day, "detail": detail})
            done, at = not done, at + rng.random() * 3600
    rng.shuffle(rows)
    return rows


def _minutes(rng: random.Random, first: int) -> list[dict[str, object]]:
    """Lessons and reviews of today and yesterday, some odd or not signed."""
    rows: list[dict[str, object]] = []
    for n in range(first, first + rng.randrange(1, 9)):
        subject, module = rng.choice([*PAIRS, *PAIRS, ("sql", "m1")])
        detail: dict[str, object] = {
            "subject": subject,
            "module": module,
            "minutes": rng.choice([3, 5, 8, 14, 26]),
            "ended_at": _ago(rng, rng.choice([2, 2, 12, 20])),
        }
        if rng.random() < 0.5:
            detail["activity"] = "review"
        if rng.random() < 0.1:
            detail |= rng.choice(
                [{"minutes": True}, {"minutes": 0}, {"ended_at": "x"}, {"module": 1}]
            )
        kind = rng.choice(["credit"] * 5 + ["leetcode_theory"] * 5 + ["spend"])
        row: dict[str, object] = {"kind": kind, "detail": detail}
        if rng.random() < 0.9:
            row["entry_id"] = f"t:{n - rng.choice([0] * 9 + [1])}"
        if rng.random() < 0.05:
            row["hmac"] = "0" * 64
        rows.append(row)
    return rows


def _due(rng: random.Random) -> list[dict[str, object]]:
    """The due times of each module's cards, mostly none due and all rows good."""
    rows: list[dict[str, object]] = []
    for subject, module in PAIRS * rng.choice([1, 1, 2]):
        if rng.random() < 0.04:
            continue
        late = rng.random() < 0.15
        now = int(NOW.timestamp() * 1000)
        times: list[object] = [
            now
            + rng.randrange(-9, 9 if late else 10) * 3_600_000 * (1 if late else 0)
            + (0 if late else rng.randrange(6_000_000, 90_000_000))
            for _ in range(rng.randrange(4))
        ]
        at = _ago(rng, 11 if rng.random() < 0.9 else 40)
        detail: dict[str, object] = {"subject": subject, "module": module, "at": at}
        detail["due_ms"] = times
        if rng.random() < 0.04:
            detail |= rng.choice([{"due_ms": [True]}, {"at": None}, {"due_ms": 5}])
        rows.append({"kind": "review_due", "detail": detail})
        if rng.random() < 0.01:
            rows[-1]["hmac"] = "0" * 64
    return rows


def _revisions(rng: random.Random) -> list[dict[str, object]]:
    """What post-mortems sent back to its theory."""
    rows: list[dict[str, object]] = []
    for number in range(1, rng.randrange(2, 5)):
        unit = rng.choice(UNITS["units"][:2])
        detail: dict[str, object] = {"unit": unit["id"], "rev": number}
        detail |= {"at": _ago(rng, 48), **unit["tutor"]}
        if rng.random() < 0.1:
            detail |= rng.choice([{"modules": []}, {"rev": True}, {"at": "x"}])
        rows.append({"kind": "postmortem_rev", "detail": detail})
    return rows


def _paid(rng: random.Random, home: Home) -> list[object]:
    """Tutor credits from before this case, some forged."""
    day = str(TODAY)
    ids = [
        *(f"theory:{day}:{n}" for n in rng.sample(range(1, 6), rng.randrange(4))),
        *rng.sample(
            [
                f"theory-done:{SUBJECT}:m1",
                f"theory-redone:{SUBJECT}:arrays:1",
                f"review-clear:{day}:arrays",
                "theory:2026-12-23:1",
            ],
            rng.randrange(3),
        ),
    ]
    rows: list[object] = []
    for entry_id in ids:
        spent = rng.choice(["0", "4", "12", "20", "x"])
        entry = LedgerEntry(
            entry_id=entry_id,
            kind="credit",
            day="2026-12-23" if entry_id.startswith("theory:2026-12-23") else day,
            created_at="",
            amount=1,
            detail={
                "source": "tutor-theory",
                "unit": rng.choice([*UNIT_IDS, "review"]),
                "minutes": rng.choice(["12", "24"]),
                "reviews": spent,
            },
        )
        signed = rng.random() < 0.9
        rows.append(to_json(sign(entry, key_file=home.key) if signed else entry))
    return rows


def _fill(rng: random.Random, home: TutorHome) -> list[dict[str, object]]:
    """Write every file of a case; answers the tutor's minutes."""
    ledger = _solves(rng, home)
    solved = ledger["entries"]
    rows = [*(solved if isinstance(solved, list) else []), *_paid(rng, home)]
    home.put("guard_ledger", json.dumps(ledger | {"entries": rows}))
    home.put("pool_cache", json.dumps(_pool(rng, home)))
    home.put_rows("module_state", _states(rng))
    minutes = _minutes(rng, 0)
    if rng.random() < 0.95:
        home.put_rows("ledger", minutes)
    if rng.random() < 0.95:
        home.put_rows("review_due", _due(rng))
    if rng.random() < 0.7:
        (home.folder / "postmortems").mkdir()
        home.put_rows("postmortems/revisions", _revisions(rng))
    if rng.random() < 0.3:
        solves = rng.choice([[], ["p1"], ["p1", "p3"]])
        row: dict[str, object] = {"entry_id": "finish:arrays:1"}
        row["detail"] = {"unit": "arrays", "solves": solves}
        home.put_rows("unit_finish", [row, row | {"hmac": "0" * 64}])
    return minutes


def _poll(home: TutorHome, now: datetime) -> dict[str, object]:
    """One look of Python's, with the files it reads and those it leaves."""
    files = dict(home.files)
    ledger = load_ledger(home.path("guard_ledger"), key_file=home.key)
    seen = poll_theory(
        ledger, home.path("guard_ledger"), day=TODAY, now=now, key_file=home.key
    )
    state = seen.state
    into = None
    if state is not None:
        into = minutes_into_credit(ledger, state, seen.minutes, day=TODAY)
    return {
        "now": int(now.timestamp() * 1_000_000),
        "files": files,
        "state": None if state is None else astuple(state),
        "minutes": seen.minutes,
        "minted": [entry.entry_id for entry in seen.minted],
        "into": into,
        "credits": theory_credits(ledger, day=TODAY),
        "after": {
            name: home.text(name)
            for name in ("guard_ledger", "unit_finish", "theory_phase")
        },
    }


def _case(rng: random.Random, folder: Path) -> dict[str, object]:
    """Two looks at one home, then its due cards and a trial post-mortem."""
    home = TutorHome(folder)
    minutes = _fill(rng, home)
    with home.patched():
        ledger = load_ledger(home.path("guard_ledger"), key_file=home.key)
        _old_phase(rng, home, gather_phase(ledger, key_file=home.key))
        first = _poll(home, NOW)
        home.files.clear()
        home.put_rows("ledger", minutes + _minutes(rng, 20))
        if rng.random() < 0.5:
            home.put_rows("module_state", _states(rng))
        second = _poll(home, LATER)
        at = int(LATER.timestamp() * 1000)
        due = [
            _review_due.check_due(pairs, at, key_file=home.key)
            for pairs in (PAIRS[:2], PAIRS[2:], [])
        ]
        ledger = load_ledger(home.path("guard_ledger"), key_file=home.key)
        unit = rng.choice(UNIT_IDS)
        previews = []
        for now in (NOW, LATER):
            _unit_finish.write_preview(ledger, unit, now=now, key_file=home.key)
            previews.append(home.text("postmortem_dry_run"))
    return {
        "looks": [first, second],
        "due": [[read.status.value, read.count, read.target] for read in due],
        "preview": [unit, *previews],
    }


def theory() -> list[dict[str, object]]:
    """Random homes, polled twice."""
    rng = random.Random(20261224)
    cases = []
    for _ in range(80):
        with tempfile.TemporaryDirectory() as folder:
            cases.append(_case(rng, Path(folder)))
    return cases


def shown() -> list[dict[str, object]]:
    """The files that are only shown: cards, their log, and what holds them."""
    rng = random.Random(20261224)
    cases = []
    for _ in range(80):
        with tempfile.TemporaryDirectory() as folder:
            cases.append(_shown_case(rng, TutorHome(Path(folder))))
    return cases


def _shown_files(rng: random.Random) -> dict[str, str]:
    """The three files as texts, some of them damaged."""
    ids = [f"c{n}" for n in range(6)]
    cards: dict[str, object] = {
        card: {"module": rng.choice(["m1", "m2", "m3"])}
        | rng.choice([{}, {}, {"suspended": False}, {"suspended": True}])
        for card in ids
    }
    log = [
        json.dumps({"k": kind, "s": SUBJECT, "c": card})
        for card in ids
        for kind in rng.choice([[], *[["taught"]] * 5, ["taught", "untaught"]])
    ]
    odd = ["", "  ", '{"k": "tau', "[1]", '{"k": "taught", "s": 1, "c": "c1"}']
    log[2:2] = rng.sample(odd, rng.randrange(4))
    lists = ("untaught", "unreviewed", "flagged")
    held: dict[str, object] = {
        module: {name: rng.sample(ids, rng.randrange(3)) for name in lists}
        for module in ("m1", "m2")
    }
    for name in lists:
        held[name] = {name: ["c9"]}
    subjects = rng.choice([{SUBJECT: held}] * 6 + [{}, {SUBJECT: None}])
    document: object = {"version": 1, "subjects": subjects}
    if rng.random() < 0.3:
        cards["odd"] = rng.choice([7, {}, {"module": None}])
    if rng.random() < 0.3:
        held["odd"] = rng.choice([7, {"flagged": None}, {"untaught": [1]}, {}])
    if rng.random() < 0.15:
        document = rng.choice([[], {"version": 2, "subjects": {}}, {"version": 1}])
    texts = {
        "log.jsonl": "\n".join(log),
        f"subjects/{SUBJECT}/cards.json": json.dumps(cards),
        "module_held.json": json.dumps(document),
    }
    if rng.random() < 0.3:
        name = rng.choice(list(texts))
        spoiled = rng.choice([None, "{", "[]"])
        del texts[name]
        if spoiled is not None:
            texts[name] = spoiled
    return texts


def _shown_case(rng: random.Random, home: TutorHome) -> dict[str, object]:
    """One tutor folder, and what the lock would show of it."""
    texts = _shown_files(rng)
    (home.folder / "subjects" / SUBJECT).mkdir(parents=True)
    for name, text in texts.items():
        (home.folder / name).write_text(text, encoding="utf-8")
    modules = ["m1", "m2", "m4"]
    with home.patched():
        read = load_curriculum()
        if read is None:
            raise RuntimeError("the three units above do not load")
        states = [state.name.lower() for state in _theory.unit_theory(read)]
        counts = _theory.module_cards(SUBJECT, modules)
    held = _tutor_held.read_held(home.folder, SUBJECT)
    return {
        "files": texts,
        "theory": states,
        "cards": counts,
        "held": None
        if held is None
        else {name: _tutor_held.step_for(one) for name, one in held.items()},
        "counts": None if held is None else _tutor_held.held_counts(held, modules),
    }


def _parts(case: dict[str, Any]) -> list[dict[str, object]]:
    """A case as five small rows: files and answers of each look, and the rest."""
    parts: list[dict[str, object]] = []
    for look in case.pop("looks"):
        parts += [{"files": look.pop("files")}, look]
    return [*parts, case]


def main() -> int:
    """Write the golden files of the theory rules."""
    write_golden("theory", [part for case in theory() for part in _parts(case)])
    write_golden("theory_shown", shown())
    return 0


if __name__ == "__main__":
    sys.exit(main())
