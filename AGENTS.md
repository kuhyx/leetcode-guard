# CLAUDE.md — leetcode-guard

Read this before changing anything; most of it is something that already went wrong once.

## The live guard is a built Dart copy

`scripts/build_dart.sh` builds `app/` into `~/.local/lib/leetcode-guard/<stamp>`; units, tray, evening chain and MCP
run its link `current`, never the checkout. `bin/leetcode-guard` is the one command; exit 75 inside it = open the window.
The Python package stays installed for `/usr/bin/python3` (**not** a venv): the coach and focus_project import it.
`~/.venvs/leetcode-guard-mcp` is only for the tests of the old Python MCP server.

## Never break these

**"Cannot check" is not "not solved".** An expired session and other failures answer **HTTP 200
with a null payload**, so `fetch_recent_ac` returns a three-valued `ProbeStatus`. A boolean gives a
lock that can never unlock and does not know it.

**Credits must verify; charges must not have to.** `_balance.py` is deliberately asymmetric: an
unverified credit is a bypass, a discarded unverified charge a refund. Read its docstring first.

**The MCP server is read-only.** No `grant_credit`/`mark_solved`/`unlock`, ever (`test_mcp.py`).

**Debt is derived, never stored.** An uncharged past day (not free/sick) is owed at its price; every
day costs one more until repaid (`_debt.py`). `rm ledger.json` *grows* it; back-filling
`charge:<past-date>` would unlock those dates. `DOCS-debt.md`.

**Credit weight is derived and signed (2026-11-02).** Easy 1 / Medium 2 / Hard 4 per accepted
submission, priced at read time from `difficulty.json`'s signed rows (`_difficulty.py`); ledger rows
stay `amount: 1`, never rewritten. A missing, edited or foreign row weighs 1 (never raises), logged
once per balance. The pool/statement caches are read unverified here (the pool is signed for the phase only, `DOCS-theory-first.md`) and only *write* rows; both harvesters price a
credit BEFORE `decide_today`. `--backfill-difficulty` is resumable.

**The progress mirror is display-only.** Nothing that decides, charges or credits may read
`progress_cache.json` (editing it would be a bypass). A failed fetch renders "unknown", never
`0 / 4055`: an unknown username gets a healthy total and `matchedUser: null` (`parse_progress`).

**The unsigned tutor files are display-only; the curriculum order decides (stage 4).** `_theory.py`
reads the tutor's `log.jsonl`/`cards.json`; anyone can edit them, so nothing that decides, charges
or credits may import it: `test_display_only_imports.py` bans it, transitively. The unit ORDER and
MAPPING (`curriculum.json`, `_curriculum.py`) feed the phase machine (`_phase.py`), whose other
inputs are signed: the guard ledger, the tutor's `ledger.json`/`module_state.json`. `DOCS-curriculum.md`.

**The attempt log and the flag are display-only.** Nothing that decides, charges or credits may
import `attempts.json` readers (`_attempt_*`, `_attempts`, `--flagged`, `get_flagged`):
`test_display_only_imports.py` bans it, transitively. `_attempt_line` is the only one `_harvest_run`
imports; flags are derived at read time, only `theory_at_solve` is stored. `DOCS-attempts.md`.
**So is the post-mortem view:** nothing that decides may import `_postmortem_view` (`DOCS-postmortem.md`).

**Review first is a view rule, never a decision.** A due tutor card of the SOLVE unit shows one
`↻ n` row in place of the SOLVE rows, from signed `review_due.json` (`DOCS-review-first.md`); cannot
check shows the SOLVE rows; deciders never import `_review_due` (a test bans it). **A cleared review
pays 1 credit** (`review-clear:<day>:<unit>`, parsed via `_review_due_rows`): `DOCS-review-clear.md`.

**Seeding is not optional.** Unseeded, the first run mints ~20 recent submissions as credits; fully
seeded, only a future solve satisfies the gate (2026-08-05). So the run that *creates* the ledger
returns without arming (`cmd_lock`).

**A gate deferral must never be ledger state.** Settling it wrote `charge:<today>`, so
`rm ledger.json` bought a day. Defer the *run*, leaving nothing
(`test_the_run_that_creates_the_ledger_does_not_arm`).

**The lock must always offer a way to do the thing it demands** (the 2026-08-05 rule; it outranks
lock strength). Never remove: an `Open` button per problem, the escape hatch from t=0, the
break-glass command on the surface.
`test_scenarios.py::test_a_freshly_seeded_lock_offers_a_way_out_at_t0` pins it.

