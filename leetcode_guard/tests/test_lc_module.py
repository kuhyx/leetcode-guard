"""scripts/lc_module.py: the repeatable "a module for this task" action (kuhy 2026-12-20)."""

from __future__ import annotations

import importlib.util
import json
from pathlib import Path
import sys

import pytest

_PATH = Path(__file__).resolve().parents[2] / "scripts" / "lc_module.py"
_SPEC = importlib.util.spec_from_file_location("lc_module", _PATH)
assert _SPEC is not None
assert _SPEC.loader is not None
lc = importlib.util.module_from_spec(_SPEC)
sys.modules["lc_module"] = lc
_SPEC.loader.exec_module(lc)

IDS = ["a", "b"]


def _plan(*rows: tuple[str, str, int]) -> dict:
    return {"modules": [{"id": i, "status": s, "cards": c} for i, s, c in rows]}


def test_ready_only_when_every_new_module_has_cards() -> None:
    assert (
        lc.verdict(_plan(("a", "ready", 12), ("b", "generating", 0)), IDS, 0) == "wait"
    )
    assert (
        lc.verdict(_plan(("a", "ready", 12), ("b", "mastered", 9)), IDS, 0) == "ready"
    )
    assert lc.verdict(_plan(("a", "ready", 0), ("b", "ready", 9)), IDS, 0) == "wait"


def test_a_failed_or_never_drafted_module_rearms_the_lock() -> None:
    assert lc.verdict(_plan(("a", "failed", 0), ("b", "ready", 9)), IDS, 0) == "stuck"
    assert lc.verdict(_plan(("a", "locked", 0), ("b", "ready", 9)), IDS, 60) == "wait"
    assert (
        lc.verdict(_plan(("a", "locked", 0), ("b", "ready", 9)), IDS, lc.IDLE_S)
        == "stuck"
    )
    assert lc.verdict(_plan(("a", "ready", 3)), IDS, 0) == "stuck"


def test_drafting_keeps_waiting_past_the_idle_limit() -> None:
    plan = _plan(("a", "generating", 0), ("b", "locked", 0))
    assert lc.verdict(plan, IDS, lc.IDLE_S * 10) == "wait"


def test_map_unit_appends_once_and_names_the_subject(tmp_path: Path) -> None:
    path = tmp_path / "curriculum.json"
    unit = {"id": "u", "tags": ["t"], "tutor": {"subject": "s", "modules": ["u"]}}
    path.write_text(
        json.dumps({"version": 1, "units": [unit, {"id": "v", "tags": []}]})
    )
    assert lc.map_unit(path, "u", ["x", "u"]) == "s"
    assert lc.map_unit(path, "u", ["x"]) == "s"
    assert json.loads(path.read_text())["units"][0]["tutor"]["modules"] == ["u", "x"]
    with pytest.raises(SystemExit):
        lc.map_unit(path, "v", ["x"])


def test_pin_merges_into_existing_pins(tmp_path: Path) -> None:
    path = tmp_path / "pinned.json"
    path.write_text(json.dumps({"old": ["https://o"]}))
    lc.pin(path, [{"id": "a", "urls": ["https://a"]}])
    assert json.loads(path.read_text()) == {"old": ["https://o"], "a": ["https://a"]}


@pytest.mark.parametrize(
    "mod",
    [
        {"id": "a", "title": "t" * 81, "summary": "s", "urls": ["https://a"]},
        {"id": "a", "title": "t", "summary": "s" * 301, "urls": ["https://a"]},
        {"id": "a", "title": "t", "summary": "s", "urls": ["http://a"]},
        {"id": "a", "title": "t", "summary": "s", "urls": []},
    ],
)
def test_check_modules_refuses_what_the_tutor_would(mod: dict) -> None:
    with pytest.raises(SystemExit):
        lc.check_modules([mod])
