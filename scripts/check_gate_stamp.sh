#!/bin/bash

# ============================================================================
# pre-push gate: is the pushed tree stamped as having passed the local gate?
#
# Thin delegate to the shared tool in ~/src/utils. The pre-push stage used to
# re-run every suite (10+ min under the resource cap); now finish_auto.sh's
# gate leaves a receipt (the tree hash) and this only compares against it.
#
# Usage:
#   scripts/check_gate_stamp.sh check   # pre-commit's pre-push stage (~1 s)
#   scripts/check_gate_stamp.sh full    # the old pre-push suites, then stamp
# ============================================================================

set -euo pipefail

readonly SHARED_GATE="${UTILS_ROOT:-$HOME/src/utils}/scripts/gate_stamp.sh"
readonly LOCAL_GATE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/gate_stamp.sh"

main() {
    # Prefer the local (worktree) copy so every worktree shares one consistent
    # gate-stamp location regardless of which worktree stamped; fall back to
    # the shared tool otherwise.
    # `check` is always the shared one: it tests the pushed changes when there is
    # no stamp, within the 10 s a push may take. Both use the same stamp file.
    if [[ -x "$LOCAL_GATE" && ! ( "${1:-}" == check && -x "$SHARED_GATE" ) ]]; then
        exec bash "$LOCAL_GATE" "$@"
    fi

    if [[ ! -x "$SHARED_GATE" ]]; then
        echo "Error: shared gate-stamp tool not found at $SHARED_GATE" >&2
        echo "       Clone github.com/kuhyx/utils to ~/src/utils, or set" >&2
        echo "       UTILS_ROOT to where it lives." >&2
        exit 1
    fi

    exec bash "$SHARED_GATE" "$@"
}

main "$@"
