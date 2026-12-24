# You leave the page, and the lock takes the screen (2026-12-24)

kuhy found a hole in the lock.
He pressed `Open` and then closed the LeetCode page.
The PC stayed free, and he just saw a small strip.
The lock did not make him solve a thing.

The cause was in `_study.py`: that mode had no end of its own.
On `2026-12-24` it ran from 11:00, and he had no LeetCode page up.

## The lock now ends this on its own

You keep the PC free while you use the LeetCode page.
If you leave it for too long, the full lock takes the screen.
It takes the same path as `Back to lock`.
That screen has the `Open` button, so one press gets you back to work.

| Rule | Value | Where |
|---|---|---|
| After Open, time for the browser to start | 20 s, ends when the exercise is first seen | `LAUNCH_S` |
| Time away, in total | 20 s | `AWAY_LIMIT_S` |
| Time away earned back | 1 s for every 4 s on the exercise | `REFILL` |
| Time away left right after the lock came back | 10 s | `StudyLeash.tick` |

A new press of `Open` does not give you more time.
If it did, you could press it all day and skip the work.

## The lock checks the front window

| Front window | Counts as |
|---|---|
| Title of a LeetCode page (`Print in Order - LeetCode`), plus at most the browser's own name | exercise |
| Title starts with `leetcode.com/` (the page still loads) | exercise |
| The tutor (class `tutor`) | exercise |
| `Two Sum - LeetCode - YouTube - Helium` | away |
| Another tab, a terminal, an empty workspace | away |
| The `leetcode` command or a Claude session in a terminal | away |

## Some things do not cost you time

| Case | Why |
|---|---|
| No python-xlib, an X error, or no window manager | "cannot check" is not "away"; the first two are logged once |
| Another lock (diet, workout) is on the screen | counting stops until it is gone |
| Claude, on the held exercise screen only (`DOCS-unclosable-screen.md`) | the page is next to it, and asking for help is fine |
| A frozen or sleeping PC | one tick counts 2 s at most |
| The demo | the leash never starts |

## The lock has a blind spot

It sees the front window, but it does not see your work.
You can leave the LeetCode page up and do no work.
The code in `_study_leash.py` does not change your score or your days.

When the lock comes back, it drops the mark from `DOCS-restart-study.md`.
If it kept the mark, `systemctl restart` would free the PC.
If you run `systemctl restart` in the free mode, you get your full time back.

## Tests prove the code

| File | What it does |
|---|---|
| `_focus_sight.py` | reads the front window once a second, in its own thread |
| the same thread | a slow X server cannot freeze the lock |
| `_study_leash.py` | counts, then calls `back_to_lock` |
| `leetcode_guard/tests/test_study_leash.py` | the rules above, with a fake X |
| `scripts/verify_study_leash.py` | asks a real i3 on a hidden screen |
| its three cases | exercise in front, another window in front, all closed |
