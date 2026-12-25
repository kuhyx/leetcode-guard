# Can i3 hold a screen that you can not close? (2026-12-24)

This doc names the old Python files.
The file `app/lib/guard/name.dart` now does the job of `_name.py`.

Yes. The first test ran on a hidden screen (Xvfb, i3 4.25.1).
Now the lock can use it: LeetCode on the left, Claude on the right.
**It is off** until the i3 config has the mode from `app/tool/i3-exercise.conf`.
Without that mode, `Open` works as before.
The lock of today grabs the keyboard, so you can not type in a browser.
This way needs no grab.

## The parts that make it hold

1. The i3 config has a mode, `mode "exercise" { ... }`, with only `nop` keys in it.
   While it is on, no normal i3 shortcut works.
2. The two windows sit in one container, and that container is fullscreen.
3. A guard listens to i3 events and puts things back.

## The traps

`i3-msg` can say `success` and do nothing. So you must read the state again each time.

| Trap | What to do |
|---|---|
| A mode with no keys in it does not turn on | Put at least one `nop` key in it; check `get_binding_state` |
| A workspace can not be fullscreen | `focus parent; splitv` first, then make the new container fullscreen; check `fullscreen_mode` in the tree |
| A new window opens inside the screen and takes the keyboard | The guard moves it to a workspace out of sight on the `new` event |
| `i3-msg reload` turns the mode off | The guard turns it on again on the `reload` event |
| No window can go into a workspace if a fullscreen window has the focus | End the fullscreen first, then move the window |
| Fullscreen gets turned off by a command | The guard turns it on again on the `fullscreen_mode` event |
| Ctrl+W, Ctrl+Q, Ctrl+T, Ctrl+N, F11 are keys of the browser | Add them to the mode as `nop` |

## What the test showed

| Check | Result |
|---|---|
| You can type in both windows | yes |
| Workspace, terminal and close shortcuts | dead |
| Real Helium: Ctrl+W, Ctrl+Q, Ctrl+T, Ctrl+N, Ctrl+Shift+N, Alt+F4, F11 | no effect; with the mode off, Ctrl+W closed it |
| A new window with the guard on | out of sight, and the page kept the keyboard |
| Reload, or fullscreen turned off | back within 1 s |
| The page process is killed | the screen stays, but the page is gone |

## How the lock uses it

| Step | Where |
|---|---|
| `Open` asks if i3 has the mode; if not, the plain browser opens | `ScreenHold.ready` in `_hold.py` |
| The Dart program opens the page and Claude, and holds them | `app/bin/exercise_hold.dart` |
| `Back to lock`, a solve or a restart of the lock ends the hold | `release_screen` |
| The hold dies: the plain browser opens, and the lock does not try the hold again | `enter_held` in `_lock_open.py` |
| The lock dies: its pipe closes, and the hold gives the PC back | stdin of the Dart program |

The learn button and the row with due cards hold the tutor in the same way, without Claude:

| Step | Where |
|---|---|
| The tutor alone is in fullscreen; a tutor window that is already open is used | `exercise_hold --tutor` |
| All cards of the unit are done, or no card is due: the lock comes back by itself | `_tutor_task.py`, on each poll |
| The lock can not read the tutor's files: the tutor stays, and `Back to lock` works | `task_done` |
| The chat that adds cards has no end: only `Back to lock` ends it | `tutor_task` |

The tutor has its own lock (`gate_hold.py` in that repo). That lock starts this program too:

- The lock starts it as `exercise_hold --tutor /`.
- The program takes the tutor window you have. It starts a new one only if you have none.

- If you close the page (a middle click on its tab does that), the hold opens it again.
- Claude runs in a sandbox: it can not reach i3, systemd, the display or other processes.
- `Ctrl+Alt+F2` does nothing while the screen is held.
- The page opens in the browser you use every day, so you are logged in.
- The way out if both programs are dead: `Super+Ctrl+Shift+Escape`.
- The hold asks the i3 of its own display. So a test on a hidden screen never holds the real one.

## You can have one more tab

You can look things up in a second tab. It takes the place of LeetCode.

- The keys `Ctrl+T` show it. The `⇄` button on the strip does the same.
- You press the keys again to see LeetCode.
- You close the second tab, and LeetCode comes back too.
- You can take your time there. The lock counts it as time on the page.
- The tutor does not have a second tab.

The tab shows only the sites in `kSearchSites` (`app/lib/src/search_sites.dart`).
You can search the web there, and you can read about code.
It does not show LeetCode, so you can not see how others did it.

| Part | How it works |
|---|---|
| It is a Chromium with its own profile | Your own browser gets no new rules. The tab does not know your passwords |
| A browser policy blocks each address that is not on the list | The sandbox puts the policy in place; without it Chromium does not start |
| A small extension keeps it at one tab | A link that wants a new tab opens in the same tab |

## The phone app can hold the screen too

You start a LeetCode task in the phone app. Only then can the app hold the phone.

- The app asks LeetCode what you solved. Only then does it hold the phone.
- The home button and the list of apps do nothing while it holds.
- You solve a task, and the phone is free. A green check shows it.
- You press the lock for 30 seconds if you want to leave.
  Android can turn off all things that move. The app still waits the full 30 seconds.
- The search and the coach have a button each. You close them, and you see LeetCode again.

| What happens | What the app does |
|---|---|
| You are not logged in to LeetCode | It does not hold the phone |
| LeetCode says nothing for 5 minutes | It lets go of the phone |
| Android does not let the app hold | The app shows a lock that is not shut |
| The app dies | The phone is free when the app starts again |

The app `focus-owner` says which apps may hold the phone (`lock_task_packages`).
The app can not hold the phone without that list. The list has the phone calls and the clock too.

Android hides each note while an app holds the phone.
A call or the clock rang, and you saw no button for it. Now each one shows its own screen:

- The app `com.kuhy.phone` shows you the call at once.
- The app hears the clock ring, and it brings the clock up. Then you can stop the sound.
  The app does this too if the clock rang before the hold.
- The app knows only the clock `com.kuhy.clock`. You can not stop any other clock.

You must not use `LOCK_TASK_FEATURE_NOTIFICATIONS` for this. Android wants the home button with it.
We ran a test on Android 16. The home button then took us out of the task.

## Limits

- After a restart of the lock, study mode goes on without the hold. The time away still counts (`DOCS-study-leash.md`).
- Fullscreen covers one monitor only. This PC has one now.
- The strip lies over the top of the Claude window.

## Checks on a real i3

Build first: `cd app && dart build cli -t bin/exercise_hold.dart -o build/hold`.

- `scripts/verify_exercise_hold.py`: the Dart program alone.
- `scripts/verify_dart_lock.sh` checks the lock on a fake screen.
- `scripts/verify_search_tab.py`: it checks the second tab with a real browser. You need the web for it.
