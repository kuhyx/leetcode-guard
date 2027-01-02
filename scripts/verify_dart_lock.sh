#!/bin/bash
# ============================================================================
# verify_dart_lock.sh -- run a built lock on a hidden screen, as systemd would.
#
# Usage: scripts/verify_dart_lock.sh [copy]
#   copy   what scripts/build_dart.sh made
#          (default ~/.local/lib/leetcode-guard/current)
#
# A test cannot say that the window opens, that it holds the keyboard and the
# mouse, or that a stopped lock gives them back: only a real X server can. The
# same goes for study mode: an opened exercise must free both, and a restart
# must not take them again.
# This starts one of its own (Xvfb) with an empty home folder, so neither the
# screen of whoever runs it nor the real ledger is ever touched. Only the list
# of problems is copied there: without one the first lock gets all of it from
# LeetCode, 42 slowed requests (30 s), before it opens its window.
#
# Pictures and logs stay in the folder that the last line names.
# Needs: Xvfb, xdotool, import (ImageMagick), setxkbmap, python3, gcc.
# ============================================================================
# `check` and the trap call the functions by name.
# shellcheck disable=SC2329

set -uo pipefail

COPY_DIR="$(readlink -f "${1:-${HOME}/.local/lib/leetcode-guard/current}")"
readonly COPY_DIR
readonly GUARD="${COPY_DIR}/bin/leetcode-guard"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/verify_dart_lock.XXXXXX")"
readonly WORK
readonly START_TENTHS=600
readonly STOP_TENTHS=50
readonly DRAW_SECONDS=30
readonly GRAB_TENTHS=100
# Longer than the pause after which a lost grab is taken again.
readonly SETTLE_SECONDS=3
# A filled button: the accent over at least so many pixels of one row.
readonly BUTTON_WIDTH=20
failed=0
server=""
lock=""
sampler=""

check() {
    local what="$1"
    shift
    if "$@"; then
        printf 'ok      %s\n' "$what"
    else
        printf 'FAILED  %s\n' "$what"
        failed=1
    fi
}

cleanup() {
    [[ -n "$sampler" ]] && kill "$sampler" 2>/dev/null
    [[ -n "$lock" ]] && kill -KILL "$lock" 2>/dev/null
    [[ -n "$server" ]] && kill "$server" 2>/dev/null
}
trap cleanup EXIT

# "keyboard mouse", each `free` or `held`: may another program take it now?
grabs() {
    python3 - <<'PY'
import ctypes as c

x = c.CDLL("libX11.so.6")
x.XOpenDisplay.restype = c.c_void_p
x.XDefaultRootWindow.argtypes = [c.c_void_p]
x.XDefaultRootWindow.restype = c.c_ulong
x.XCloseDisplay.argtypes = [c.c_void_p]
x.XGrabKeyboard.argtypes = [
    c.c_void_p, c.c_ulong, c.c_int, c.c_int, c.c_int, c.c_ulong,
]
x.XGrabPointer.argtypes = [
    c.c_void_p, c.c_ulong, c.c_int, c.c_uint, c.c_int, c.c_int,
    c.c_ulong, c.c_ulong, c.c_ulong,
]
display = x.XOpenDisplay(None)
root = x.XDefaultRootWindow(display)
taken = (
    x.XGrabKeyboard(display, root, 0, 1, 1, 0),
    x.XGrabPointer(display, root, 0, 4, 1, 1, 0, 0, 0),
)
x.XCloseDisplay(display)
print(*("held" if one == 1 else "free" for one in taken))
PY
}

# Whether the grabs become $1 within a few seconds.
grabs_become() {
    local tenth
    for ((tenth = 0; tenth < GRAB_TENTHS; tenth++)); do
        [[ "$(grabs)" == "$1" ]] && return 0
        sleep 0.1
    done
    return 1
}

# Notes the grabs in the file $1, again and again, until stop_sampling.
start_sampling() {
    while :; do
        grabs
        sleep 0.05
    done >"$1" &
    sampler=$!
}

