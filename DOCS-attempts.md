# Attempt log and the flag (stage 2)

The extension reports which problem tab is on screen. The log turns that into
"how long did this solve take"; a long solve of an already-taught unit is
**flagged** for review. All of it is display-only.

## Data flow

1. The extension (manifest 1.1.1) POSTs `{"slug", "tab"}` to
   `127.0.0.1:8782/beat` on load, on a route change, when the tab becomes
   visible, and once a minute while visible. A hidden tab sends nothing.
2. `leetcode-guard-web.service` (`_web_server`, status API on 8771) starts a
   second loopback listener, `_attempt_server`. It checks the origin (none, or
   `chrome-extension://`), the size (256 bytes), the slug (regex, and present in
   the cached pool) and the tab, then stores a beat stamped with the SERVER clock.
3. The one-minute harvester prints an `attempts:` line after `run_harvest`
   (`_attempt_line`). On the first sight of a solve it stores the unit's theory
   state. While a beat is under 2 minutes old it also fetches the public
   `recentSubmissionList` (20 rows, every status, no cookie) and merges the
   failed submissions. It never touches the ledger and cannot change the
   harvester's exit code.
4. `python3 -m leetcode_guard --flagged [--json]` and the read-only MCP tool
   `get_flagged` read the ledger and `attempts.json` and print the report.

Port 8782, not 8773: book-guard's desktop wrapper owns 8773.

## `attempts.json`

`<DATA_DIR>/attempts.json`, one record per local day and slug, kept 180 days:

```json
{"version": 1, "records": {"2026-11-21|two-sum": {
  "day": "2026-11-21", "slug": "two-sum",
  "beats": [[1795287000, "description"]],
  "submissions": {"123": {"status": "Wrong Answer", "at": 1795287100}},
  "theory_at_solve": "done"}}}
```

Two processes write it under an `flock` on `attempts.json.lock`: the web
service (beats) and the harvester (submissions, theory snapshot).

## Definitions

- **Solve**: the earliest credit of a slug. Its accept time is the credit's
  `submitted_at`. Later credits of the slug are repeats.
- **Active time**: the sum of the gaps of at most 5 minutes between beats of
  that slug, up to the accept time, across days.
- **Flagged**: active time over 20 minutes AND the unit's theory was `done` at
  solve time.
- **Unknown**: no beat before the accept. Never flagged, never in the share.

Flags are derived at read time. Only `theory_at_solve` is stored, once per
record, never overwritten ("a flag is fixed at solve time"). The report lists
flagged solves, measured solves of the last 28 days, unknown solves and the
share under 10 minutes (`null` with no data).

## How a flag clears (stage 3)

Only a finished review clears a flag. The coach (0.1.6, `/leetcode review`)
appends a `review` event to the problem's session log,
`~/.local/share/leetcode-coach/sessions/<date>-<slug>.jsonl`, once kuhy names
one cause: `statement`, `missing-idea`, `idea-to-code`, `debugging` or
`interruption`. A `missing-idea` review may also name the curriculum unit in
`module`; the guard ignores it.

`_coach_reviews.reviewed_slugs()` reads those logs and returns every slug with
such an event. `--flagged` and `get_flagged` pass that set as
`load_report(cleared=...)`, so a reviewed solve drops out of `flagged` and
stays in `measured`.

- A `review` with no cause, or a cause outside the five, clears nothing.
- A folder that cannot be listed means "could not check": a warning, nothing
  cleared, every flag stays. The command still prints and exits 0.
- A missing folder means no reviews yet: nothing cleared, no warning.
- An unreadable file or a torn line is skipped with a warning.

The log is plain unsigned JSONL, so editing it can only hide a row of a review
list; `_coach_reviews` is in the display-only import ban below.

A `skeleton` event (payload `unit`) means the coach showed kuhy a code
skeleton during that session. For the coach sign-off
(`scripts/verify_coach_signoff.py`) any `skeleton` event ranks above H1, so
the session does not count. The hint ladder itself stays H0-H3.

