# Flutter status app and its snapshot contract (shipped)

This doc names the old Python files.
The file `app/lib/guard/name.dart` now does the job of `_name.py`.

Spec agreed 2026-10-23; shipped (tkinter window deleted, app on the phone).
The decisions and the snapshot schema below are the record both sides build on.

## Goal

The tkinter status window (`leetcode_guard/status_view.py` + `_status_*`
sections) becomes a mobile-friendly Flutter app with three tabs:
**Status** (all 9 current sections: verdict, credits, progress/projection with
date control, solves, days, budgets, integrity, environment, suggestions),
**Coach** (from DOCS-coach-spec.md session logs: req-before-code, hint rungs,
re-tests due, cluster progress) and **Profile** (LeetCode difficulty split
solved/total, current + longest streak, 52-week submission heatmap,
acceptance rate).

## Decisions

1. **Data path.** PC pushes ONE display-only JSON snapshot to Firebase RTDB at
   `leetcode-guard/snapshot-e2e/status` (sealed, see **End-to-end
   encryption** below), using the shared credential in
   `~/.config/crdt-sync/` (see how other kuhy apps authenticate). The app only
   reads it. Nothing that decides, charges or credits may ever read the snapshot
   (same rule as `progress_cache.json`). No GitHub transport.
2. **Push cadence.** On every ledger change and from the one-minute harvester
   (`_harvest_run`). A push failure logs a warning and never affects the gate.
3. **Staleness.** App shows "as of HH:MM"; >10 min old shows a stale banner.
   Missing or unknown values render "unknown", NEVER `0`.
4. **Read-only app.** No unlock/credit/solve actions, ever. A tapped suggestion
   opens in the browser (desktop) or the in-app LeetCode view (phone).
5. **Projection without porting rules to Dart.** The exporter precomputes the
   projection for every day of the next 90 days plus each month-end for 12
   months. The date control picks among those keys. Rules stay in Python only.
6. **Desktop.** Flutter web served on localhost in a Chrome `--app` window per
   the `flutter-desktop-to-chrome` skill (no `linux/` target). tkinter
   `status_view.py` and its tk-only section modules are DELETED. Remove them
   from `TK_MODULES` in `leetcode_guard/tests/_tk_stub.py` in the same commit.
   During a lock, the lock surface is the only status view.
7. **Tray.** `--summary` / `--state` CLIs stay in Python. Tray click opens the
   new app.
8. **Location/stack.** `app/` in this repo, id `com.kuhy.leetcode_guard`,
   newest stable Flutter pinned in `.fvmrc`, exact-pinned deps (dependency
   freshness rule). Shared icon family (`app-icon` skill). UI from
   `unified-design-system` tokens.
9. **You check it.** You start the app on the phone and on the PC.
   Both show the same as `leetcode-guard --status`.
   With no network, the app says that its data is old.
   It never shows `0` then.
   The tests run all of `lib/`.

## Snapshot schema v1 (the contract both sides build against)

Built by `leetcode_guard/_snapshot*.py` (exporter landed 2026-10-23); the
example below is trimmed from a real read-back of the RTDB node.

**End-to-end encryption (2026-11-12).** `status`, `status_hash` and
`heartbeat` live under `leetcode-guard/snapshot-e2e/`, each sealed with
XChaCha20-Poly1305 under a key Argon2id-derived from the shared crdt-sync
passphrase (header `leetcode-guard/e2e`, shared with the phone's
`leetcode-guard/app_errors-e2e/<device>` reports). RTDB holds ciphertext only;
the paths below name the leaves relative to that prefix. A device without the
passphrase is *locked*: the PC skips the push, the phone shows a lock button
and reads nothing. The pre-E2E `leetcode-guard/{status,status_hash,heartbeat}`
nodes are no longer written and never deleted by code. The push state records
the node it was written to, so the first push after the move is a full one.
`leetcode-guard/coach` is NOT sealed: utils' leetcode_coach relay reads it too.
Code: `leetcode_guard/_e2e.py`, `app/lib/src/data/e2e_stores.dart`.

