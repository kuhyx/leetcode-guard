#!/bin/bash
# ============================================================================
# install.sh -- install leetcode-guard for real use.
#
# The guard and the coach are Dart: scripts/build_dart.sh makes a copy of their
# programs under ~/.local/lib/leetcode-guard, and the systemd units run that
# copy. So does the tray, which i3 starts.
#
# Idempotent. Safe to re-run after any change. The build is skipped while the
# sources match; `--force` builds anyway.
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_DIR
readonly SYSTEM_PYTHON="${INSTALL_PYTHON:-/usr/bin/python3}"  # seam for tests only
readonly UNIT_DIR="${HOME}/.config/systemd/user"
readonly HMAC_KEY="/etc/workout-locker/hmac.key"
# What the units run. The build command is a seam for tests only.
readonly GUARD_LIVE="${HOME}/.local/lib/leetcode-guard/current"
readonly GUARD_BUILD="${INSTALL_BUILD:-${REPO_DIR}/scripts/build_dart.sh}"

log() { printf 'install: %s\n' "$1" >&2; }
fail() { printf 'install: FAILED -- %s\n' "$1" >&2; exit 1; }

build_guard() {
    local -a force=()
    [[ "${INSTALL_FORCE:-0}" == 1 ]] && force=(--force)
    "$GUARD_BUILD" "${force[@]}" || fail "the Dart programs did not build"
    # The same command by hand as in the units.
    mkdir -p "${HOME}/.local/bin"
    ln -sfn "$GUARD_LIVE/bin/leetcode-guard" "${HOME}/.local/bin/leetcode-guard"
}

ensure_hmac_key() {
    # Shared with the sibling lockers on purpose -- one key, one place.
    if [[ -r "$HMAC_KEY" ]]; then
        log "HMAC key present and readable at $HMAC_KEY"
        return
    fi
    if [[ -e "$HMAC_KEY" ]]; then
        fail "$HMAC_KEY exists but is not readable -- ledger integrity would be off"
    fi
    log "no HMAC key at $HMAC_KEY"
    log "  ledger entries will be unsigned until one exists."
    log "  create it with: sudo install -d -m 755 /etc/workout-locker &&"
    log "    sudo $SYSTEM_PYTHON -c \\"
    log "      'from gatelock.log_integrity import generate_hmac_key; generate_hmac_key()'"
}

install_units() {
    log "installing systemd user units into $UNIT_DIR"
    mkdir -p "$UNIT_DIR"
    install -m 644 "$REPO_DIR/leetcode-guard.service" "$UNIT_DIR/"
    install -m 644 "$REPO_DIR/leetcode-guard.timer" "$UNIT_DIR/"
    install -m 644 "$REPO_DIR/leetcode-guard-web.service" "$UNIT_DIR/"
    install -m 644 "$REPO_DIR/leetcode-guard-harvest.service" "$UNIT_DIR/"
    install -m 644 "$REPO_DIR/leetcode-guard-harvest.timer" "$UNIT_DIR/"
    install -m 644 "$REPO_DIR/leetcode-guard-snapshot.service" "$UNIT_DIR/"
    install -m 644 "$REPO_DIR/leetcode-guard-snapshot.path" "$UNIT_DIR/"
    systemctl --user daemon-reload
    systemctl --user enable --now leetcode-guard.timer
    # Enabled, not started: the service arms on the next login (and on every
    # timer slot). Starting it here would lock the screen of whoever is
    # running the installer.
    systemctl --user enable leetcode-guard.service
    # The status API is what steam-backlog-enforcer falls back to when it
    # cannot read the ledger directly; it must be up whenever the user is.
    systemctl --user enable --now leetcode-guard-web.service
    # Credits solves made while no lock window is up (the lock's own poll loop
    # only runs inside a window). Timer only: the service is a oneshot.
    systemctl --user enable --now leetcode-guard-harvest.timer
    # Re-exports the status snapshot as soon as the tutor's review queue or
    # phase changes, so the status app's review row never lags a review.
    systemctl --user enable --now leetcode-guard-snapshot.path
    log "service enabled at login; timer enabled; next timer run:"
    systemctl --user list-timers leetcode-guard.timer leetcode-guard-harvest.timer --no-pager || true
    systemctl --user --no-pager --lines=0 status leetcode-guard-web.service || true
}

install_coach_relay() {
    # The app's guided coaching (DOCS-coach-relay.md): the desktop reaches it
    # on 127.0.0.1:8777, the phone through RTDB. The unit runs the built
    # program, so that is what has to be there.
    log "installing the coach relay (leetcode-coach-relay.service)"
    [[ -x "$GUARD_LIVE/bin/leetcode-coach" ]] \
        || fail "no coach program at $GUARD_LIVE/bin/leetcode-coach"
    mkdir -p "$UNIT_DIR"
    install -m 644 "$REPO_DIR/leetcode-coach-relay.service" "$UNIT_DIR/"
    systemctl --user daemon-reload
    # restart, not just start: an already-running relay must pick up new code.
    systemctl --user enable leetcode-coach-relay.service
    systemctl --user restart leetcode-coach-relay.service
    systemctl --user --no-pager --lines=0 status leetcode-coach-relay.service || true
}

install_tray() {
    # i3 starts the tray at login. The Python tray that it took the place of
    # stays in ~/.config/i3/scripts: its line in the config is the way back.
    local i3_config="${HOME}/.config/i3/config"
    local exec_line="exec --no-startup-id ${GUARD_LIVE}/cli/bin/leetcode_guard_tray"
    if [[ ! -f "$i3_config" ]]; then
        log "no i3 config: the tray is not started at login"
    elif grep -qF "$exec_line" "$i3_config"; then
        log "tray already in $i3_config"
    elif grep -q '^exec .*leetcode_guard_tray\.py' "$i3_config"; then
        # --follow-symlinks: the config may be a link into a checkout.
        sed -i --follow-symlinks \
            "s#^exec .*leetcode_guard_tray\.py.*#${exec_line}#" "$i3_config"
        log "the tray in $i3_config is the Dart one now"
    else
        {
            printf '\n# leetcode-guard status tray. Left-click opens the status app\n'
            printf '# (app/tool/leetcode_guard_app.sh); right-click gives refresh and quit.\n'
            printf '%s\n' "$exec_line"
        } >> "$i3_config"
        log "added the tray to $i3_config -- reload i3 (\$mod+Shift+r) to start it"
    fi
}

main() {
    if [[ "${1:-}" == "--force" ]]; then
        export INSTALL_FORCE=1
    elif (($#)); then
        fail "unknown argument '$1' (the only one is --force)"
    fi
    build_guard
    # The /leetcode skill, the `leetcode` command and `leetcode-coach`, which
    # the skill texts and the Stop hook in ~/.claude/hooks run; after
    # build_guard, which makes the program.
    "${REPO_DIR}/scripts/link_leetcode_coach.sh"
    ensure_hmac_key
    install_units
    install_coach_relay
    install_tray
    "${REPO_DIR}/scripts/install_nudge_extension.sh"
    log "done. Try: leetcode-guard --check"
}

# Sourced by run.sh for the build step alone; executed, it installs all.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
