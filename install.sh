#!/bin/bash
# ============================================================================
# install.sh -- install leetcode-guard for real use.
#
# The guard is Dart: scripts/build_dart.sh makes a copy of its programs under
# ~/.local/lib/leetcode-guard, and the systemd units run that copy.
#
# The Python package goes into the SYSTEM python's user site-packages, not a
# venv: the coach (relay, `leetcode` command, Stop hook) and focus_project
# still import it from there. Testing in a dev venv and shipping to
# /usr/bin/python3 is how diet_guard was silently dead for three days, so the
# imports are verified with that exact interpreter.
#
# Idempotent. Safe to re-run after any change. The build is skipped while the
# sources match, the system-python pip while its stamp matches, and the MCP
# venv setup (scripts/setup_mcp.sh, same idea) runs beside them
# (scripts/install_mcp_phase.sh). `--force` redoes all three whatever the
# stamps say.
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_DIR
readonly SYSTEM_PYTHON="${INSTALL_PYTHON:-/usr/bin/python3}"  # seam for tests only
readonly UNIT_DIR="${HOME}/.config/systemd/user"
readonly HMAC_KEY="/etc/workout-locker/hmac.key"
readonly GATELOCK_SRC="${HOME}/src/utils/gatelock"
readonly COACH_SRC="${HOME}/src/utils/leetcode_coach"
readonly RUNTIME_IMPORTS="import leetcode_guard, leetcode_coach, gatelock, crdt_sync, nacl, argon2, sickdays, focus_project, kuhy_credit, requests, genanki"
# What the units run. The build command is a seam for tests only.
readonly GUARD_LIVE="${HOME}/.local/lib/leetcode-guard/current"
readonly GUARD_BUILD="${INSTALL_BUILD:-${REPO_DIR}/scripts/build_dart.sh}"
# What the last verified install was made from. The install is editable, so
# code edits never need it; only pyproject.toml or a moved repo does, and
# redoing it re-cloned the utils monorepo once per git pin on every deploy.
readonly INSTALL_STAMP="${XDG_STATE_HOME:-${HOME}/.local/state}/leetcode-guard/install.sha256"

log() { printf 'install: %s\n' "$1" >&2; }
fail() { printf 'install: FAILED -- %s\n' "$1" >&2; exit 1; }

# shellcheck source=scripts/install_mcp_phase.sh
source "${REPO_DIR}/scripts/install_mcp_phase.sh"

# The user site is shared with every other locker's install: if one of them
# swapped a dependency since our last install, the listing differs and our
# pins go back in, as they did when every deploy reinstalled.
install_key() {
    {
        printf '%s\n' "$REPO_DIR"
        cat "$REPO_DIR/pyproject.toml" 2>/dev/null || true
        "$SYSTEM_PYTHON" -m pip list --user --format=freeze 2>/dev/null || true
    } | sha256sum | cut -d' ' -f1
}

build_guard() {
    local -a force=()
    [[ "${INSTALL_FORCE:-0}" == 1 ]] && force=(--force)
    "$GUARD_BUILD" "${force[@]}" || fail "the Dart guard did not build"
    # The same command by hand as in the units.
    mkdir -p "${HOME}/.local/bin"
    ln -sfn "$GUARD_LIVE/bin/leetcode-guard" "${HOME}/.local/bin/leetcode-guard"
}

install_package() {
    # Imports must still resolve: the stamp never vouches for a broken site.
    if [[ "${INSTALL_FORCE:-0}" != 1 && -f "$INSTALL_STAMP" \
        && "$(cat "$INSTALL_STAMP")" == "$(install_key)" ]] \
        && "$SYSTEM_PYTHON" -c "$RUNTIME_IMPORTS" >/dev/null 2>&1; then
        log "pyproject.toml unchanged since the last verified install -- pip skipped"
        return
    fi
    rm -f -- "$INSTALL_STAMP"
    log "installing into the system python's user site-packages"
    "$SYSTEM_PYTHON" -m pip install --user --break-system-packages -e "$REPO_DIR" \
        || fail "pip install"
}

preserve_editable() {
    # `pip install -e .` resolves our pinned `<name> @ git+...` dependencies
    # and installs them NON-editably, silently replacing an editable install
    # pointing at ~/src/utils/<name>. That breaks live editing across every
    # consumer (gatelock: all four lockers; leetcode_coach: the relay, the
    # Stop hook, the `leetcode` command), and it is invisible until someone
    # edits the library and wonders why nothing changed. Caught twice by hand
    # for gatelock; now handled here for both.
    local module="$1" src="$2"
    if [[ ! -d "$src" ]]; then
        return
    fi
    drop_shadow_dir "$module"
    local resolved
    resolved="$(cd / && "$SYSTEM_PYTHON" -P -c "import $module; print($module.__file__)" 2>/dev/null || true)"
    if [[ "$resolved" == "$src"* ]]; then
        log "$module is still editable ($src)"
        return
    fi
    log "restoring the editable $module install at $src"
    "$SYSTEM_PYTHON" -m pip install --user --break-system-packages -q --no-deps -e "$src" \
        || fail "could not restore the editable $module"
    drop_shadow_dir "$module"
}

