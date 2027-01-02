#!/bin/bash

# ============================================================================
# leetcode-guard desktop app launcher (the .desktop entry's Exec).
#
# 1. builds the web bundle (build/web) and the wrapper (build/cli) if missing
#    or older than their sources; a web bundle that draws from a CDN is built
#    again too (see web_ready). A failed build keeps a copy that still works,
# 2. starts the wrapper on 127.0.0.1:8776 unless something already answers,
# 3. opens the app window through the wrapper's --window-only mode, so the
#    browser flags (loopback-only resolver, fixed profile, WM class) live in
#    exactly one place: lib/desktop/browser.dart.
#
# Usage: leetcode_guard_app.sh [--rebuild] [-- WRAPPER_ARGS...]
#   --rebuild      rebuild both bundles even if up to date
#   WRAPPER_ARGS   passed to the wrapper when this run starts it
#                  (dev: -- --fixture test/fixtures/snapshot_real.json)
# Needs: flutter + dart (only to build), curl, setsid.
# ============================================================================

set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
readonly SCRIPT_NAME
APP_DIR="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
readonly APP_DIR
readonly PORT=8776
readonly WEB_DIR="${APP_DIR}/build/web"
readonly WRAPPER_DIR="${APP_DIR}/build/cli"
readonly WRAPPER="${WRAPPER_DIR}/bundle/bin/leetcode_guard_desktop"
readonly LOG_DIR="${XDG_STATE_HOME:-${HOME}/.local/state}/leetcode-guard-app"
readonly WAIT_TRIES=50 # x 0.1 s for the wrapper to start answering

REBUILD=0
WRAPPER_ARGS=()

usage() {
	echo "Usage: ${SCRIPT_NAME} [--rebuild] [-- WRAPPER_ARGS...]"
}

die() {
	echo "${SCRIPT_NAME}: $*" >&2
	exit 1
}

require() {
	local cmd
	for cmd in "$@"; do
		command -v "$cmd" >/dev/null 2>&1 || die "needs '${cmd}' on PATH"
	done
}

wrapper_up() {
	curl -fsS -o /dev/null --max-time 1 "http://127.0.0.1:${PORT}/" 2>/dev/null
}

# The window resolves loopback only, so a bundle from a bare `flutter build web`
# cannot fetch CanvasKit and stays white (2027-01-02).
web_ready() {
	[[ -f "${WEB_DIR}/index.html" ]] &&
		grep -q '"useLocalCanvasKit":true' "${WEB_DIR}/flutter_bootstrap.js" 2>/dev/null
}

# One hash over the given files and folders of the app.
sources() {
	(cd "$APP_DIR" && find "$@" -type f -print0 | LC_ALL=C sort -z |
		xargs -0 sha256sum | sha256sum | cut -c1-16)
}
web_sources() { sources lib web assets pubspec.yaml pubspec.lock; }
wrapper_sources() { sources lib bin/leetcode_guard_desktop.dart pubspec.yaml pubspec.lock; }

# Whether the build in folder $1 was made from sources $2.
fresh() { [[ "$(cat "$1/.sources" 2>/dev/null)" == "$2" ]]; }

# A build takes half a minute, and without a word the click looks lost.
say() {
	echo "$*"
	if command -v notify-send >/dev/null 2>&1; then
		notify-send -a LeetGuard LeetGuard "$*" 2>/dev/null || true
	fi
}

build_web() {
	require flutter
	# --no-web-resources-cdn: CanvasKit from disk, so an offline launch still
	# renders (and the window can reach nothing but loopback anyway).
	# --no-wasm-dry-run: a trial compile nobody reads, 40 s of CPU and more.
	(cd "$APP_DIR" && flutter build web --release --no-web-resources-cdn --no-wasm-dry-run)
}

build_wrapper() {
	require dart
	# `dart build cli`, not `dart compile exe`: a dependency has build hooks.
	# -t: bin/ holds several programs, and a call without it refuses.
	(cd "$APP_DIR" && dart build cli -t bin/leetcode_guard_desktop.dart -o build/cli)
}

# The old program would go on serving. Waits for its end: one on its way out
# can still answer wrapper_up, and then no new one starts.
stop_wrapper() {
	local _ old="^${WRAPPER} --serve-only"
	pkill -u "$UID" -f "$old" || return 0
	for _ in $(seq "$WAIT_TRIES"); do
		pgrep -u "$UID" -f "$old" >/dev/null || return 0
		sleep 0.1
	done
	die "the old wrapper does not stop"
}

# Builds what is missing or out of date. The stamp is taken before the build: a
# file saved meanwhile makes the next start build again.
build_outdated() {
	local web wrapper web_old=0 wrapper_old=0
	web="$(web_sources)"
	wrapper="$(wrapper_sources)"
	if ((REBUILD)) || ! web_ready || ! fresh "$WEB_DIR" "$web"; then web_old=1; fi
	if ((REBUILD)) || [[ ! -x $WRAPPER ]] || ! fresh "$WRAPPER_DIR" "$wrapper"; then
		wrapper_old=1
	fi
	((web_old || wrapper_old)) || return 0
	say "Building the app..."
	if ((web_old)); then
		if build_web && web_ready; then
			echo "$web" >"${WEB_DIR}/.sources"
		elif web_ready; then
			say "The web build failed: this window is an older one"
		else
			die "the web build failed"
		fi
	fi
	if ((wrapper_old)); then
		if build_wrapper; then
			echo "$wrapper" >"${WRAPPER_DIR}/.sources"
			stop_wrapper
		elif [[ -x $WRAPPER ]]; then
			say "The wrapper build failed: this window is an older one"
		else
			die "the wrapper build failed"
		fi
	fi
}

start_wrapper() {
	mkdir -p "$LOG_DIR"
	# cwd = APP_DIR: the wrapper finds build/web relative to it. setsid -f
	# detaches it, so closing the window or this script leaves it serving.
	(cd "$APP_DIR" && setsid -f "$WRAPPER" --serve-only "${WRAPPER_ARGS[@]}" \
		>>"${LOG_DIR}/wrapper.log" 2>&1 </dev/null)
	local _
	for _ in $(seq "$WAIT_TRIES"); do
		wrapper_up && return 0
		sleep 0.1
	done
	die "wrapper did not answer on :${PORT}; see ${LOG_DIR}/wrapper.log"
}

main() {
	require curl setsid
	mkdir -p "$LOG_DIR"
	# A second click waits for the build of the first. The lock is released
	# before the wrapper starts, which would hold it for days.
	exec 9>"${LOG_DIR}/build.lock"
	flock 9
	build_outdated 9>&-
	exec 9>&-
	wrapper_up || start_wrapper
	cd "$APP_DIR"
	exec "$WRAPPER" --window-only
}

while [[ $# -gt 0 ]]; do
	case $1 in
	--rebuild)
		REBUILD=1
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	--)
		shift
		WRAPPER_ARGS=("$@")
		break
		;;
	*)
		usage >&2
		exit 2
		;;
	esac
done

main
