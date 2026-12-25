#!/usr/bin/env python3
"""Write what the Python study rules answer, for the Dart port's tests.

The half of ``dart_parity.py`` for curriculum, phase and theory; that script
runs this one. Each case holds the files as text, as Python wrote them, so the
Dart must read the same bytes and find the same signatures good.
"""

from __future__ import annotations

from contextlib import ExitStack
from dataclasses import astuple
from datetime import date, datetime, timedelta, timezone
import json
from pathlib import Path
import random
import shutil
import sys
import tempfile
from typing import Any, TYPE_CHECKING
from unittest import mock

from gatelock.log_integrity import compute_entry_hmac

from leetcode_guard import (
    _constants,
    _curriculum,
    _phase_file,
    _push_trigger,
    _tutor_signed,
)
from leetcode_guard._ledger import LedgerEntry, sign, to_json
from leetcode_guard._ledger_io import load_ledger
from leetcode_guard._phase_inputs import gather_phase

if TYPE_CHECKING:
    from leetcode_guard._phase import PhaseState

# A case makes its own ledger the production one, and each save of that one asks
# systemd for a push of the REAL snapshot: 19 500 of them on 25 Dec 2026.
mock.patch.object(_push_trigger, "_spawn").start()

GOLDEN = Path(__file__).resolve().parents[1] / "app/test/guard/golden"
TODAY = date(2026, 12, 24)
NOW = datetime(2026, 12, 24, 12, 30, 1, 250, tzinfo=timezone(timedelta(hours=1)))
SUBJECT = "algorithms"
PIECE = 14_900
"""The most bytes in one numbered golden file."""
UNITS: dict[str, list[dict[str, Any]]] = {
    "units": [
        {
            "id": "arrays",
            "tags": ["array"],
            "tutor": {"subject": SUBJECT, "modules": ["m1", "m2"]},
        },
        {
            "id": "stacks",
            "tags": ["stack"],
            "tutor": {"subject": SUBJECT, "modules": ["m3"]},
        },
        {"id": "graphs", "tags": ["graph"]},
    ]
}
"""Three units: two modules, one, and one with nothing to teach."""


def curriculum() -> list[dict[str, object]]:
    """Curriculum files, good and bad, and the block of each set of topics."""
    tutor = {"subject": "algorithms", "modules": ["m1", "m2"]}
    units: list[object] = [
        {"id": "arrays", "tags": ["array", "string"], "tutor": tutor},
        {"id": "stacks", "tags": ["stack"], "tutor": {}},
        {"id": "script", "tags": [], "untagged": True},
        {"id": "graphs", "tags": ["graph"]},
    ]
    order = ["stacks", "graphs", "script", "arrays"]
    bad_units: list[object] = [
        "arrays",
        {"id": "", "tags": []},
        {"id": "x", "tags": "array"},
        {"id": "x", "tags": [1]},
        {"id": "x", "tags": [], "tutor": None},
        {"id": "x", "tags": [], "tutor": {"subject": "s"}},
        {"id": "x", "tags": [], "tutor": {"subject": "", "modules": ["m"]}},
        {"id": "x", "tags": [], "tutor": {"subject": "s", "modules": [""]}},
        {"id": "arrays", "tags": []},
        {"id": "x", "tags": ["graph"]},
    ]
    shipped = json.loads(_curriculum.SHIPPED_CURRICULUM_FILE.read_text())
    documents: list[dict[str, object]] = [
        {"units": units},
        {"units": units, "claim_order": order},
        {"units": units, "claim_order": order[1:]},
        {"units": units, "claim_order": [*order[1:], "graphs"]},
        {"units": units[:2]},
        {"units": []},
        {},
        shipped,
    ]
    documents[7:7] = [{"units": [*units, row]} for row in bad_units]
    return [_blocks(document) for document in documents]


def _blocks(document: dict[str, object]) -> dict[str, object]:
    """Which block Python puts every pair of the file's topics in."""
    read = _curriculum.parse_curriculum(document)
    if read is None:
        return {"document": document, "units": None}
    tags = sorted({tag for unit in read.units for tag in unit.tags} | {"new"})
    pairs = [[], *([one, two] for one in tags for two in tags if one <= two)]
    return {
        "document": document,
        "units": [
            [unit.unit_id, sorted(unit.tags), unit.subject, list(unit.modules)]
            for unit in read.units
        ],
        "topics": [[pair, read.unit_index(pair)] for pair in pairs],
    }