**Transport.** RTDB path `status` holds ONE JSON **string**
leaf (crdt_sync's text-leaf convention, PUT with `print=silent`, ~32 KB),
not an object tree: a tree would
silently drop every `null` and `[]`, i.e. exactly the "unknown" sections.
The app reads the node, opens the seal and `jsonDecode`s the text once. Auth: the shared
`~/.config/crdt-sync/` account; the existing root rule already grants this
uid read/write, so no rule change. A push runs after every `_harvest_run`
minute and on every write of the production ledger.

**Heartbeat (staleness, decision 3).** `heartbeat` is a JSON
string leaf holding the ISO time of the last successful push (~27 bytes,
written every minute with `print=silent`). The full `status` node is written
only when the snapshot's content -- everything except `generated_at` --
differs from the last successful write (SHA-256 kept in
`~/.local/share/leetcode_guard/snapshot_push_state.json`), so its
`generated_at` is "when the content last changed", NOT "how fresh it is".
The app's "as of HH:MM" and the >10 min stale banner read the
**heartbeat**. A failed snapshot write skips the heartbeat, so a fresh
heartbeat never sits over stale content. Cache `age_days` are rounded to one
decimal (what the window shows) so they do not change every minute; a
profile refetch (`fetched_at`, at most every 15 min) still counts as a
change. Upload drops from ~46 MB/day to roughly 3-4 MB/day.

**One PC sends the data.** The spare PC keeps its data at home. It sends data
when it runs the tutor. Its old data hid the right card counts.

**Status hash (phone polling).** `status_hash` is a JSON
string leaf holding the SHA-256 hex digest of the snapshot's content (the
same hash `_snapshot_dedup.content_hash` dedups on: everything except
`generated_at`, canonical JSON). It is written in the same push as every full
`status` write, *after* it: status, then status_hash, then heartbeat, and the
push is recorded locally only once the hash landed, so a failed hash write
re-sends both next minute. The phone polls `heartbeat` + `status_hash` (well
under 100 bytes) every minute, keeps the hash it last downloaded beside the
decoded status, and GETs the ~49 KB `status` only when the hash differs. It
must not try to recompute the hash in Dart (no canonical JSON there); it
only compares strings. A missing (`null`) `status_hash` means "download
`status`": the node first appears with the first content change after the
exporter that writes it is deployed.

**Local file (desktop, no Firebase).** Every push attempt, offline ones
included, first writes the full snapshot (same schema, `generated_at`
included) atomically to `~/.local/share/leetcode_guard/snapshot.json`
(`_snapshot_local`, via `_atomic_json.write_json`). The desktop app reads
that file; since it is rewritten every minute even when the content is
unchanged, its own `generated_at` is the desktop's "as of" and stale signal
(no heartbeat locally). Display-only: no deciding module may read it
(`test_push_trigger.py::test_no_deciding_module_names_the_local_snapshot_file`).

A `tutor` write also starts a push.
`leetcode-guard-snapshot.path` checks `review_due.json` and `module_state.json`.
A change to one of them runs `--push-snapshot` in about a second.
The desktop app reads `snapshot.json` each two seconds.
The phone reads the data once a minute.
`scripts/deploy.sh` checks the path unit too.

`DOCS-status-snapshot-example.json` shows the JSON shape.

Any section may be `null` = unknown (fetch failed / coach derivation raised);
the app renders "unknown" for a null section, never zeros. Inner nulls too:
`projected` (no solved counts yet), `streak_*`/`calendar` (calendar
unreadable), `acceptance_rate` (no submissions), `req_before_code` (no code
yet), `max_rung`/`req_check` (no such event yet). Field names mirror the
Python dataclasses (`StatusSnapshot`, `FullStatus`, `Projection`).

