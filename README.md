# `leetcode-guard` locks the PC until you solve a LeetCode task

`leetcode-guard` joins three more tools of its kind: `screen-locker`, `diet-guard`, and `wake-alarm`.
All four draw the lock `window` with the same shared code, [`gatelock`](https://github.com/kuhyx/utils/tree/main/gatelock).

## The ledger sets your score

The tool works out your score from the ledger each time.
It never stores a count.
Only a solve that LeetCode marks as passed earns points.

- A passed `Easy` task gives you **1 point**.
- A passed `Medium` task gives you **2 points**.
- A passed `Hard` task gives you **4 points**.
- `Tue`, `Wed`, and `Thu` each cost **1 point**.
- `Mon`, `Fri`, `Sat`, and `Sun` each cost **2 points**.
- Those four days always cost twice the base.
- You **owe** the price of each day that the gate did not charge.
- That sum makes up the debt.
- While you owe debt, each day costs **1 more point**.
- That point pays back 1 point of the debt.
- The score holds `sum(credits) - sum(charges)`, and the tool counts it each time.

The weights count for **each** past solve too (kuhy set this on 2026-11-02).
The signed rows in the ledger still say `amount: 1`.
The tool works out the weight from the task's grade each time.
It works out the score and the debt the same way.
`difficulty.json` holds the grade of each task, in signed rows.
The tool fills them from the pool `cache` or one LeetCode call per task.
`--backfill-difficulty` runs that fill, and it can pick up where it stopped.
The tool rates a task as `Easy` when it has no row to trust.
It logs that task once per run.
LeetCode gives back `question: null` for a task that it dropped.
The tool asks LeetCode about such a task once per `24 h`.
`difficulty_unresolved.json` holds those times.
It has no sign and holds just the times of the next ask.
`--status` shows the split: `priced     Easy x1: .., Medium x2: .., Hard x4: ..`.

Your points have no cap.
Each point can pay the price of any day.
Each day keeps the price of its time span.

- Up to 2026-09-20, the gate took 1 point for each work day.
- In that span, it took 2 points for `Sat` and `Sun`.
- Up to 2026-10-06, the gate took 1 point for `Tue` to `Thu` and 2 for the rest.
- **From 2026-10-07, the gate takes 2 points for `Tue` to `Thu`.**
- **It takes 3 points for `Mon` and `Fri`, and 4 for `Sat` and `Sun`.**

The tool ties each point to the **`id` that LeetCode gives the solve**.
It does not tie points to a span of time.
That choice brings two good traits.

- A task that you solved *before* the lock showed up still earns its points.
- The tool checks each 30 seconds, and a check that runs twice adds no points.

**The gate takes a day's price on use, and you owe the rest.**
The gate writes a charge just for a day that it closed.
It writes no late charge for the days when the PC was off.
But from 2026-08-04, you *owe* the price of each past day with no charge.
That rule skips the free days and the sick days that you set up.
With debt, the gate adds a point to `Mon`, `Fri`, `Sat`, and `Sun`.
So it turns a price of 3 to 4, and a price of 4 to 5.
The gate never adds that point to `Tue`, `Wed`, or `Thu`.
The tool works out the debt from the dates and the ledger each time.
It never stores the debt.
A wipe of the ledger makes the debt grow.
You set free days with `freedays mark` before they come.
`sickdays add` sets a **sick day** for this day or a later date.
Sick days have their own pool.
A sick day stands the gate down, and it adds nothing to the debt.
But a sick day can keep `leetcode`, and then the gate stays up.

## Each passed solve earns points

**Any** passed solve earns points, on **any** task, in **any** code tongue.
Tasks for paid users earn points too.
The grade of each task sets its weight, as the list above shows.
The list on the lock just gives you hints.
It lists each free task, and it puts the least hard tasks first.
Then it sorts them by pass rate, from high to low.
A hard task or a task off the list still earns points.

The tool builds the list from the `public` LeetCode `API`.
You need no sign in for that list.
The tool keeps the list in a `cache` for 7 days.
So the lock still shows the list with the `network` down.

## You can add an optional sign in

```bash
python3 -m leetcode_guard --login
```

The tool asks for two values, and you paste them in.
You get them from a `browser` that has signed in to `leetcode.com`.
You find them in DevTools, at `Application → Cookies → https://leetcode.com`.
You need the rows `LEETCODE_SESSION` and `csrftoken`.
The tool reads them from `stdin`, not from the `command` line.
So the shell's list of past lines never shows the `session` key.
The `ps` tool never prints it.
The tool writes the file with mode `0600`.

**The tool writes no file until LeetCode says that the cookies work.**
The tool never writes a pair that LeetCode turns down to the disk.
So a wrong key that you type cannot break a `session` that still works.
It writes `~/.config/leetcode_guard/cookies.json`, and that file holds just this:

```json
{"LEETCODE_SESSION": "...", "csrftoken": "..."}
```

LeetCode ends each `session` in about two weeks.
The tool has no way to make it fresh.
So you must run this step again.
You need not keep track of that.
The lock tells you on screen when it could not check.
It does not claim that it struck out the solved tasks.

A sign in does **exactly** one thing.
It lets the tool hide more solved tasks from the list.
The tool never checks the sign in to spot a solve.
So a dead `session` can only make the list worse.
A dead `session` can never keep the lock up.

The lock does not need the sign in.
Before each run, the lock asks LeetCode straight out about its next tasks.
It drops each task that comes back as solved.
It fills the gaps with the next tasks in line.
A dead `session`, a rate cap, or a lost `network` can block that check.
In that case, it reads the `local` list of solves from this `device` instead.
It tells you so on the screen.
It does not treat "cannot check" as "not solved".

`scripts/setup_cookies.py` still does the job, with the same `stdin` and `0600` steps.
But it writes the file first.
Then it asks you to check the keys.
So you should pick `--login`.

## The gate sorts a lost link into three kinds

The gate tells three kinds of fault from each other.
Some kinds need the lock to lift, and some need it to stay shut.

- **LeetCode has a fault, but your link to the web still works.**
  - The gate lifts the lock on its own, and it tells you why.
  - It writes an `ERROR` line to the log.
  - You did not cause the fault, and you need not fix it.
- **Your PC has no link to the web.**
  - The lock keeps you out.
  - After about 5 minutes, it shows a **form** that you must fill in.
  - That form asks what went wrong with the `network`.
  - Your note in the form frees the day.
  - The form does not spend a use of the way out.
  - So a week of bad web links cannot drain the way out.
  - The way out serves the days when you could not face the work.
  - Each new case makes the wait twice as long, up to 30 minutes.
- **All else works, but the PC cannot reach `leetcode.com`.**
  - The gate treats this case like the one just above.
  - That shuts the one-line `/etc/hosts` way past the lock.

That last case stops the cheap `local` blocks.
A line in `/etc/hosts` or a rule in `Pi-hole` makes such a block.
It stops each trick that points the name at `loopback` or a `private` IP.

**This check has a hole.**
The gate cannot tell a block at your router from a real LeetCode fault.
Some shared web links show a sign in page first.
Such a page may have a `public` IP.
Then the gate cannot tell it from a fault.
Both of these make the gate free the day.
The gate logs each call in loud terms.
This makes that trick cost more, but it does not block it.

## The way out has strict caps

The way out has no link to the `network` form.
It has real caps: 1 use per 7 days, 3 per 30, and 10 per 90.
Each use needs a note of 120 marks of text on why you need it.
It shows your last ten notes back to you.
Each use of late makes the wait twice as long.
The gate shows it after ten minutes of a plain lock.
If the gate has gone blind, it shows it after three minutes.

A use still writes a charge at full cost.
So the charge can push your score into the red, and the red stays.
Your use of the way out does not make the day free.
But the gate gives that day the *closed* mark.
So you do not owe that day as debt.
That day also pays back none of the debt that you already owe.

## The tool lets the other locks go first

`DOCS-lock-order.md` sets the rank of each lock.

- `wake_alarm` has rank 300, and `screen_locker` has rank 200.
- `book_guard` has 175, `tutor_gate` has 150, and `diet_guard` has 130.
- `focus_guard` has 128, and **`leetcode_guard` takes the last rank, 125**.

While the gym lock is up, this lock shows **no `window` at all**.
It lets the gym lock end first.
Then it arms and takes its turn.
It never exits just because some other lock runs.
A start of the gym lock gives you no way to skip the grind.

## A solve buys game time and a late shut down

On a day with a passed solve, two tools give you a prize.
`screen-locker` moves the night shut down **`+1h`** later.
`steam-backlog-enforcer` adds **`+1h`** of game time.
Both tools read `ledger.json`, and both fail closed.
`leetcode-guard` writes no prize for them.
[`DOCS-solved-today-consumers.md`](./DOCS-solved-today-consumers.md) has the full facts.
It also names the end point.
It tells you that the data can be old.

## One script sets up the tool

```bash
./install.sh                 # it runs with the host python, and it sets up user timers
                             # one timer runs the lock, and one runs the `harvest` job each minute
                             # it adds a state API on `loopback` (`-web.service`)
bash scripts/setup_mcp.sh    # optional: it adds the read-only MCP server
```

`WantedBy=graphical-session.target` arms the gate when you sign in.
The config of `i3` also runs `systemctl --user start` in plain terms.
It needs that call, because `i3` does not always reach that state.
A run at **09:00** and **13:00** also arms the gate, for a PC that stays on.
You pay nothing for each run past the first.
On a day that the gate already closed, a new run draws no points.
That run takes mere `ms` and then exits.
The `--production` run needs an `X` `server` before its first `network` call.
It holds the call for as long as that takes.
At boot, a catch up run can beat `X` to the start.

**The gate does not take hold until 2026-08-04.**
The `GATE_START_DATE` line in `_constants.py` sets that date.
Until then, each timed run skips the `network` call and exits at once.
`systemd` has no `not before date X` rule for `OnCalendar`.
So the gate's choice holds the start date.
There, `--status` and `MCP` can see it.
`--production` checks that date.
The demo skips it, so it can always show the lock.

## A tray icon shows the state

A tray icon in the `i3` bar shows the state.
It has the same role as the `workout-status` icon of `screen-locker`.

- **Your left click starts the state app** in `app/`, through `app/tool/leetcode_guard_app.sh`.
- If the disk lacks that script, the click logs a warn line.
- Then it shows the `--summary` line as a `desktop` note.
- The icon shows a red, `amber`, or green **speech cloud**.
- We chose that shape so that it does not match the shields of `screen-locker`.
- In one tray at `24px`, you cannot tell two shields from each other.
- The hint text gives a one-line sum.
- The tool makes it new each `60s`.
- A right click gives `Refresh` and `Quit tray icon`.

The state app took the place of the `tkinter` `window`.
We built it in `Flutter`.
The phone runs it, and a Chrome `--app` `window` runs it on the `desktop`.
The app reads a still view of the state, for show only.
The `exporter` puts out that view each `minute`.
On the phone, the app reads it from `Firebase` RTDB at `leetcode-guard/snapshot-e2e/`.
There it reads `status`, `status_hash`, and `heartbeat`, all sealed end to end.
On the `desktop`, it reads `~/.local/share/leetcode_guard/snapshot.json`.
`DOCS-status-snapshot.md` has the shape of the data.
The gate reads none of them.

The shell shows the same plan `table` too.
This line prints it: `leetcode-guard --status --by 31.07.2027 --price 1 --goal Easy=837`.

```bash
leetcode-guard-status --summary    # it prints one line for the tray hint, and it runs by default
leetcode-guard-status --state      # it prints the shade of the tray icon: `ok`, `warn`, or `lock`
```

## These commands drive the tool

```bash
python3 -m leetcode_guard              # it shows a demo lock, safe with a local grab and a close button
python3 -m leetcode_guard --production # it runs the real lock
python3 -m leetcode_guard --production --evening  # it runs a step of the night chain (`_evening.py`)
                                                  # it gives back 0 when paid, 10 at the night's end, 3 with no `X`
python3 -m leetcode_guard --check      # it shows the whole choice for this day, and it writes nothing
python3 -m leetcode_guard --status     # it reads your place in the ledger from disk, with no network
python3 -m leetcode_guard --status --by 31.12.2026  # it adds the solve counts and a plan
python3 -m leetcode_guard --status --by 31.07.2027 --price 1 --goal Easy=837  # it shows which price lands the goal
python3 -m leetcode_guard --probe      # it shows live API data
python3 -m leetcode_guard --login      # it stores the cookies, but only if they pass a check
python3 -m leetcode_guard --sync       # it does a push and a join of the ledger through `crdt_sync`
python3 -m leetcode_guard --backfill-difficulty [--max-fetch 25]  # it sets the price of each solved task
python3 -m leetcode_guard --flagged [--json]  # it lists long solves of taught `theory`, so you can check them
                                              # `MCP` gives the same list through `get_flagged`
```

You should try `--check` first.
It does all that an armed gate does, but it saves nothing.
So it shows you, with no risk, if the gate would lock you out.

The tool sends `errors` to the `app-errors` queue of the board with no noise.
It also sends each freeze of the lock `window` that lasts more than `1 s`.
`leetcode_guard/_errors.py` holds that code.
The `kuhyx/utils` repo has the full facts in `DOCS-app-errors.md`.

## A key puts a seal on the ledger

An HMAC key puts a seal on the ledger.
Each point must pass the seal check, but a charge need not.
`DOCS-integrity.md` has the full facts.

## These steps test the code

```bash
python3 -m pytest              # it runs 1765 tests and needs 100% branch coverage
pre-commit run --all-files     # it runs `ruff ALL`, strict `mypy`, all of `pylint`, and `bandit`
```

The repo bans `# noqa` and `# type: ignore` in all files.
Each file has a cap of 250 lines.
Each `except` that drops an `error` must write the cause to the log.