drop_shadow_dir() {
    # pip's uninstall of a non-editable copy can leave an empty <module>/ dir
    # (only __pycache__) in user site. As a namespace package it shadows the
    # editable finder: `import gatelock` succeeds but has no members, so
    # verify_imports passes while every lock and harvest run dies on import
    # (2026-11-11). Remove it only when it holds no source files.
    local dir
    dir="$("$SYSTEM_PYTHON" -m site --user-site)/$1"
    if [[ -d "$dir" && -z "$(find "$dir" -type f -not -path '*/__pycache__/*' -print -quit)" ]]; then
        log "removing empty shadow dir $dir"
        rm -rf "$dir"
    fi
}

verify_imports() {
    # The check that matters: every runtime dependency must resolve for the
    # interpreter systemd will launch, not for whatever is on $PATH now.
    log "verifying imports with $SYSTEM_PYTHON"
    "$SYSTEM_PYTHON" -c "$RUNTIME_IMPORTS; print('imports OK')" \
        || fail "a runtime dependency is missing from the system python"
    mkdir -p "$(dirname "$INSTALL_STAMP")"
    install_key >"$INSTALL_STAMP"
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
    # on 127.0.0.1:8777, the phone through RTDB. Import-checked with the
    # interpreter the unit runs, for the same reason as verify_imports.
    log "installing the coach relay (leetcode-coach-relay.service)"
    "$SYSTEM_PYTHON" -c 'import leetcode_coach.relay' \
        || fail "leetcode_coach.relay does not import with $SYSTEM_PYTHON"
    mkdir -p "$UNIT_DIR"
    install -m 644 "$REPO_DIR/leetcode-coach-relay.service" "$UNIT_DIR/"
    systemctl --user daemon-reload
    # restart, not just start: an already-running relay must pick up new code.
    systemctl --user enable leetcode-coach-relay.service
    systemctl --user restart leetcode-coach-relay.service
    systemctl --user --no-pager --lines=0 status leetcode-coach-relay.service || true
}

install_tray() {
    # i3 launches the tray from ~/.config/i3/scripts (screen-locker's lives
    # there too). Copied rather than symlinked, matching how the sibling
    # units are installed.
    local dest="${HOME}/.config/i3/scripts"
    mkdir -p "$dest"
    install -m 755 "$REPO_DIR/scripts/leetcode_guard_tray.py" "$dest/"
    log "tray installed to $dest/leetcode_guard_tray.py"

    local i3_config="${HOME}/.config/i3/config"
    local exec_line="exec --no-startup-id /usr/bin/python3 $dest/leetcode_guard_tray.py"
    if [[ -f "$i3_config" ]] && ! grep -qF "leetcode_guard_tray.py" "$i3_config"; then
        {
            printf '\n# leetcode-guard status tray. Left-click opens the status app\n'
            printf '# (app/tool/leetcode_guard_app.sh); right-click gives refresh and quit.\n'
            printf '%s\n' "$exec_line"
        } >> "$i3_config"
        log "added the tray to $i3_config -- reload i3 (\$mod+Shift+r) to start it"
    else
        log "tray already referenced in $i3_config (or no i3 config found)"
    fi
}

# pip clones the whole kuhyx/utils monorepo (~125 MB) once per pinned git+
# dependency into TMPDIR, here and in the MCP venv setup. /tmp is a tmpfs other
# jobs fill: on 2026-11-21 the seventh clone hit "unable to write file" and the
# deploy failed. So the install runs with a disk-backed TMPDIR, removed on exit.
use_disk_tmpdir() {
    local base="${XDG_CACHE_HOME:-${HOME}/.cache}"
    mkdir -p "$base"
    INSTALL_TMPDIR="$(mktemp -d "$base/leetcode-guard-install.XXXXXX")"
    trap cleanup EXIT
    export TMPDIR="$INSTALL_TMPDIR"
}

main() {
    if [[ "${1:-}" == "--force" ]]; then
        export INSTALL_FORCE=1
    elif (($#)); then
        fail "unknown argument '$1' (the only one is --force)"
    fi
    use_disk_tmpdir
    start_mcp_setup
    build_guard
    install_package
    preserve_editable gatelock "$GATELOCK_SRC"
    preserve_editable leetcode_coach "$COACH_SRC"
    verify_imports
    # The /leetcode skill and the `leetcode` command live in the leetcode_coach
    # package (~/src/utils/leetcode_coach, a pinned dependency);
    # after verify_imports, because the Stop-hook shim in ~/.claude/hooks runs
    # `/usr/bin/python3 -P -m leetcode_coach.stop_gate` and needs the import.
    "${REPO_DIR}/scripts/link_leetcode_coach.sh"
    ensure_hmac_key
    install_units
    install_coach_relay
    install_tray
    "${REPO_DIR}/scripts/install_nudge_extension.sh"
    finish_mcp_setup
    log "done. Try: leetcode-guard --check"
}

# Sourced by run.sh for the dependency steps alone; executed, it installs all.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
