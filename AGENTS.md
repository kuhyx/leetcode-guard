# CLAUDE.md — leetcode-guard

Read this before changing anything; most of it is something that already went wrong once.

## The live guard is a built Dart copy

`scripts/build_dart.sh` builds `app/` into `~/.local/lib/leetcode-guard/<stamp>`; units, tray, evening chain and MCP
run its link `current`, never the checkout. `bin/leetcode-guard` is the one command; exit 75 inside it = open the window.
All rules are in `app/lib/guard/` (no Flutter in it), the window in `app/lib/lock/`, the coach in `app/lib/guard/coach/`.
Python is left only in `scripts/arbiter_peer.py` (the peer of `lock_turn_test.dart`) and `scripts/hold_desk.py` (tutor's
`e2e_gate_hold.py` imports it). The browser checks are in `app/tool/`. `leetcode_guard/` holds just the two
data files that other programs read by path; older notes and commits name Python files that are gone.

## Never break these

**"Cannot check" is not "not solved".** An expired session and other failures answer **HTTP 200
with a null payload**, so `fetchRecentAc` returns a three-valued `ProbeStatus`. A boolean gives a
lock that can never unlock and does not know it.

**Credits must verify; charges must not have to.** `balance.dart` is deliberately asymmetric: an
unverified credit is a bypass, a discarded unverified charge a refund. Read its head comment first.

**The MCP server is read-only.** No `grant_credit`/`mark_solved`/`unlock`, ever (`mcp_server_test.dart`).

**Debt is derived, never stored.** An uncharged past day (not free/sick) is owed at its price; every
day costs one more until repaid (`debt.dart`). `rm ledger.json` *grows* it; back-filling
`charge:<past-date>` would unlock those dates. `DOCS-debt.md`.

**Credit weight is derived and signed (2026-11-02).** Easy 1 / Medium 2 / Hard 4 per accepted
submission, priced at read time from `difficulty.json`'s signed rows (`difficulty.dart`); ledger rows
stay `amount: 1`, never rewritten. A missing, edited or foreign row weighs 1 (never raises), logged
once per balance. The pool/statement caches are read unverified here (the pool is signed for the phase only, `DOCS-theory-first.md`) and only *write* rows; both harvesters price a
credit BEFORE `decideToday`. `--backfill-difficulty` is resumable.

**The progress mirror is display-only.** Nothing that decides, charges or credits may read
`progress_cache.json` (editing it would be a bypass). A failed fetch renders "unknown", never
`0 / 4055`: an unknown username gets a healthy total and `matchedUser: null` (`progress.dart`).

**The unsigned tutor files are display-only; the curriculum order decides (stage 4).** `theory.dart`
reads the tutor's `log.jsonl`/`cards.json`; anyone can edit them, so nothing that decides, charges
or credits may import it: `display_only_test.dart` bans it, transitively. The unit ORDER and
MAPPING (`curriculum.json`, `curriculum.dart`) feed the phase machine (`phase.dart`), whose other
inputs are signed: the guard ledger, the tutor's `ledger.json`/`module_state.json`. `DOCS-curriculum.md`.

**The attempt log and the flag are display-only.** Nothing that decides, charges or credits may
import the readers of `attempts.json` (`attempt_*.dart`, `solve_times.dart`, `solve_report.dart`, `--flagged`,
`get_flagged`): `display_only_test.dart` bans it, transitively. `attempt_line.dart` is the only one `harvest_run.dart`
imports; flags are derived at read time, only the theory state at the solve is stored. `DOCS-attempts.md`.
**So is the post-mortem view:** nothing that decides may import `postmortem_view.dart` (`DOCS-postmortem.md`).

**The solve steps are display-only.** The due solve shows as ticked steps of at most 15 minutes
(`maxStepMinutes`, `solve_steps.dart`; a test holds every step under it). A tick pays and unlocks nothing:
`display_only_test.dart` bans the step files. The PC (`solve_steps.json`) and the phone each keep their own.

