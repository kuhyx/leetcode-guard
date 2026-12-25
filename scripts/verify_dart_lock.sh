#!/bin/bash
# ============================================================================
# verify_dart_lock.sh -- run a built lock on a hidden screen, as systemd would.
#
# Usage: scripts/verify_dart_lock.sh [copy]
#   copy   what scripts/build_dart.sh made
#          (default ~/.local/lib/leetcode-guard/current)
#
# A test cannot say that the window opens, that it holds the keyboard and the
# mouse, or that a stopped lock gives them back: only a real X server can.
# This starts one of its own (Xvfb) with an empty home folder, so neither the
# screen of whoever runs it nor the real ledger is ever touched.
#
# Pictures and logs stay in the folder that the last line names.
# Needs: Xvfb, xdotool, import (ImageMagick), setxkbmap, python3.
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
failed=0
server=""
lock=""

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
for tool in Xvfb xdotool import identify setxkbmap python3; do
    command -v "$tool" >/dev/null || {
        printf 'verify_dart_lock: %s is not installed\n' "$tool" >&2
        exit 1
    }
done

mkdir -m 700 "$WORK/home" "$WORK/run"
export HOME="$WORK/home" XDG_RUNTIME_DIR="$WORK/run" LC_ALL=C.UTF-8
unset XDG_DATA_HOME XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME \
    XAUTHORITY I3SOCK DBUS_SESSION_BUS_ADDRESS WAYLAND_DISPLAY DISPLAY
# It is after nine in the morning there: the gate is due.
offset=$((14 - 10#$(date -u +%H)))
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
check "the lock holds the keyboard and the mouse" test "$(grabs)" = "held held"
kill -TERM "$lock"
check "the lock ends when it is stopped" over_within "$STOP_TENTHS"
check "it gives the keyboard and the mouse back" test "$(grabs)" = "free free"

printf 'pictures and logs: %s\n' "$WORK"
exit "$failed"
