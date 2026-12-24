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

study_grab() {
	xvfb-run -a -s "-screen 0 1600x1200x24" python -m scripts.verify_study_grab
}

CI_MIRROR_PYTHON="$(sed -nE 's/^py-version = "([0-9.]+)"/\1/p' pyproject.toml)"
export CI_MIRROR_PYTHON
scripts/ci_mirror.sh venv
export PATH="$PWD/.ci-mirror-venv/bin:$PATH"
command -v xvfb-run >/dev/null || {
	echo "RED: xvfb-run is missing" >&2
	exit 1
}

check "pre-commit" env SKIP=dependency-freshness scripts/ci_mirror.sh precommit
check "pytest" scripts/ci_mirror.sh pytest
check "lock state renders" scripts/ci_mirror.sh render
check "study mode grab" study_grab

if ((${#failed[@]})); then
	printf 'RED: %s\n' "${failed[*]}" >&2
	exit 1
fi
echo "all checks green"