**Study mode genuinely unlocks the machine, on purpose.** `_study.py` releases the X global grab so a
browser gets keystrokes (`DOCS-incident-2026-08-05.md`), until a solve lands, "Back to lock", or the exercise
is left for too long (`_study_leash.py`, `DOCS-study-leash.md`; "cannot check" never re-locks).
`verify_study_grab.py` proves the grab drops; a mock reports success either way. **A restart keeps study
mode** (`_study_restart.py`): a marker under `$XDG_RUNTIME_DIR`, never ledger state, set on entry, cleared
only by Back to lock, a landed solve or a tutor launcher that exits non-zero (`_launch_watch.py`; SIGTERM
keeps it), read by `_cli._run_lock` after `decide_today` and every deferral; a valid marker arms grab-free,
anything else means LOCKED. `verify_restart_study.py` proves it. No strip clock; its dots are display-only.
**Open can hold the screen** (`_hold.py` + Dart `app/lib/hold/`: page and Claude, `Ctrl+T` one extra tab, i3 shortcuts off); learn holds
the tutor until `_tutor_task.py` reads its unit as done ("cannot check" is not done). Off until
i3 has the mode `exercise`; any failure opens the plain browser. After a change run
`scripts/verify_lock_hold.py`, and `verify_search_tab.py` for the extra tab. `DOCS-unclosable-screen.md`.
**Dart decides** (`app/lib/guard/`, no Flutter in it; `DOCS-dart-port.md`: how to check). The Python only serves
the coach: change a rule in both, then run `scripts/dart_parity.py`. After a lock change: `scripts/verify_dart_lock.sh`.
**The phone holds only what kuhy opened** (`app/lib/src/hold/`): never before LeetCode's first known reply,
never without the 30 s press as a way out; a silent LeetCode lets go. `isLockTaskPermitted` false = not held, say so.

**The suggestion list repaints live, and scrolls.** Rows are reconfigured, never rebuilt; Open
buttons re-bound (`_view_update.py`). Scrolling and the nudge: `DOCS-scroll-and-nudge.md` first.

**Arming runs at login and on the timer; the X wait is unbounded.** The timer's `Persistent=true`
catch-up fires one second into a boot, before X exists, and systemd stamps the slot as done whether
or not a window followed (`DOCS-incident-2026-09-13.md`). So the unit is
`WantedBy=graphical-session.target` too, and `cmd_lock` waits on `gatelock.wait_for_x_server` (no
deadline) BEFORE the instance lock: a held lock stalls the harvest all night lockdown (2026-10-17,
`test_night_lockdown.py`). Every clear writes `charge:<today>`, so an extra run on a settled day
exits windowless. Never wait on the *network*: cable bypass.

**The morning session defers an arming run, never settles a day.** After the X wait, `_run_lock`
reads wake-alarm's signed `morning_session.json` (`_morning_session.py`); while its `exempt_until`
is ahead it prints `deferred:` and returns `EXIT_OK` with nothing written, so `decide()` stays pure
and a deleted file cannot mint an unlocked day. The 09:30/11:00 slots re-decide. Never re-derive the
cutoffs or fetch Firebase here: `wake-alarm/DOCS-morning-session-pc.md`.

**Never exit because another lock is running.** `_queue.wait_for_turn` waits windowless; standing
down would let "start the workout lock" skip the grind.

**The one-minute harvester (`_harvest_run`) is not a lock.** It only peeks at the instance lock
(holding it stands `cmd_lock` down), never writes while a lock is up, never seeds, settles only in a
run that minted a credit, and records credits on focus/sick days too (only charges and locks stand
down).

## Traps that have already cost time

**`questionList` caps a page at 100 rows** silently: `fetch_pool` advances `skip` by rows returned.

**`status`: `"ac"` solved, `"notac"` failed, `null` never tried** (2026-08-14) — but a dead session
is `null` everywhere too. `_live_solved` splits `checked` (envelope came back) from `recognised`
(non-null): only a missing envelope means "could not check". `--login` detects dead cookies. The
pool query is public, so filter on `status == "ac"` with no auth flag.

**Solved-state is checked live only for what is displayed.** A rate limit looks like an expired
session, so an exhaustive check manufactures the failure: rank, verify the top N, backfill.
`recentAcSubmissionList` is hard-capped at **20 rows**; never raise `RECENT_AC_LIMIT` (it mints).

**The demo deletes its ledger every run**: ledger-derived views are empty there. Screenshot the
demo after any suggestion-list change.

**With `overrideredirect=True` the root is a backdrop behind the surfaces:** a widget on it is
invisible. **`EscapeTracker.validate` rejects a blank `onset`**, so a form without it never submits.

**A `from scripts.x import y` breaks mypy, only in a cold run** ("Source file found twice"; a warm
`.mypy_cache` hides it). `scripts/` is not a package: duplicate the lines or import from
`leetcode_guard/`. Reproduce with `rm -rf .mypy_cache`.

**A changed extension service worker needs a new file name**: Chromium keeps the cached worker
across version bumps. `scripts/verify_heartbeat_upgrade.py` checks the upgrade.

**A swapped idle lock stalls Tk >1 s** (2026-11-22): the unit pins `MemorySwapMax=0`, deploy sets
it live; never `MemoryLow`/mlock (no-ops), Open's browser gets its own scope. `verify_stall_swap.py`.