stop_sampling() {
    kill "$sampler" 2>/dev/null
    wait "$sampler" 2>/dev/null
    sampler=""
}

# Enough samples in the file $1 to mean something, and none of them held.
never_held() { (($(wc -l <"$1") >= 20)) && ! grep -q held "$1"; }

# Red, green and blue of the accent in the design_system that the app pins: a
# copy of the number here would go stale with the next change of the theme.
accent() {
    python3 - "${BASH_SOURCE[0]%/*}/../app/.dart_tool/package_config.json" <<'PY'
import json, pathlib, re, sys

config = pathlib.Path(sys.argv[1]).resolve()
roots = {p["name"]: p["rootUri"] for p in json.loads(config.read_text())["packages"]}
root = pathlib.Path(roots["design_system"].removeprefix("file://"))
tokens = (config.parent / root / "lib/src/tokens.dart").read_text()
rgb = re.search(r"Color accent = Color\(0xFF([0-9A-F]{6})\)", tokens)[1]
print(*bytes.fromhex(rgb))
PY
}

# Clicks the topmost filled button in the picture $1.
click_button() {
    local at
    at="$(magick "$WORK/$1.png" -depth 8 rgb:- | python3 -c '
import sys

width, wanted = int(sys.argv[1]), int(sys.argv[2])
colour = bytes(map(int, sys.argv[3:]))
at = sys.stdin.buffer.read().find(colour * wanted)
if at < 0:
    sys.exit("no button in the picture")
print(at // 3 % width + wanted // 2, at // 3 // width + 5)
' "$(identify -format '%w' "$WORK/$1.png")" "$BUTTON_WIDTH" "${BUTTON_COLOUR[@]}")" || return 1
    # shellcheck disable=SC2086  # two numbers
    xdotool mousemove $at sleep 0.3 click 1
}

# The lock ended by itself after its stop, with 0.
ended_well() { over_within "$STOP_TENTHS" && wait "$lock"; }

window_up() { xdotool search --onlyvisible --class leetcode >/dev/null 2>&1; }

# Not over within $1 tenths of a second: false.
over_within() {
    local tenth
    for ((tenth = 0; tenth < $1; tenth++)); do
        kill -0 "$lock" 2>/dev/null || return 0
        sleep 0.1
    done
    return 1
}

# Starts a lock and waits for its window. False when the run ended first.
start_lock() {
    local name="$1" tenth
    shift
    "$GUARD" "$@" >"$WORK/$name.out" 2>"$WORK/$name.err" &
    lock=$!
    for ((tenth = 0; tenth < START_TENTHS; tenth++)); do
        window_up && return 0
        kill -0 "$lock" 2>/dev/null || return 1
        sleep 0.1
    done
    return 1
}

# More than a few colours: something is drawn. A PC that is busy, or that draws
# without its graphics card (as on this screen), needs seconds for the first
# picture: the window is black until then.
is_drawn() {
    local second
    for ((second = 0; second < DRAW_SECONDS; second++)); do
        sleep 1
        import -window root "$WORK/$1.png"
        (($(identify -format '%k' "$WORK/$1.png") > 8)) && return 0
    done
    return 1
}

[[ -x "$GUARD" ]] || {
    printf 'verify_dart_lock: no guard at %s\n' "$GUARD" >&2
    exit 1
}
for tool in Xvfb xdotool import identify magick setxkbmap python3 gcc; do
    command -v "$tool" >/dev/null || {
        printf 'verify_dart_lock: %s is not installed\n' "$tool" >&2
        exit 1
    }
done

read -ra BUTTON_COLOUR <<<"$(accent)"
((${#BUTTON_COLOUR[@]} == 3)) || {
    echo "verify_dart_lock: no accent found: run 'flutter pub get' in app/" >&2
    exit 1
}
readonly BUTTON_COLOUR

mkdir -m 700 "$WORK/home" "$WORK/run" "$WORK/bin"
# The browser of this check only notes the page. No unit of systemd is made.
# shellcheck disable=SC2016  # for the scripts, not for this one
printf '#!/bin/sh\nprintf "%%s\\n" "$1" >>"%s"\n' "$WORK/opened" >"$WORK/bin/xdg-open"
# shellcheck disable=SC2016
printf '#!/bin/sh\nwhile [ "${1#--}" != "$1" ]; do shift; done\nexec "$@"\n' \
    >"$WORK/bin/systemd-run"
chmod 700 "$WORK/bin/xdg-open" "$WORK/bin/systemd-run"
export PATH="$WORK/bin:$PATH"
readonly LIST="leetcode_guard/pool_cache.json"
list_here="$HOME/.local/share/$LIST"
if [[ -r "$list_here" ]]; then
    install -D -m 600 "$list_here" "$WORK/home/.local/share/$LIST"
fi
readonly STUDY_MARKER="$WORK/run/leetcode-guard/study.json"
export HOME="$WORK/home" XDG_RUNTIME_DIR="$WORK/run" LC_ALL=C.UTF-8
unset XDG_DATA_HOME XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME \
    XAUTHORITY I3SOCK DBUS_SESSION_BUS_ADDRESS WAYLAND_DISPLAY DISPLAY
# It is after eleven in the morning there: the gate is due. Not after noon: the
# real night lockdown would then count as tonight's, and no lock would start.
offset=$((11 - 10#$(date -u +%H)))
export TZ="VRF$((-offset))"

"$GUARD" >"$WORK/no_x.out" 2>"$WORK/no_x.err"
check "without an X server the demo ends with 3" test $? -eq 3

Xvfb -displayfd 3 -screen 0 1280x1024x24 3>"$WORK/display" 2>/dev/null &
server=$!
for ((i = 0; i < 100; i++)); do
    [[ -s "$WORK/display" ]] && break
    sleep 0.1
done
DISPLAY=":$(<"$WORK/display")"
export DISPLAY

check "the demo opens a window" start_lock demo
check "the demo's window has a drawing" is_drawn demo
kill -TERM "$lock"
check "the demo ends when it is stopped" over_within "$STOP_TENTHS"

# The first run in an empty home folder only notes what was solved before.
start_lock seed --production
check "the first run locks nothing" over_within "$START_TENTHS"

check "the timer's run opens a window" start_lock production --production
check "the lock has a drawing" is_drawn production
# A flip of a lock that does not wait hangs the graphics card (no_wait.h).
gcc -o "$WORK/may_flip" "${BASH_SOURCE[0]%/*}/may_flip.c" -lX11 -lXcomposite
check "X can only copy the lock, never flip it" "$WORK/may_flip"
check "the lock holds the keyboard and the mouse" test "$(grabs)" = "held held"

check "a click opens an exercise" click_button production
check "study mode frees the keyboard and the mouse" grabs_become "free free"
start_sampling "$WORK/study.grabs"
sleep "$SETTLE_SECONDS"
check "the browser got the page of a problem" \
    grep -q '^https://leetcode.com/problems/' "$WORK/opened"
check "study mode is noted for a restart" test -f "$STUDY_MARKER"
kill -TERM "$lock"
check "the lock ends well when it is stopped" ended_well
check "the note outlives the stop" test -f "$STUDY_MARKER"

check "the restart opens a window" start_lock restart --production
check "the restart has a drawing" is_drawn restart
sleep "$SETTLE_SECONDS"
stop_sampling
check "nothing was held from the click to after the restart" \
    never_held "$WORK/study.grabs"
check "a click goes back to the lock" click_button restart
check "the lock holds the keyboard and the mouse again" grabs_become "held held"
check "the note is gone" test ! -e "$STUDY_MARKER"

kill -TERM "$lock"
check "the lock ends when it is stopped" ended_well
check "it gives the keyboard and the mouse back" test "$(grabs)" = "free free"

printf 'pictures and logs: %s\n' "$WORK"
exit "$failed"
