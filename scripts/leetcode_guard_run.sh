#!/bin/bash
# ============================================================================
# leetcode_guard_run.sh -- the guard's one command, as <copy>/bin/leetcode-guard.
#
# scripts/build_dart.sh puts it there; the systemd units, the evening chain
# and the tray start it. The command line program has no window. For a lock it
# waits for the X server and ends with 75: this then becomes the lock's window
# program with the same arguments, so that systemd follows that one process.
# ============================================================================

set -uo pipefail

# Not through the link `current`: a deploy may move it between the two.
COPY_DIR="$(cd -P "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
readonly COPY_DIR
readonly WANTS_WINDOW=75

"$COPY_DIR/cli/bin/leetcode_guard" "$@"
code=$?
((code == WANTS_WINDOW)) || exit "$code"
exec "$COPY_DIR/lock/leetcode_guard_lock" "$@"
