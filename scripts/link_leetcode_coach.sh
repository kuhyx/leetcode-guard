#!/bin/bash

# ============================================================================
# Point the /leetcode skill and the coach's commands at this repo and at the
# live copy.
#
#   ~/.claude/skills/leetcode   -> <repo>/coach
#   ~/.local/bin/leetcode       -> <repo>/scripts/leetcode
#   ~/.local/bin/leetcode-coach -> ~/.local/lib/leetcode-guard/current/bin/leetcode-coach
#
# The skill texts name `leetcode-coach`; scripts/build_dart.sh makes it.
# $LEETCODE_COACH_DIR overrides the skill folder (tests).
#
# Called by install.sh after the build; idempotent. An existing symlink is
# repointed. A real directory at the skill path is replaced only when it is the
# pre-2026-10-23 skill (SKILL.md `name: leetcode` plus leetcode_repl.py): it is
# moved to ~/.claude/backups/, never inside ~/.claude/skills, where a backup
# would load as a second `leetcode` skill. Anything else in the way (an unknown
# directory, a regular file) is refused.
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly REPO_DIR
readonly COACH_DIR="${LEETCODE_COACH_DIR:-${REPO_DIR}/coach}"
readonly LAUNCHER="${REPO_DIR}/scripts/leetcode"
readonly PROGRAM="${HOME}/.local/lib/leetcode-guard/current/bin/leetcode-coach"
readonly SKILL_LINK="${HOME}/.claude/skills/leetcode"
readonly BIN_LINK="${HOME}/.local/bin/leetcode"
readonly PROGRAM_LINK="${HOME}/.local/bin/leetcode-coach"
readonly BACKUP_ROOT="${HOME}/.claude/backups"

log() { printf 'link_leetcode_coach: %s\n' "$1" >&2; }
fail() { printf 'link_leetcode_coach: FAILED -- %s\n' "$1" >&2; exit 1; }

is_old_skill_dir() {
    # The directory the coach came from: its SKILL.md names the skill and it
    # holds the Python REPL.
    local dir="$1"
    [[ -f "${dir}/leetcode_repl.py" ]] \
        && grep -qx 'name: leetcode' "${dir}/SKILL.md" 2>/dev/null
}

clear_path() {
    # Make `path` free for a symlink, or fail without touching anything.
    local path="$1" old_dir_ok="$2"
    if [[ -L "$path" || ! -e "$path" ]]; then
        return
    fi
    if [[ "$old_dir_ok" == "yes" && -d "$path" ]] && is_old_skill_dir "$path"; then
        local backup
        backup="${BACKUP_ROOT}/skill-leetcode-$(date +%Y%m%d-%H%M%S)"
        mkdir -p "$BACKUP_ROOT"
        mv "$path" "$backup"
        log "moved the old skill directory to $backup"
        return
    fi
    fail "$path exists and is not a symlink or the old leetcode skill; not replacing it"
}

link() {
    local target="$1" path="$2" old_dir_ok="$3"
    clear_path "$path" "$old_dir_ok"
    mkdir -p "$(dirname "$path")"
    # -n: replace a symlink to a directory instead of creating a link inside it.
    ln -sfn "$target" "$path"
    log "$path -> $target"
}

main() {
    [[ -f "${COACH_DIR}/SKILL.md" ]] || fail "no skill body at $COACH_DIR"
    [[ -x "$PROGRAM" ]] || fail "no program at $PROGRAM (build it first)"
    link "$COACH_DIR" "$SKILL_LINK" yes
    link "$LAUNCHER" "$BIN_LINK" no
    link "$PROGRAM" "$PROGRAM_LINK" no
}

main "$@"