**The Tk thread does no file I/O and little CPU in a poll tick** (c890f31a, recurred 2026-12-05/06:
CPU, then disk at 40 % io pressure). Parses and HMAC verdicts are memoised by content digest
(`_content_memo`, never mtime/size). All per-tick I/O (harvest, mint, decide, charge, phase and
due-card reads) runs in `_poll_worker.prepare` on a ledger `snapshot`; Tk appends rows and paints.
`save_ledger` on the `share`d file merges under one lock so neither side drops rows. A new per-tick
read goes in `_poll_worker`. `_stall_watchdog` journals the stack + `/proc/pressure` when >0.5 s
late. Check: `xvfb-run -a python3 scripts/verify_tk_wait_load.py --inject-io-delay 1.5` must list
no poll sites.
The VT re-assert (gatelock's recovery loop, every 30th tick) runs off the Tk thread too: a keymap load
makes kuhy's Xorg re-read the EDID (~1.9 s, the whole server waits), so `_vt_guard` reloads it only when
`setxkbmap -query` shows `srvrkeys:none` gone or an input device changed. Check:
`xvfb-run -a python3 scripts/verify_vt_reassert_stall.py` (unguarded ~1.9 s late, guarded ~0).
A freeze the host's memory causes is not filed (c890f31a, 2026-12-20: 9.8 s, host `full` 85 %).
`_host_stall` journals it when memory wait covers half of it: the larger of the lock's cgroup
`some` and the host's `full`. Nor is one while the PC switched virtual terminals (`_vt_switch`).
Check: `scripts/verify_host_stall.py` (the run line is in its doc).

**`# noqa` / `# type: ignore` are banned by a pygrep hook**, even in docstrings.

**`TK_MODULES` in `tests/_tk_stub.py` must list exactly the modules that `import tkinter as tk`**,
in the same commit. A missing one opens a real fullscreen window or hangs on a grab; a stale one
fails the whole suite at fixture time. Verify: `grep -l '^import tkinter as tk' leetcode_guard/*.py`.

**Shipped code reaches gatelock's privates from exactly one file.** `_recovery`, `_detector`,
`_surfaces` and `_vt_disabled` have no public equivalent, so every read inside `leetcode_guard/`
goes through `_gatelock_internals.py`.
`test_study.py::test_every_private_gatelock_read_goes_through_the_adapter` parses `_study.py`,
`_study_resume.py` and `_lock_study.py` as ASTs and fails if one reaches past it.

`scripts/` touch no private name either (since 2026-11-12, refactor over suppression): they use
`holds_grab()`, the adapter's `surface_map` and `LeetcodeGuard.build_model`. A new private reach is a
new public seam, not a suppression.

**`install.sh` would clobber the editable gatelock** (`pip install -e .` installs the pinned one
over `~/src/utils/gatelock`); `preserve_editable` puts it back; keep it.

**Ruff `--unsafe-fixes` deletes `print`s (T201) and still exits 0**: it gutted `cmd_probe`,
`status_cli.py`, `_cli.py`, `_login.py`. Add a `T201` per-file ignore with any new print-driven
module, and assert on stdout, not exit codes.

## Verifying

Tests and lint are necessary but not sufficient. The demo lock must be run on
`Xvfb :81 -screen 0 1600x1200x24` and **screenshotted** with
`scripts/screenshot_lock.sh [out.png]`. Never `pkill -f leetcode_guard` (it
matches the shell running it); the script kills by PID.

**One `import -window root` is not a screenshot**: before paint it is a blank charcoal backdrop.
The script keeps the largest of several samples; under 10 KB fails.

**Fixtures asserting LeetCode's behaviour need a live check** (a wrong belief once made a green suite
and a broken product). `scripts/verify_solved_semantics.py` (pre-push) asks the real endpoint and
**skips loudly at exit 0 on a dead cookie**. Fixtures of external semantics cite their measure date.

**The grab needs its own check**: a mocked Tk root hides a released grab (2026-08-05):

```bash
xvfb-run -a -s "-screen 0 1600x1200x24" python3 -m scripts.verify_study_grab
```

It runs pre-push; the grab must *still* be released after a recovery tick. Review first:
`scripts/verify_review_first.py`.

Developer verification windows never go on kuhy's live display: never open
windows, send input or play sound on :0 unless he explicitly allows it for that
task; use `xvfb-run -a` or headless CDP. Product UI is different: the study
strip belongs on the primary output, because that is where the user is looking.

## Conventions

100% branch coverage, `ruff select = ["ALL"]`, `mypy
strict`, `pylint enable = "all"`. Every `except` must re-raise or log at
warning or above. Commit to `main`; never create a feature branch — these repos
deploy from the working tree.

## Commands

- run: `dart run app/bin/leetcode_guard_web.dart leetcode_guard/curriculum.json`
- deploy: `scripts/deploy.sh`
- test: `python3 -m pytest -n auto -q --dist worksteal`
- nightly: `scripts/nightly.sh`
- test-changed: `scripts/test_changed.sh`
- lint: n/a: dropped (kuhy, 2026-11-27)
- coverage: n/a: dropped (kuhy, 2026-11-27)
- coverage-gaps: n/a: dropped (kuhy, 2026-11-27)
