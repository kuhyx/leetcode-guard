# Can i3 hold a screen that you can not close? (2026-12-24)

Yes. This was a test on a hidden screen (Xvfb, i3 4.25.1), and no code uses it yet.
It is the first step of the new lock screen: LeetCode on the left, Claude on the right.
The lock of today grabs the keyboard, so you can not type in a browser.
This way needs no grab.

## The parts that make it hold

1. The i3 config has a mode, `mode "exercise" { ... }`, with only `nop` keys in it.
   While it is on, no normal i3 shortcut works.
2. The two windows sit in one container, and that container is fullscreen.
3. A guard listens to i3 events and puts things back.

## The traps

i3 says `success` in the first two cases and does nothing. Read the state back each time.

| Trap | What to do |
|---|---|
| A mode with no keys in it does not turn on | Put at least one `nop` key in it; check `get_binding_state` |
| A workspace can not be fullscreen | `focus parent; splitv` first, then make the new container fullscreen; check `fullscreen_mode` in the tree |
| A new window opens inside the screen and takes the keyboard | The guard moves it to a workspace out of sight on the `new` event |
| `i3-msg reload` turns the mode off | The guard turns it on again on the `reload` event |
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

## Not covered yet

- The mouse can still close the browser tab, so the lock must open the page again.
- Whoever can run `i3-msg` or kill the guard can end the lock. That includes a Claude session with a shell on the right.
- Ctrl+Alt+F2 (text console) was not part of the test.
- Helium ran with an empty profile. The logged-in one was not tried.
- The test had one monitor, as this PC has now. Fullscreen covers one monitor only.