Deltas from the first draft of this block (exporter, 2026-10-23):

- `status.solves` and `status.days` are objects, not arrays: they carry what
  the tk sections render (today / last 7 days / total + recent list; charged
  days + start date + in force). Per-day `free|sick|owed` kinds were dropped
  -- deriving them outside `_debt` would be a second copy of the debt rules.
- `status.budgets.*` carry the full `BudgetStatus` plus its `summary` line.
- Added `status.explanation` ("why the lock did not trigger", rendered by
  Python), `earned_all_time`/`spent_all_time` (ledger totals, which differ
  from `credits`/`charged` when credits are refused), `debt.summary`,
  `pricing_note`, `integrity.{clock_trusted,total_entries,bootstrapped,ledger_path}`,
  `environment.{cookies_configured,sync_configured,timer,pool_cache,statement_cache}`.
- `progress` is per difficulty plus `solved_all`/`total_all`/`fetched_at`.
- 2026-11-22: `status.unit` = `_status_unit.unit_dict`, data only (keys and
  nulls: `DOCS-theory-first.md`, "The read-only surfaces"); never mints.
- `projected` is keyed by difficulty (Easy filled first, as the window does);
  each projection also has `first_day`. `projection_price` is the Tue-Thu
  price they were computed at. Keys: today + 89 days, plus the last day of
  this month and the 11 after it (99 keys when they overlap).
- `profile.fetched_at` added. The profile is refetched at most every 15 min
  (or at once when the credit count moves); a failed refresh serves the
  dated mirror, `null` only if no fetch ever succeeded. Calendar days are
  UTC (LeetCode's keys are UTC midnights); `streak_current` may end yesterday;
  `streak_longest` is over LeetCode's rolling year (matched its own `streak`
  field, 19, on 2026-10-23).
- **`coach` is a known state before the first session** (2026-10-23).
  A missing or empty sessions dir exports `problems: []`, `retests_due: []`,
  every cluster at `solved 0` / `total N` with its problem list, and `how_to`;
  the app shows "How to start" instead of "unknown". `coach: null` now means
  only that reading the logs raised (warning in the journal), and the app
  adds a line on why. `retests_due`, `clusters` and `how_to` are each `null`
  if their own derivation raised, independently.
- `coach.clusters.<name>` is the coach's own `progress.cluster_progress`
  (`total`, `started` = has a `code` event, `solved` = code + post-mortem,
  `next` = first problem not started) plus `order` and `problems`. The key is
  `solved`, not `done`: the first app draft read `done`, which no exporter
  ever wrote. `order` is the curriculum position, because the snapshot is
  serialised with sorted keys and the dict order does not survive. `problems`
  rows are `{slug, number, title, url}`; `title` comes from
  `leetcode_coach/clusters.json`.
- `next` ignores LeetCode's Accepted list (that needs the network, never in
  the per-minute push), while `leetcode --cluster` skips Accepted problems and
  serves a due re-test first, so it can serve a later problem than `next`.
  `how_to.next_note` says so on screen.
- `coach.how_to` is written once in `leetcode_coach/how_to.py`; DOCS-how-to.md
  quotes it and `test_how_to.py` fails if they differ. `first_command` is
  `leetcode --cluster <first cluster>`. `retests_due[].command` is
  `how_to.retest_command(slug)`, the same string `leetcode due` prints.
- `app/test/fixtures/snapshot_coach_empty.json` is the exporter's output for
  that state; `test_coach_empty.py` fails if the exporter drifts from it.
- 2026-11-23: `postmortems` = one row per tutor post-mortem unit, oldest
  first; `[]` = none yet, `null` = the read raised; capped at 32 KB by
  nulling the oldest units' `problems`/`cards` (`DOCS-postmortem.md`).
- 2026-11-28: `postmortem_progress` = the tutor's running (or last)
  post-mortem's state, stage, times and estimate; `null` = none or unreadable
  (`DOCS-postmortem.md`).
