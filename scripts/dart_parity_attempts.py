#!/usr/bin/env python3
"""Write what the Python attempt modules answer, for the Dart port's tests.

``dart_parity.py`` runs this script with the others.
"""

from __future__ import annotations

from datetime import date
import json
import logging
from pathlib import Path
import sys
import tempfile

from dart_parity_study import write_golden

from leetcode_guard import (
    _attempt_model as model,
    _attempt_queries as queries,
    _attempt_store as store,
)
from leetcode_guard._leetcode import GraphQLResult

_logger = logging.getLogger(__name__)

# 2026-12-24 12:00 UTC: near noon, so every zone agrees on the day.
NOON = 1798113600
DAY = 86400


def _record(**change: object) -> dict[str, object]:
    record: dict[str, object] = {
        "day": "2026-12-24",
        "slug": "two-sum",
        "beats": [[NOON, "description"], [NOON + 20, "éditorial 😀"]],
        "submissions": {"7": {"status": "Wrong Answer", "at": NOON + 30}},
    }
    record.update(change)
    return record


def _document(*records: object, key: str = "2026-12-24|two-sum") -> object:
    return {"version": 1, "records": {key: record for record in records}}


def documents() -> list[object]:
    """Decoded files: good, and wrong in every field."""
    wrong: list[object] = [None, True, 1, 1.5, "x", [], {}]
    cases: list[object] = [*wrong, {"version": 1}, {"version": 2, "records": {}}]
    cases += [{"version": "1", "records": {}}, {"version": 1.0, "records": {}}]
    cases += [{"version": 1, "records": value} for value in wrong]
    cases += [_document(value) for value in wrong]
    for field in ("day", "slug", "beats", "submissions", "theory_at_solve"):
        cases += [_document(_record(**{field: value})) for value in wrong]
    beats = [[1], [[1, "a", 2]], [[1.0, "a"]], [[True, "a"]], [["1", "a"]]]
    beats += [[[1, 2]], [[1, "a"], [2]], [[1]]]
    cases += [_document(_record(beats=value)) for value in beats]
    rows: list[object] = [1, {}, {"status": 1, "at": 1}, {"status": "a"}]
    rows += [{"status": "a", "at": True}, {"status": "a", "at": 1.0}]
    rows += [{"status": "a", "at": "1"}, {"status": "a", "at": 1, "more": 2}]
    cases += [_document(_record(submissions={"1": row})) for row in rows]
    cases += [
        _document(_record(theory_at_solve=value))
        for value in (*model.THEORY_VALUES, "Done", None)
    ]
    for day in ("20261224", "2026-02-30", "0000-01-01", "2026-12-24\n", "0001-01-01"):
        cases.append(_document(_record(day=day), key=f"{day}|two-sum"))
    cases.append(_document(_record(), key="2026-12-24|other"))
    cases.append(_document(_record(extra=1)))
    mixed = {"b|x": 1, "2026-12-24|two-sum": _record()}
    cases.append({"version": 1, "records": mixed, "more": 0})
    return cases


def model_rows() -> list[dict[str, object]]:
    """Each file read and written back, then days, cutoffs and pruning."""
    rows: list[dict[str, object]] = []
    for raw in documents():
        parsed = model.parse_document(raw)
        out = None if parsed is None else json.dumps(model.to_document(parsed))
        rows.append({"raw": json.dumps(raw), "out": out})
    for seconds in (0, NOON, NOON - 200 * DAY, 253402257600, 253402387200, 10**13):
        try:
            day: str | None = model.day_of(seconds)
        except (ValueError, OverflowError, OSError) as error:
            _logger.warning("no day for %s: %s", seconds, error)
            day = None
        rows.append({"seconds": seconds, "day": day})
    for today in ("2026-12-24", "2027-03-01", "2028-03-01"):
        floor = model.cutoff(date.fromisoformat(today))
        before = date.fromordinal(date.fromisoformat(floor).toordinal() - 1)
        records = {
            day: model.AttemptRecord(day, "s")
            for day in (before.isoformat(), floor, today)
        }
        model.prune(records, date.fromisoformat(today))
        rows.append({"today": today, "floor": floor, "kept": list(records)})
    return rows


def _beat(now: float, tab: str = "description", slug: str = "two-sum") -> object:
    return {"op": "beat", "now": now, "slug": slug, "tab": tab}


def _merge(*rows: list[object], now: float = NOON) -> object:
    return {"op": "merge", "now": now, "rows": list(rows)}


def _theory(theory: str, slug: str = "two-sum", now: float = NOON) -> object:
    return {"op": "theory", "now": now, "slug": slug, "theory": theory}


