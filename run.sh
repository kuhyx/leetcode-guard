#!/bin/bash
# ============================================================================
# run.sh -- install leetcode-guard's dependencies, show the gate status, then
# open the status app window.
#
# Usage: ./run.sh [--no-install] [--no-gui] [--status options...]
#   --no-install   skip the dependency step
#   --no-gui       print the status only; open no window
#   anything else  is passed to `leetcode-guard --status`
#                  (e.g. --by 31.12.2026, --goal Easy=900)
# Exit: --status's own code -- 0 unlocked, 1 locked, 2 cannot verify.
#
# The dependency step is install.sh's own functions (sourced, not copied):
# the Dart guard's copy, the editable pip install into the system python's
# user site (the coach reads the ledger through it), the editable-gatelock
# restore, and the import check with /usr/bin/python3.
# systemd units, the coach relay and the tray are install.sh's job alone.
#
# The window is app/tool/leetcode_guard_app.sh (the tray's left click),
# started detached so this script returns. An open window is raised instead
# of opening a second one. No X display: the window is skipped with a note.
# ============================================================================

set -euo pipefail

RUN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly RUN_DIR
# seam for tests only
readonly APP_LAUNCHER="${RUN_APP_LAUNCHER:-${RUN_DIR}/app/tool/leetcode_guard_app.sh}"
readonly APP_WM_CLASS="leetcode-guard-app"
readonly APP_LOG="${XDG_STATE_HOME:-${HOME}/.local/state}/leetcode-guard-app/run.log"

# shellcheck source=install.sh
source "${RUN_DIR}/install.sh"

install_dependencies() {
    build_guard
    install_package
    preserve_editable gatelock "$GATELOCK_SRC"
    preserve_editable leetcode_coach "$COACH_SRC"
    verify_imports
}

open_app() {
    if [[ -z "${DISPLAY:-}" ]]; then
        echo "app: no X display -- window not opened (run ${APP_LAUNCHER} there)"
        return 0
    fi
    if command -v wmctrl >/dev/null 2>&1 && wmctrl -x -a "$APP_WM_CLASS" 2>/dev/null; then
        echo "app: window already open -- raised it"
        return 0
    fi
    mkdir -p "$(dirname "$APP_LOG")"
    setsid -f "$APP_LAUNCHER" >>"$APP_LOG" 2>&1 </dev/null
    echo "app: opening the status window (log: ${APP_LOG})"
}

main_run() {
    local install=1 gui=1 status=0
    local -a status_args=()
    local arg
    for arg in "$@"; do
        case "$arg" in
        --no-install) install=0 ;;
        --no-gui) gui=0 ;;
        *) status_args+=("$arg") ;;
        esac
    done
    if ((install)); then
        install_dependencies
    fi
    "$GUARD_LIVE/bin/leetcode-guard" --status "${status_args[@]}" || status=$?
    if ((gui)); then
        open_app
    fi
    return "$status"
}

main_run "$@"
