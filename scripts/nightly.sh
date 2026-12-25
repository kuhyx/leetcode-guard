#!/bin/bash
# The full checks, run each night on this PC (no GitHub Actions). Every check
# runs even when an earlier one is red; the exit status names the red ones.
# The venv is scripts/ci_mirror.sh's, on the Python pyproject pins for pylint.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# Tests must never reach the real desktop (they can change its keyboard options).
unset DISPLAY WAYLAND_DISPLAY XAUTHORITY
failed=()

# exit 75 means the build queue is busy: ask again until the command has run.
check() {
	local name="$1" rc
	shift
	echo "== $name"
	while :; do
		rc=0
		"$@" || rc=$?
		((rc == 75)) || break
	done
	((rc == 0)) || failed+=("$name")
}

CI_MIRROR_PYTHON="$(sed -nE 's/^py-version = "([0-9.]+)"/\1/p' pyproject.toml)"
export CI_MIRROR_PYTHON
scripts/ci_mirror.sh venv
export PATH="$PWD/.ci-mirror-venv/bin:$PATH"

check "pre-commit" env SKIP=dependency-freshness scripts/ci_mirror.sh precommit
check "pytest" scripts/ci_mirror.sh pytest
# The installed lock, on a hidden screen of its own.
check "lock on a hidden screen" scripts/verify_dart_lock.sh
check "LeetCode's answers" scripts/leetcode_shapes.sh

if ((${#failed[@]})); then
	printf 'RED: %s\n' "${failed[*]}" >&2
	exit 1
fi
echo "all checks green"