class Home:
    """The files of one case, and the Python modules reading them there."""

    def __init__(self, folder: Path) -> None:
        """An empty home in ``folder`` with a key and the three units."""
        self.folder = folder
        self.key = folder / "key"
        self.key.write_bytes(b"secret")
        self.files: dict[str, str] = {}
        self.put("curriculum", json.dumps(UNITS))

    def path(self, name: str) -> Path:
        """Where the case's file ``name`` is."""
        return self.folder / f"{name}.json"

    def put(self, name: str, text: str) -> None:
        """Write one file and keep its text for the golden case."""
        self.path(name).write_text(text, encoding="utf-8")
        self.files[name] = text

    def signed(self, row: dict[str, object]) -> dict[str, object]:
        """``row`` with the case's signature."""
        return row | {"hmac": compute_entry_hmac(row, key_file=self.key)}

    def patched(self) -> ExitStack[bool | None]:
        """Point the Python modules at this home until the block ends."""
        stack = ExitStack()
        for module, name, path in (
            (_constants, "POOL_CACHE_FILE", self.path("pool_cache")),
            (_curriculum, "CURRICULUM_FILE", self.path("curriculum")),
            (_phase_file, "PHASE_FILE", self.path("theory_phase")),
            (_tutor_signed, "TUTOR_DIR", self.folder),
        ):
            stack.enter_context(mock.patch.object(module, name, path))
        return stack


def _spoil(rng: random.Random, row: dict[str, object], odds: float) -> None:
    """Now and then edit a signed row, or give it no signature at all."""
    if rng.random() < odds:
        row.update(rng.choice([{"hmac": "0" * 64}, {"hmac": None}, {"day": "x"}]))


def _state_rows(rng: random.Random, home: Home) -> list[object]:
    """The tutor's rows of finished modules, some odd, a few not signed."""
    odd_key = Home(Path(tempfile.mkdtemp(dir=home.folder)))
    odd_key.key.write_bytes(b"other PC")
    rows: list[object] = []
    for n in range(rng.randrange(1, 14)):
        at: object = rng.choice([n, n + 0.1, 1e16, 1.5e-05, 1798142833.172741])
        detail: dict[str, object] = {
            "subject": rng.choice([SUBJECT] * 9 + ["sql"]),
            "module": rng.choice(["m1", "m2", "m3"]),
            "done": rng.random() < 0.93,
            "at": at,
        }
        if rng.random() < 0.05:
            detail |= rng.choice([{"at": True}, {"done": 1}, {"module": None}])
        kind = rng.choice(["module_state"] * 19 + ["credit"])
        row: dict[str, object] = {"kind": kind, "entry_id": f"s:{n}", "day": str(TODAY)}
        signer = odd_key if rng.random() < 0.03 else home
        signed = signer.signed(row | {"detail": detail})
        _spoil(rng, signed, 0.01)
        rows.append(signed)
    if rng.random() < 0.03:
        rows.append("no row")
    return rows


def _pool(rng: random.Random, home: Home) -> dict[str, object]:
    """A problem list over the three units and none, mostly signed and whole."""
    problems: list[object] = [
        {
            "frontendQuestionId": str(n),
            "title": rng.choice(
                ["Two  Sum\n", "x" * 130, "Za\u017c\u00f3\u0142\u0107"]
            ),
            "titleSlug": f"p{n}",
            "difficulty": rng.choice(["Easy"] * 4 + ["Hard"]),
            "acRate": rng.choice([50, 58.262634299625205]),
            "paidOnly": rng.random() < 0.2,
            "status": rng.choice([None, "ac", 7]),
            "topicTags": [{"slug": tag} for tag in rng.sample(TAGS, rng.randrange(3))],
        }
        for n in range(6)
    ]
    if rng.random() < 0.2:
        problems += ["row", {"titleSlug": ""}, {"titleSlug": "a", "acRate": True}]
        problems += [{"titleSlug": "b", "acRate": 1, "difficulty": None}]
        problems += [{"titleSlug": "c", "acRate": 1, "difficulty": "Easy"}]
    pool: dict[str, object] = {
        "version": rng.choice([1] * 30 + [2]),
        "fetched_at": rng.choice([1798099405.301141] * 30 + ["now"]),
        "complete": rng.random() < 0.95,
        "problems": problems,
    }
    signed = home.signed(pool)
    _spoil(rng, signed, 0.04)
    return signed