**Review first is a view rule, never a decision.** A due tutor card of the SOLVE unit shows one
`↻ n` row in place of the SOLVE rows, from signed `review_due.json` (`DOCS-review-first.md`); cannot
check shows the SOLVE rows; no charge or lock depends on it. **A cleared review
pays 1 credit** (`review-clear:<day>:<unit>`, read in `review_due.dart`): `DOCS-review-clear.md`.

**Seeding is not optional.** Unseeded, the first run mints ~20 recent submissions as credits; fully
seeded, only a future solve satisfies the gate (2026-08-05). So the run that *creates* the ledger
returns without arming (`lock_run.dart`).

**A gate deferral must never be ledger state.** Settling it wrote `charge:<today>`, so
`rm ledger.json` bought a day. Defer the *run*, leaving nothing.

**The lock must always offer a way to do the thing it demands** (the 2026-08-05 rule; it outranks
lock strength). Never remove: an `Open` button per problem, the escape hatch from t=0, the
break-glass command on the surface.
`lock_app_test.dart` pins it ("the way out is there before anything else").

**Study mode genuinely unlocks the machine, on purpose.** `lock_study.dart` releases the X global grab so a
browser gets keystrokes (`DOCS-incident-2026-08-05.md`), until a solve lands, "Back to lock", or the exercise
is left for too long (`study_leash.dart`, `DOCS-study-leash.md`; "cannot check" never re-locks).
`verify_dart_lock.sh` proves the grab drops; a mock reports success either way. **A restart keeps study
mode** (`study_restart.dart`): a marker under `$XDG_RUNTIME_DIR`, never ledger state, set on entry, cleared
only by Back to lock, a landed solve or a tutor launcher that exits non-zero (`launch_watch.dart`; SIGTERM
keeps it), read by `lock_run.dart` after `decideToday` and every deferral; a valid marker arms grab-free,
anything else means LOCKED. `verify_dart_lock.sh` proves it. No strip clock; its dots are display-only.
**Open can hold the screen** (`screen_hold.dart` + `app/lib/hold/`: page and Claude, `Ctrl+T` one extra tab, i3 shortcuts off); learn holds
the tutor until `tutor_task.dart` reads its unit as done ("cannot check" is not done). Off until
i3 has the mode `exercise`; any failure opens the plain browser. After a change run
`app/tool/verify_exercise_hold.dart`, and `verify_search_tab.dart` for the extra tab. `DOCS-unclosable-screen.md`.
After a lock change: `scripts/verify_dart_lock.sh`.
**The phone is never held or locked** (kuhy, 2026-12-26): no lock task, only the PC locks. Its lock block is
the PC's own `lock/lock_card.dart` over `status.lock.view` (`view_wire.dart`): change the screen there, never in a
phone copy. `guard/view_data.dart` stays free of `dart:ffi` (web build). `app/lib/src/hold/` only marks a solve.

**The suggestion list repaints live, and scrolls.** Scrolling and the nudge: `DOCS-scroll-and-nudge.md` first.

**Arming runs at login and on the timer; the X wait is unbounded.** The timer's `Persistent=true`
catch-up fires one second into a boot, before X exists, and systemd stamps the slot as done whether
or not a window followed (`DOCS-incident-2026-09-13.md`). So the unit is
`WantedBy=graphical-session.target` too, and the lock run waits for the X server (`before_window.dart`, no
deadline) BEFORE the instance lock: a held lock stalls the harvest all night lockdown (2026-10-17). Every clear writes `charge:<today>`, so an extra run on a settled day
exits windowless. Never wait on the *network*: cable bypass.

**The morning session defers an arming run, never settles a day.** After the X wait, the run
reads wake-alarm's signed `morning_session.json` (`deferral.dart`); while its `exempt_until`
is ahead it prints `deferred:` and ends with 0 and nothing written, so `decide` stays pure
and a deleted file cannot mint an unlocked day. The 09:30/11:00 slots re-decide. Never re-derive the
cutoffs or fetch Firebase here: `wake-alarm/DOCS-morning-session-pc.md`.

**Never exit because another lock is running.** `lock_turn.dart` waits windowless; standing
down would let "start the workout lock" skip the grind.

**The one-minute harvester (`harvest_run.dart`) is not a lock.** It only peeks at the instance lock
(holding it stands the lock down), never writes while a lock is up, never seeds, settles only in a
run that minted a credit, and records credits on focus/sick days too (only charges and locks stand
down).

