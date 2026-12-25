#!/bin/bash
# ============================================================================
# leetcode_coach_run.sh -- the coach's one command, as <copy>/bin/leetcode-coach.
#
# scripts/build_dart.sh puts it there; the relay unit, the `leetcode` command,
# the /leetcode skill and its Stop hook start it. The program finds its data in
# <copy>/share. No environment changes here: the REPL passes its environment on
# to `claude -p`, and every hook and Bash call of that session inherits it.
# ============================================================================

set -uo pipefail

# Not through the link `current`: a deploy may move it while this runs.
COPY_DIR="$(cd -P "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
readonly COPY_DIR

# One process, so that systemd follows the relay itself (KillMode=mixed).
exec "$COPY_DIR/cli/bin/leetcode_coach" "$@"