## Failure paths

| Failure | Result | Fails open? |
|---|---|---|
| Port 8782 taken | warning; status API keeps running | yes |
| Pool cache missing or unreadable | `/beat` answers 503, nothing stored | yes |
| Unknown slug, bad origin, bad body | 404 / 403 / 400 / 411 / 413 | yes, nothing stored |
| Lock not obtained in 2 s | write skipped, warning | yes |
| `attempts.json` corrupt | moved to `attempts.json.corrupt`, fresh file | yes |
| Fetch cannot check (HTTP 200, null payload) | `attempts: could not check`, nothing merged | yes |
| Theory reader or whole `attempts_line` raises | `unknown` snapshot / `unavailable (<type>)`, warning; harvest unaffected | yes |
| Coach log folder cannot be listed | warning, no flag cleared | no: flags stay |

Editing `attempts.json` can only add or remove a row in a review list.

## `history/<slug>.json`: the failure of a failed submission

Display-only, beside `attempts.json` (the `history:` journal line, `_history_sync`).
Every row of the mirror that is not `Accepted` may carry one optional nested `failure`
object from LeetCode's `submissionDetails` (measured 2026-11-30, a Compile Error, a Wrong
Answer and a Runtime Error of `maximum-population-year`). This is the reader contract for
the tutor's `postmortem/evidence.py` (`--measure`, `--prompt`); the same text is the
`_history_store` docstring.

```json
{"id": "2205341679", "status": "Wrong Answer", "code": "...", "failure": {
  "kind": "Wrong Answer", "lastTestcase": "[[1950,1961],[1960,1971]]",
  "expectedOutput": "1960", "codeOutput": "1950", "totalCorrect": 36, "totalTestcases": 53}}
```

- `failure` is **optional**. Absent means "not read yet, or a row written before 2026-11-30",
  never "no failure". Older mirror files stay valid. An Accepted row never has one.
- `kind` is always there and first: LeetCode's `statusDisplay` (`Compile Error`, `Runtime
  Error`, `Wrong Answer`, `Time Limit Exceeded`, ...). Every other key is there only when
  LeetCode filled it; `{"kind": ...}` alone is a row that was read and had nothing to say.
- Keys keep LeetCode's names: `compileError` (the compiler message), `runtimeError`,
  `fullCodeOutput`, `lastTestcase` (the failing input), `expectedOutput`, `codeOutput` (the
  actual output), `stdOutput`; ints `totalCorrect` / `totalTestcases` (only when
  `totalTestcases` > 0). A Compile Error's `codeOutput` is a JSON copy of `compileError`.
- Each text field is at most 2000 characters. A longer one is cut to exactly 2000, ending with
  a newline and `[...]`, and the object then has `"truncated": true` (absent otherwise).
- Backfill: a failed row with code but no `failure` is read again, newest first, inside the same
  `CODE_BUDGET` (5 reads a run) as missing code. One `submissionDetails` call fills both. A row whose
  read fails is counted in `failure_tries` (cap 3, apart from `code_tries`) and then left
  alone; the reader ignores that counter.
- The `history:` line ends with `, <n>/<m> failed with detail` when the mirror has failed rows.

## Delayed checks and twin hold-back

Display-only (`_delayed_plan`, `_pool_delayed`); credits, charges, the lock, phase and debt
never read it (`test_display_only_imports.py` bans the modules). A held twin is only not
*suggested*: solving it anyway still credits.

**`leetcode_guard/delayed_checks.json`** (shipped, loaded by `_delayed_checks`, fails open like
`curriculum.json`: missing or malformed means no delayed checks, WARNING when malformed):

```json
{"version": 1, "unit": "prefix-sums", "subject": "leetcode-easy-algorithms-in-typescript",
 "module": "prefix-sums", "slugs": ["find-the-middle-index-in-array", "..."],
 "gate_cards": ["prefix-sum-definition", "..."]}