## Traps that have already cost time

**`questionList` caps a page at 100 rows** silently: `pool_fetch.dart` advances `skip` by rows returned.

**`status`: `"ac"` solved, `"notac"` failed, `null` never tried** (2026-08-14) — but a dead session
is `null` everywhere too. `live_solved.dart` splits `checked` (envelope came back) from `recognised`
(non-null): only a missing envelope means "could not check". `--login` detects dead cookies. The
pool query is public, so filter on `status == "ac"` with no auth flag.

**Solved-state is checked live only for what is displayed.** A rate limit looks like an expired
session, so an exhaustive check manufactures the failure: rank, verify the top N, backfill.
`recentAcSubmissionList` is hard-capped at **20 rows**; never raise the limit in `queries.dart` (it mints).

**A changed extension service worker needs a new file name**: Chromium keeps the cached worker
across version bumps. `app/tool/verify_extension.dart upgrade` checks it.

**A swapped idle lock stalls its window >1 s** (2026-11-22): the unit pins `MemorySwapMax=0`, deploy sets
it live; never `MemoryLow`/mlock (no-ops), Open's browser gets its own scope.

**The rules and the window share one thread, so a poll must stay cheap** (c890f31a, recurred 2026-12-05/06:
CPU, then disk at 40 % io pressure). Parses and HMAC verdicts are memoised by content digest
(`content_memo.dart`, never mtime/size). `stall_watch.dart` journals a beat >0.5 s late with `/proc/pressure`;
over 1 s that the service's own pressure does not explain it also files `perf.slow` on `lock.frame`.
A keymap load makes kuhy's Xorg re-read the EDID (~1.9 s, the whole server waits), so `vt_switch.dart` reloads
it only when `setxkbmap -query` shows `srvrkeys:none` gone or an input device changed.

**`# noqa` / `# type: ignore` are banned by a pygrep hook**, even in docstrings.

## Verifying

Tests and lint are necessary but not sufficient: a mock hides a released grab (2026-08-05). After a change of
the lock run `scripts/verify_dart_lock.sh`: a real lock on its own Xvfb, held, freed for study, and freed again
after a restart. Never `pkill -f leetcode_guard`: it matches the shell running it, and a real lock.
After a change of the runner (`app/linux/runner/`) or of Flutter: `scripts/verify_dark_monitors.sh` (15 s, in a headless
gamescope): no frame may wait for a sleeping monitor (`perf.slow lock.frame`). `--old` shows the fault. A lock that
draws without waiting (`vblank_mode=0`) must be redirected by Composite (`no_wait.h`): a flip of it hung nouveau
(Xid 56, 2027-01-01) and the session was lost. `verify_dart_lock.sh` checks that X may not flip it.

**Fixtures asserting LeetCode's behaviour need a live check** (a wrong belief once made a green suite
and a broken product). `scripts/leetcode_shapes.sh` asks the real LeetCode and
**skips loudly at exit 0 on a dead cookie**. Fixtures of external semantics cite their measure date.

Developer verification windows never go on kuhy's live display: never open
windows, send input or play sound on :0 unless he explicitly allows it for that
task; use `xvfb-run -a` or headless CDP. Product UI is different: the study
strip belongs on the primary output, because that is where the user is looking.

## Conventions

100% line coverage of `app/lib/guard` (`app/tool/check_coverage.dart`), `dart analyze` clean, `ruff select = ["ALL"]`
for the Python that is left. A caught error is logged or thrown on. Commit to `main`; never create a feature branch — these repos
deploy from the working tree.

## Commands

- run: `dart run app/bin/leetcode_guard_web.dart leetcode_guard/curriculum.json`
- deploy: `scripts/release.sh` (PC via `scripts/deploy.sh`, then the phone app through the app store)
- test: `cd app && flutter test`
- nightly: `scripts/nightly.sh`
- test-changed: `scripts/test_changed.sh`
- lint: n/a: dropped (kuhy, 2026-11-27)
- coverage: `cd app && flutter test --coverage`
- coverage-gaps: `coverage-gaps app/coverage/lcov.info`
