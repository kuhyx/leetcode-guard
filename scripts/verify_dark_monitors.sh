#!/bin/bash
# verify_dark_monitors.sh -- the lock must not stand still while the monitors
# sleep (perf.slow "slow wait: lock.frame").
#
# Usage: scripts/verify_dark_monitors.sh [--old] [copy]
#   --old  wait for the monitor as before the fix: shows the fault
#   copy   what scripts/build_dart.sh made
#          (default ~/.local/lib/leetcode-guard/current)
#
# Runs a demo for 15 s as if the monitors were dark. Its screen is a headless
# gamescope, so nothing shows on the real one. Xvfb cannot do this: it draws
# without the graphics card, and then no frame waits.
# Needs: gamescope, gcc, a graphics card. Ends with 2 when it cannot tell.
set -euo pipefail

mode="A=1"
if [[ "${1:-}" == --old ]]; then
    mode="vblank_mode=2"
    shift
fi
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
copy="$(readlink -f "${1:-${HOME}/.local/lib/leetcode-guard/current}")"
lock="$copy/lock/leetcode_guard_lock"
[[ -x "$lock" ]] || { printf 'verify_dark_monitors: no lock at %s\n' "$lock" >&2; exit 2; }
for tool in gamescope gcc; do
    command -v "$tool" >/dev/null || {
        printf 'verify_dark_monitors: %s is not installed\n' "$tool" >&2
        exit 2
    }
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -m 700 "$work/home" "$work/run"
gcc -shared -fPIC -o "$work/dark.so" "$here/dark_monitors.c" \
    -Wl,--unresolved-symbols=ignore-all
# Without a list of problems the first lock gets all of it from LeetCode.
list="leetcode_guard/pool_cache.json"
if [[ -r "$HOME/.local/share/$list" ]]; then
    install -D -m 600 "$HOME/.local/share/$list" "$work/home/.local/share/$list"
fi
cat >"$work/inside.sh" <<'INSIDE'
# The real screen: gamescope did not give one of its own.
[[ -n "$DISPLAY" && "$DISPLAY" != "$real_screen" ]] || exit 1
# Its own way to the screen leaves X out, and with X the wait.
unset WAYLAND_DISPLAY GAMESCOPE_WAYLAND_DISPLAY ENABLE_GAMESCOPE_WSI
export DISABLE_GAMESCOPE_WSI=1
env LD_PRELOAD="$work/dark.so" "$mode" timeout -k 5 15 "$lock" >"$work/log" 2>&1
INSIDE

export work lock mode real_screen="${DISPLAY:-none}"
# After eleven in the morning there, as in verify_dart_lock.sh: a lock is due.
offset=$((11 - 10#$(date -u +%H)))
env -u DISPLAY -u WAYLAND_DISPLAY -u XAUTHORITY -u I3SOCK \
    -u DBUS_SESSION_BUS_ADDRESS -u XDG_DATA_HOME -u XDG_CONFIG_HOME \
    -u XDG_STATE_HOME -u XDG_CACHE_HOME \
    HOME="$work/home" XDG_RUNTIME_DIR="$work/run" LC_ALL=C.UTF-8 \
    TZ="VRF$((-offset))" \
    timeout -k 5 60 gamescope --backend headless -W 1280 -H 1024 -- \
    bash "$work/inside.sh" >"$work/gamescope.log" 2>&1 || true

touch "$work/log"
sent="$(grep -c '^PRESENT' "$work/log" || true)"
waits="$(grep -c '^PRESENT at a tick' "$work/log" || true)"
stalls="$(grep -c 'stood still' "$work/log" || true)"
echo "$sent frames sent to X, $waits waited for the monitor, $stalls stalls"
if ((sent < 3)); then
    echo 'too few frames: this PC cannot show the fault' >&2
    tail -n 5 "$work/gamescope.log" "$work/log" >&2
    exit 2
fi
((waits == 0 && stalls == 0))