def scenarios() -> list[tuple[str | None, list[object]]]:
    """A starting file (or none), then what is done to it."""
    old = model.day_of(NOON - 181 * DAY)
    edge = model.day_of(NOON - 180 * DAY)
    kept = {
        f"{day}|x": {"day": day, "slug": "x", "beats": [], "submissions": {}}
        for day in (old, edge)
    }
    full = json.dumps({"version": 1, "records": kept})
    beats = [_beat(NOON + 0.9), _beat(NOON + 9.9), _beat(NOON + 10)]
    beats += [_beat(NOON + 11, "editorial"), _beat(NOON - 500, "editorial")]
    beats += [_beat(NOON - 500, "zażółć 😀"), _beat(NOON + 30, slug="a|b")]
    merged = [
        _merge(),
        _merge(["1", "two-sum", "Wrong Answer", NOON]),
        _merge(
            ["1", "two-sum", "Accepted", NOON + 1],
            ["2", "two-sum", "Accepted", NOON + 2],
            ["2", "two-sum", "Runtime Error", NOON + 3],
            ["3", "other", "Accepted", NOON - DAY],
        ),
        _merge(["4", "x", "Accepted", NOON - 181 * DAY]),
        _merge(["5", "y", "Accepted", NOON - 180 * DAY]),
    ]
    theory = [_theory("done"), _beat(NOON), _theory("pending", "other")]
    theory += [_theory("done"), _theory("none"), _theory("Done")]
    cases: list[tuple[str | None, list[object]]] = [
        (None, beats),
        (None, merged),
        (None, theory),
        (full, [_theory("done")]),
        (full, [_beat(NOON)]),
        (full, [_merge(["1", "x", "Accepted", NOON])]),
    ]
    bad = ["", "{", "null", "[]", '{"version": 2, "records": {}}', "\ufeff{}"]
    bad.append('\ufeff{"version": 1, "records": {}}')
    cases += [(text, [_theory("done"), _beat(NOON)]) for text in bad]
    cases.append(("{", [_merge(["1", "x", "Accepted", NOON])]))
    return cases


def _apply(path: Path, op: dict[str, object]) -> object:
    now = op["now"]
    if op["op"] == "beat":
        return store.add_beat(op["slug"], op["tab"], now=now, path=path).value
    if op["op"] == "merge":
        rows = [tuple(row) for row in op["rows"]]
        return store.merge_submissions(rows, now=now, path=path)
    try:
        return store.snapshot_theory(
            "2026-12-24", op["slug"], op["theory"], now=now, path=path
        )
    except ValueError as error:
        _logger.warning("no snapshot: %s", error)
        return "raised"


def _text(path: Path) -> str | None:
    return path.read_bytes().decode("utf-8") if path.exists() else None


def store_rows() -> list[dict[str, object]]:
    """What each write answers, and the bytes it leaves."""
    rows: list[dict[str, object]] = []
    for start, ops in scenarios():
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "attempts.json"
            if start is not None:
                path.write_bytes(start.encode("utf-8"))
            loaded = json.dumps(model.to_document(store.load(path)))
            steps = []
            for op in ops:
                out = _apply(path, op)
                aside = _text(path.with_name("attempts.json.corrupt"))
                steps.append(
                    {"ask": op, "out": out, "file": _text(path), "aside": aside}
                )
        rows.append({"start": start, "loaded": loaded, "steps": steps})
    return rows


def _row(**change: object) -> dict[str, object]:
    row: dict[str, object] = {
        "id": "11",
        "lang": "python3",
        "statusDisplay": "Accepted",
        "timestamp": str(NOON),
        "title": "Two Sum",
        "titleSlug": "two-sum",
    }
    row.update(change)
    return row


def answers() -> list[dict[str, object]]:
    """What the network may say."""
    wrong: list[object] = [None, True, 0, 12, 1.5, "", "x", [], {}]
    lists: list[object] = [[], [_row()], wrong, [_row(), 1, _row(id=12)]]
    for field in ("id", "statusDisplay", "timestamp", "titleSlug"):
        lists.append([_row(**{field: value}) for value in wrong])
    odd = [" 5", "-5", "+5", "1_0", "5.0", "٥", "²", "007", "5\n", -5]
    lists.append([_row(timestamp=value) for value in odd])
    cases = [{"data": {"recentSubmissionList": value}} for value in lists]
    cases += [{"data": {"recentSubmissionList": value}} for value in wrong]
    cases += [{"data": None}, {"data": {}}]
    cases += [{"transport": "HTTP 500"}, {"transport": ""}, {"errors": ["no"]}]
    cases.append({"errors": ["no"], "data": {"recentSubmissionList": []}})
    return cases


def query_rows() -> list[dict[str, object]]:
    """Each answer and the rows it gives, after what is asked."""
    asked: list[object] = []
    rows: list[dict[str, object]] = []
    for answer in answers():
        result = GraphQLResult(
            data=answer.get("data"),
            errors=tuple(answer.get("errors", ())),
            transport_error=answer.get("transport"),
        )

        def post(query: str, variables: dict[str, object], result=result) -> object:
            asked[:] = [query, variables]
            return result

        found = queries.fetch_recent_submissions(post, "kuhy")
        out = None
        if found is not None:
            out = [[f.submission_id, f.slug, f.status, f.at] for f in found]
        rows.append({"answer": answer, "out": out})
    return [{"query": asked[0], "variables": asked[1]}, *rows]


def main() -> int:
    """Write every golden file of the attempt modules."""
    write_golden("attempt_model", model_rows())
    write_golden("attempt_store", store_rows())
    write_golden("attempt_queries", query_rows())
    return 0


if __name__ == "__main__":
    sys.exit(main())