```

- **Gate** (`_delayed_gate`): the tutor's `log.jsonl` and `subjects/<subject>/cards.json`. Every
  gate card needs a `review` event with `rev >= card.rev`; suspended cards do not count; a card
  missing from `cards.json` keeps the gate closed and logs a WARNING. The gate opens at the latest
  of the per-card earliest qualifying review times.
- The lock puts each old task last (kuhy, 2026-12-19).
  No code checks that a `requeue` got a new fix.
  So `easy_left` keeps each `requeue` off while the list has a free `Easy` row.
  A `twin` is a new task, so `easy_left` skips it.
  A new solve still ends the check.
- **Offer**: once open, each slug is offered from the gate instant, even though it was solved
  before: it is re-added after the ranking (`rank_pool` drops solved problems), behind the rows
  that rank before it (difficulty, then the focus key), with `delayed_check: true` in the
  snapshot, the MCP rows and the status text (glyph `⟳` in the lock). It stays offered until a
  ledger credit at or after `offered_at` (a recorded offer stays even if a later card edit closes
  the gate). The mid-lock "solved" checks do not remove it.
- **Visibility**: ranking behind the normal problems must not hide an offer. A list shorter than
  the pool (`--status`, MCP, the snapshot `suggestions`) keeps every offered check in its window,
  at the end of it (`PoolResolution.window`). The lock rows narrowed to the current unit add the
  offers of other units just inside the first `SUGGESTION_COUNT` rows (`unit_problems`), still
  behind that unit's leading rows.
- **Twins**: `subjects/<subject>/coverage.json` `twins` lists (`keep` / `hold`). A `hold` slug is
  off every suggestion list (pool, snapshot, MCP, lock, study) until `HOLD_SECONDS` = 7x24 h after
  the `keep`'s signed ledger credit (`submitted_at`); then it is offered as a delayed check. A
  `keep` never accepted keeps its `hold` hidden; a `hold` already solved is not offered; no
  `coverage.json` means no holds. Phase sees the full pool: hiding happens after ranking.

**`delayed_checks_seen.json`** (the contract for the tutor's post-mortem; unsigned, written only by
the harvester's `delayed:` step; shape and rules in the `_delayed_seen` docstring):

```json
{"version": 1, "checks": {"<slug>": {"kind": "requeue"|"twin", "unit": "...",
  "offered_at": 1795952370.359, "accepted_submission_id": "2205341679"|null, "solved_at": 1795999999.0|null}}}
```

A slug with `solved_at` set was solved as a delayed check, not as a fresh one-shot. The tutor-side
read is not part of this repo. `attempts.json` is unchanged.

## The import ban

The attempt modules (`_attempt_paths`, `_model`, `_store`, `_io`, `_server`,
`_queries`, `_history_failure`, `_history_queries`, `_history_store`, `_delayed_checks`, `_delayed_gate`, `_delayed_plan`, `_delayed_seen`, `_delayed_sync`, `_delayed_view`, `_twins`, `_pool_delayed`, plus `_attempts`, `_attempt_report` and `_coach_reviews`) must never be imported by
anything that decides, charges or credits; `tests/test_display_only_imports.py`
checks it transitively. `_attempt_line` is the one exception: `_harvest_run`
imports it lazily and fenced, and it never writes the ledger.

## Verify

```bash
python3 -m scripts.verify_heartbeat_extension   # real browser, mock leetcode.com, stub listener
python3 -m scripts.verify_flagged_replay        # real ledger credits, synthetic beats
python3 -m scripts.verify_recent_submissions    # live recentSubmissionList shape
```

The last check is also the `recent-submissions` hook (manual stage). It skips
loudly at exit 0 when LeetCode cannot be reached or answers "could not check".
A change to `extension/manifest.json` needs a Helium restart: a running browser
keeps the old manifest.
