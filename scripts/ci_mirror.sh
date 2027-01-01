#!/bin/bash
# ============================================================================
# ci_mirror.sh — the full gates, run before a push and by scripts/nightly.sh.
#
# Why: the installed pre-commit hook only checks *staged* files. A full run
# uses `pre-commit run --all-files`, which catches lint debt.
#
# Usage: scripts/ci_mirror.sh <stage>
#   precommit         `pre-commit run --all-files`;
#   flutter-test I/N  shard I of N of app/test (scripts/flutter_test_shard.sh).
#
# Each stage is its own manual-stage pre-commit hook (ci-precommit and one
# ci-mirror-flutter-test-N per shard) so no single call outlives the 60 s
# action cap; `scripts/check_gate_stamp.sh full` runs them all.
# ============================================================================

set -euo pipefail

ROOT="$(git rev-parse --show-toplevel)"
readonly ROOT
cd "$ROOT"

log() { printf 'ci-mirror: %s\n' "$1" >&2; }

fail() {
    log "FAILED — $1"
    log "Fix the above before pushing."
    exit 1
}

main() {
    local stage="${1:-}"
    if (($#)); then
        shift
    fi
    case "$stage" in
        precommit)
            log "pre-commit run --all-files"
            pre-commit run --all-files || fail "pre-commit --all-files"
            ;;
        flutter-test) bash "$ROOT/scripts/flutter_test_shard.sh" "$@" ;;
        *) fail "unknown stage '$stage' (precommit|flutter-test)" ;;
    esac
}

main "$@"
