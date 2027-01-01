#!/bin/bash

# ============================================================================
# Run only the tests related to files changed vs HEAD (staged, unstaged and
# untracked). Quiet: failures plus a one-line summary. Falls back to the full
# suite when a change cannot be mapped to tests.
# ============================================================================

set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
CHANGED=()
while IFS= read -r f; do
    [[ -n "$f" && -e "$f" ]] && CHANGED+=("$f")
done < <({ git diff --name-only "${TEST_CHANGED_BASE:-HEAD}" 2>/dev/null || true; git ls-files --others --exclude-standard; } | sort -u)

full=0
tests=()

# The tests of one source: <name>_test.dart, anywhere in app/test.
tests_of() {
    local found
    found="$(git ls-files -co --exclude-standard "app/test/*${1}_test.dart")"
    if [[ -z "$found" ]]; then full=1; return; fi
    while IFS= read -r t; do tests+=("${t#app/}"); done <<<"$found"
}

for f in "${CHANGED[@]}"; do
    case "$f" in
        app/test/*_test.dart) tests+=("${f#app/}") ;;
        app/lib/*.dart | app/bin/*.dart | app/tool/*.dart) tests_of "$(basename "$f" .dart)" ;;
        app/test/* | app/pubspec.*) full=1 ;;
        # Their tests are together and take a few seconds.
        scripts/*.sh | install.sh | run.sh | *.service | *.timer | *.path) tests+=(test/scripts) ;;
    esac
done

# A private TMPDIR and two isolates, as each shard of ci_mirror.sh has.
run() {
    local tmp status=0
    tmp="$(mktemp -d "${XDG_CACHE_HOME:-$HOME/.cache}/leetcode-guard-test.XXXXXX")"
    (cd app && TMPDIR="$tmp" flutter test --no-pub --reporter=failures-only \
        --concurrency="${FLUTTER_TEST_CONCURRENCY:-2}" "$@") || status=$?
    rm -rf -- "$tmp"
    return "$status"
}

if ((full)); then
    echo "a change with no test of its own: running the full suite"
    run
elif ((${#tests[@]})); then
    mapfile -t tests < <(printf '%s\n' "${tests[@]}" | sort -u)
    run "${tests[@]}"
else
    echo "no change that a test reads: nothing to test"
fi
