#!/bin/bash
# ============================================================================
# ci_mirror.sh — the full gates, run before a push and by scripts/nightly.sh.
#
# Why: the installed pre-commit hook only checks *staged* files, and the local
# dev environment already has every dependency installed. A full run uses
# `pre-commit run --all-files` and a fresh environment from requirements.txt,
# which catches missing runtime deps, lint debt and order-dependent flakes.
#
# Usage: scripts/ci_mirror.sh <stage> [pytest args...]
#   venv       a venv built ONLY from requirements.txt (CI_MIRROR_PYTHON
#              picks its interpreter), rebuilt only when requirements.txt changes
#              (hash-gated so day-to-day runs stay fast);
#   precommit  `pre-commit run --all-files`;
#   pytest     `python -m pytest -n auto --dist worksteal` in that clean venv
#              (CI_MIRROR_WORKERS=6 under a 4 GiB cap: 24 workers get OOM-killed)
#              (extra args are passed through);
#   flutter-test I/N  shard I of N of app/test (scripts/flutter_test_shard.sh;
#              one ci-mirror-flutter-test-N hook each, not part of `all`);
#   all        every stage above but flutter-test, in that order (the default).
#
# Each stage is its own manual-stage pre-commit hook (ci-venv, ci-precommit,
# ci-pytest) so no single call outlives the 60 s action cap;
# `scripts/check_gate_stamp.sh full` runs them all. pytest calls
# ensure_venv itself, so it is safe to run alone.
# ============================================================================

set -euo pipefail

# Requirements file may be overridden (e.g. testsAndMisc uses meta/…).
REQUIREMENTS_FILE="${REQUIREMENTS_FILE:-requirements.txt}"
readonly REQUIREMENTS_FILE

ROOT="$(git rev-parse --show-toplevel)"
readonly ROOT
cd "$ROOT"

readonly VENV_DIR="$ROOT/.ci-mirror-venv"
readonly HASH_FILE="$VENV_DIR/.requirements.sha256"
readonly REQ_PATH="$ROOT/$REQUIREMENTS_FILE"

log() { printf 'ci-mirror: %s\n' "$1" >&2; }

fail() {
    log "FAILED — $1"
    log "Fix the above before pushing."
    exit 1
}

require_file() {
    if [[ ! -f "$REQ_PATH" ]]; then
        fail "requirements file not found: $REQ_PATH"
    fi
}

# A clean venv built only from the requirements file. Without uv, plain venv + pip.
build_venv() {
    if command -v uv >/dev/null 2>&1; then
        # The interpreter `python3 -m venv` would use: a bare `--python python3`
        # lets uv prefer its managed, newer one.
        local base
        base="${CI_MIRROR_PYTHON:-$(python3 -c 'import sys; print(sys.executable)')}" \
            || fail "python3 for the clean venv"
        uv venv --quiet --python "$base" "$VENV_DIR" \
            || fail "uv venv for the clean venv"
        uv pip install --quiet --python "$VENV_DIR/bin/python" -r "$REQ_PATH" \
            || fail "uv pip install -r $REQUIREMENTS_FILE (a dep may be undeclared)"
        return
    fi
    python3 -m venv "$VENV_DIR"
    "$VENV_DIR/bin/python" -m pip install --quiet --upgrade pip \
        || fail "pip self-upgrade in the clean venv"
    "$VENV_DIR/bin/python" -m pip install --quiet -r "$REQ_PATH" \
        || fail "pip install -r $REQUIREMENTS_FILE (a dep may be undeclared)"
}

# Rebuild the venv only when requirements.txt changed since the last build.
ensure_venv() {
    require_file
    local current stored
    current="$(sha256sum "$REQ_PATH" | cut -d' ' -f1)"
    stored=""
    if [[ -f "$HASH_FILE" ]]; then
        stored="$(cat "$HASH_FILE")"
    fi

    if [[ -x "$VENV_DIR/bin/python" && "$current" == "$stored" ]]; then
        log "venv up to date (requirements.txt unchanged)"
        return
    fi

    log "requirements.txt changed — rebuilding clean venv"
    rm -rf "$VENV_DIR"
    build_venv
    # Written last: an interrupted build leaves no hash, so the next run
    # rebuilds instead of trusting a half-installed venv.
    printf '%s' "$current" > "$HASH_FILE"
    log "clean venv ready"
}

run_precommit_all_files() {
    log "pre-commit run --all-files"
    pre-commit run --all-files || fail "pre-commit --all-files"
}

run_pytest_clean_venv() {
    ensure_venv
    log "pytest in the clean venv"
    "$VENV_DIR/bin/python" -m pytest -n "${CI_MIRROR_WORKERS:-auto}" -q --dist worksteal "$@" \
        || fail "pytest (clean requirements.txt venv)"
}

main() {
    local stage="${1:-all}"
    if (($#)); then
        shift
    fi
    case "$stage" in
        venv) ensure_venv ;;
        precommit) run_precommit_all_files ;;
        pytest) run_pytest_clean_venv "$@" ;;
        flutter-test) bash "$ROOT/scripts/flutter_test_shard.sh" "$@" ;;
        all)
            ensure_venv
            run_precommit_all_files
            run_pytest_clean_venv "$@"
            log "all gates passed — safe to push"
            ;;
        *) fail "unknown stage '$stage' (venv|precommit|pytest|flutter-test|all)" ;;
    esac
}

main "$@"