TAGS = ["array", "stack", "graph", "new"]


def _solves(rng: random.Random, home: Home) -> dict[str, object]:
    """A ledger with some of the problems solved, now and then a forged one."""
    rows: list[object] = []
    for n in range(6):
        if rng.random() < 0.3:
            continue
        entry = LedgerEntry(
            entry_id=f"ac:{n}",
            kind=rng.choice(["credit", "seen", "seen", "charge"]),
            day=str(TODAY),
            created_at="",
            amount=1,
            detail=rng.choice([{"title_slug": f"p{n}"}] * 9 + [{}]),
        )
        if rng.random() < 0.95:
            entry = sign(entry, key_file=home.key)
        rows.append(to_json(entry))
    return {"version": 1, "entries": rows}


def old_phase(rng: random.Random, home: Home, now: PhaseState | None) -> None:
    """The phase file as an earlier run left it, sometimes edited or odd."""
    if rng.random() < 0.15:
        return
    unit, phase = rng.choice(["arrays", "stacks", ""]), rng.choice(["theory", "solve"])
    modules = rng.choice([["m1", "m2"], ["m3"], ["m1"]])
    if now is not None and rng.random() < 0.5:
        unit, phase, modules = now.unit, now.phase, list(now.modules)
    if now is not None and rng.random() < 0.3:
        unit = now.unit
    pairs = [[SUBJECT, module] for module in modules] if phase == "theory" else []
    detail: dict[str, object] = {"unit": unit, "phase": phase, "teachable": pairs}
    detail |= rng.choice([{"at": 7, "theory_since": 5.5}] * 6 + [{"at": 7}, {}])
    if rng.random() < 0.1:
        detail |= rng.choice([{"teachable": [["a"]]}, {"phase": "x"}, {"unit": 1}])
    row = {"kind": "theory_phase", "entry_id": "phase", "day": "2026-12-01"}
    signed = home.signed(row | {"detail": detail})
    _spoil(rng, signed, 0.1)
    home.put("theory_phase", json.dumps(signed))


def _phase_case(rng: random.Random, folder: Path) -> dict[str, object]:
    """One home, and what Python makes of its phase."""
    home = Home(folder)
    home.put("ledger", json.dumps(_solves(rng, home)))
    if rng.random() < 0.97:
        home.put("pool_cache", json.dumps(_pool(rng, home)))
    if rng.random() < 0.97:
        states = {"version": 1, "entries": _state_rows(rng, home)}
        home.put("module_state", json.dumps(states))
    with home.patched():
        ledger = load_ledger(home.path("ledger"), key_file=home.key)
        state = gather_phase(ledger, key_file=home.key)
        old_phase(rng, home, state)
        before = _phase_file.read_phase(home.key)
        answer: dict[str, object] = {
            "files": dict(home.files),
            "state": None if state is None else astuple(state),
            "before": None if before is None else astuple(before),
        }
        if state is not None:
            answer["since"] = _phase_file.phase_since(state, home.key)
            _phase_file.write_phase(state, day=TODAY, now=NOW, key_file=home.key)
            answer["after"] = home.path("theory_phase").read_text(encoding="utf-8")
    return answer


def phase() -> list[dict[str, object]]:
    """Random homes with every kind of damage, read and written by Python."""
    rng = random.Random(20261224)
    cases = []
    for _ in range(120):
        with tempfile.TemporaryDirectory() as folder:
            cases.append(_phase_case(rng, Path(folder)))
    return cases


def write_golden(name: str, rows: list[dict[str, object]]) -> None:
    """Write ``rows`` in order as numbered files that can each be read whole."""
    folder = GOLDEN / name
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    pieces: list[list[str]] = [[]]
    for row in rows:
        text = json.dumps(row)
        used = sum(len(other) + 2 for other in pieces[-1])
        if pieces[-1] and used + len(text) + 3 > PIECE:
            pieces.append([])
        pieces[-1].append(text)
    for number, piece in enumerate(pieces):
        text = "[" + ",\n".join(piece) + "]\n"
        (folder / f"{number:03}.json").write_text(text, encoding="utf-8")


def main() -> int:
    """Write every golden file of the study rules."""
    GOLDEN.mkdir(parents=True, exist_ok=True)
    for name, rows in (("curriculum", curriculum()), ("phase", phase())):
        text = "[" + ",\n".join(json.dumps(row) for row in rows) + "]\n"
        (GOLDEN / f"{name}.json").write_text(text, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
