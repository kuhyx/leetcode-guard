#!/bin/bash

# ============================================================================
# The app's desktop coach path against the REAL relay, in one call.
#
# Starts tool/coach_live_relay.dart (the real relay; claude, Firebase,
# LeetCode, the free models and Anki faked; every file under a temp dir) on a
# free loopback port, never 8777, then drives it through the wrapper's proxy
# with tool/coach_live_check.dart, and tears everything down on exit.
#
# Usage: coach_live_check.sh flow|slow [FIXTURES_DIR]
#   flow  a session up to step 4 (relay pace 0.5 s, so it fits one call)
#   slow  one 35 s coach turn through a wrapper with a 30 s per-call timeout
# Needs: node, dart.
# ============================================================================

set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
readonly SCRIPT_NAME
APP_DIR="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
readonly APP_DIR
REPO_DIR="$(cd "${APP_DIR}/.." && pwd)"
readonly REPO_DIR
WORK="$(mktemp -d /tmp/lg-coach-live.XXXXXX)"
readonly WORK
RELAY_PID=""

die() {
	echo "${SCRIPT_NAME}: $*" >&2
	exit 1
}

cleanup() {
	if [[ -n ${RELAY_PID} ]]; then
		kill "${RELAY_PID}" 2>/dev/null || true
		wait "${RELAY_PID}" 2>/dev/null || true
	fi
	rm -rf "${WORK}"
}
trap cleanup EXIT

# The fake claude's answers, in call order per kind (coach / haiku).
write_script() {
	local scenario="$1" opener reply
	opener='{"result": "Start with the constraint: what does it rule out? <!-- rung: H0 -->"}'
	reply='{"result": "Which property lets a value undo itself? <!-- rung: H0 -->"}'
	mkdir -p "${WORK}/claude"
	if [[ ${scenario} == slow ]]; then
		reply='{"result": "That took a while. <!-- rung: H0 -->", "sleep": 35}'
	fi
	cat >"${WORK}/claude/script.json" <<-JSON
		{"coach": [${opener}, ${reply}],
		 "haiku": [
		  {"result": "{\"grade\": \"partial\", \"feedback\": \"Say what the space bound rules out.\"}"},
		  {"result": "{\"grade\": \"pass\", \"feedback\": \"\"}"}]}
	JSON
}

wait_for_file() {
	local file="$1" _
	for _ in $(seq 300); do
		[[ -s ${file} ]] && return 0
		kill -0 "${RELAY_PID}" 2>/dev/null || break
		sleep 0.1
	done
	tail -20 "${WORK}/relay.log" >&2
	die "the relay did not start"
}

main() {
	local scenario="${1:-}" fixtures="${2:-}" pace port
	case "${scenario}" in
	flow) pace=0.5 ;;
	slow) pace=3 ;;
	*) die "usage: ${SCRIPT_NAME} flow|slow [FIXTURES_DIR]" ;;
	esac
	[[ -z ${fixtures} ]] || mkdir -p "${fixtures}"
	write_script "${scenario}"
	# Compiled outside the package: it is started once per call, and the
	# package's build hooks do not go with `dart compile`.
	cp "${APP_DIR}/tool/fake_claude.dart" "${WORK}/"
	dart compile exe -o "${WORK}/fake_claude" "${WORK}/fake_claude.dart" >/dev/null ||
		die "the fake claude does not compile"
	(
		cd "${APP_DIR}"
		export LEETCODE_CLAUDE_BIN="${WORK}/fake_claude"
		export FAKE_CLAUDE_DIR="${WORK}/claude"
		LEETCODE_NODE_BIN="$(command -v node)" || die "needs node"
		export LEETCODE_NODE_BIN
		# Belt and braces: the harness wires its own fakes, but none of these
		# may ever fall through to the real relay's files or Firebase.
		export LEETCODE_COACH_RTDB_URL="http://127.0.0.1:9"
		export LEETCODE_COACH_RELAY_DIR="${WORK}/relay"
		export LEETCODE_COACH_SESSIONS_DIR="${WORK}/sessions"
		export LEETCODE_COACH_CARDS_DRY_RUN=1
		exec dart run tool/coach_live_relay.dart 0 "${WORK}" "${REPO_DIR}/coach" "${pace}"
	) >"${WORK}/relay.log" 2>&1 &
	RELAY_PID=$!
	wait_for_file "${WORK}/ready"
	port="$(cat "${WORK}/ready")"
	echo "relay on 127.0.0.1:${port} (pace ${pace} s)"
	(cd "${APP_DIR}" && dart run tool/coach_live_check.dart "${port}" "${scenario}" "${fixtures}") ||
		{
			tail -20 "${WORK}/relay.log" >&2
			exit 1
		}
	echo "claude calls: $(wc -l <"${WORK}/claude/calls.jsonl")"
}

main "$@"
