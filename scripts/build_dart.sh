#!/bin/bash
# ============================================================================
# build_dart.sh -- build the Dart guard and coach and put them in place as one
# copy.
#
# Usage: scripts/build_dart.sh [--force] [root]
#   root     where the copies live (default ~/.local/lib/leetcode-guard)
#   --force  build even when the current copy is made from the same files
#
# The result is <root>/<stamp>/{bin,cli,lock,hold,share} and the link
# <root>/current, which the systemd units and the coach's commands run. A copy and not app/build: a
# later build or `flutter clean` must not pull files away from a lock that is
# up, and a branch somebody checks out must not become the live guard.
#
# The stamp is a hash of the sources and of the Dart version, so a rerun with
# nothing new costs no build (a deploy has 60 s). The link moves in one step,
# after the whole copy is on the disk: a build that fails changes nothing.
# Old copies go, except the newest two and any that a process still runs.
#
# Test seams: BUILD_DART, BUILD_FLUTTER, BUILD_PROC_ROOT.
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_DIR
readonly APP_DIR="${REPO_DIR}/app"
readonly DART="${BUILD_DART:-dart}"
readonly FLUTTER="${BUILD_FLUTTER:-flutter}"
readonly PROC_ROOT="${BUILD_PROC_ROOT:-/proc}"
readonly SHARED=(curriculum.json delayed_checks.json)
# The coach's folder: its data, and the texts the programs read.
readonly COACH_DATA=(toolbox.json answer_key.json clusters.json)
readonly PROGRAMS=(leetcode_guard leetcode_guard_web leetcode_coach leetcode_guard_tray)
readonly KEEP=2

log() { printf 'build_dart: %s\n' "$1" >&2; }
fail() { printf 'build_dart: FAILED -- %s\n' "$1" >&2; exit 1; }

# One line per file, name and content, in a fixed order.
source_stamp() {
    {
        "$DART" --version 2>&1
        cd "$REPO_DIR"
        find app/lib app/bin app/linux app/pubspec.yaml app/pubspec.lock \
            scripts/build_dart.sh scripts/leetcode_guard_run.sh \
            scripts/leetcode_coach_run.sh coach \
            "${SHARED[@]/#/leetcode_guard/}" \
            -type f -not -path '*/ephemeral/*' -print0 \
            | LC_ALL=C sort -z | xargs -0 sha256sum
    } | sha256sum | cut -c1-16
}

# One build whose output is kept in $done/<name> once it succeeded: a pass that
# fails (a build that waited too long for its turn) leaves it, and the next pass
# over the same files builds only the rest.
keep_build() {
    local kept="$1" made="$2"
    shift 2
    [[ -d "$kept" ]] && return
    rm -rf -- "$made" "$kept.tmp"
    "$@" >&2 && cp -R "$made/." "$kept.tmp" && mv "$kept.tmp" "$kept"
}

build_programs() {
    local out="$1" done="$2" name
    cd "$APP_DIR"
    "$FLUTTER" pub get --offline --enforce-lockfile >&2 \
        || "$FLUTTER" pub get --enforce-lockfile >&2 \
        || fail "flutter pub get"
    mkdir -p "$done"
    # Side by side: one after the other they need over a minute on a laptop.
    local -a jobs=()
    # One call per program: with several in bin/, a call without -t refuses.
    for name in "${PROGRAMS[@]}"; do
        keep_build "$done/$name" "build/dart/$name" \
            "$DART" build cli -t "bin/$name.dart" -o "build/dart/$name" &
        jobs+=("$!:dart build cli bin/$name.dart")
    done
    keep_build "$done/hold" build/dart/hold \
        "$DART" build cli -t bin/exercise_hold.dart -o build/dart/hold &
    jobs+=("$!:dart build cli bin/exercise_hold.dart")
    keep_build "$done/lock" build/linux/x64/release/bundle \
        "$FLUTTER" build linux --release -t lib/lock/main.dart &
    jobs+=("$!:flutter build linux")
    # Every build ends before this one does: none may write on into a retry.
    local failed=""
    for name in "${jobs[@]}"; do
        wait "${name%%:*}" || failed="${failed:-${name#*:}}"
    done
    [[ -z "$failed" ]] || fail "$failed"

    mkdir -p "$out/bin" "$out/cli" "$out/hold" "$out/lock" "$out/share"
    for name in "${PROGRAMS[@]}"; do
        cp -R "$done/$name/bundle/." "$out/cli/"
    done
    cp -R "$done/hold/bundle/." "$out/hold/"
    cp -R "$done/lock/." "$out/lock/"
    cp "${SHARED[@]/#/${REPO_DIR}/leetcode_guard/}" \
        "${COACH_DATA[@]/#/${REPO_DIR}/coach/}" "${REPO_DIR}"/coach/*.md \
        "$out/share/"
    cp -R "${REPO_DIR}/coach/skeletons" "$out/share/"
    install -m 755 "${REPO_DIR}/scripts/leetcode_guard_run.sh" \
        "$out/bin/leetcode-guard"
    install -m 755 "${REPO_DIR}/scripts/leetcode_coach_run.sh" \
        "$out/bin/leetcode-coach"
}

# What systemd, the lock and the coach start or read must be there before the
# link moves.
check_copy() {
    local copy="$1" program data
    for program in bin/leetcode-guard cli/bin/leetcode_guard cli/bin/leetcode_guard_web \
        hold/bin/exercise_hold lock/leetcode_guard_lock \
        bin/leetcode-coach cli/bin/leetcode_coach cli/bin/leetcode_guard_tray; do
        [[ -x "$copy/$program" ]] || fail "the build made no $program"
    done
    for data in "${COACH_DATA[@]}" SKILL.md CLAUDE-post-mortem.md skeletons; do
        [[ -e "$copy/share/$data" ]] || fail "the build made no share/$data"
    done
}

in_use() {
    local copy="$1" link
    for link in "$PROC_ROOT"/[0-9]*/exe; do
        # A process that ended meanwhile, or another user's, has no answer.
        [[ "$(readlink "$link" 2>/dev/null || true)" == "$copy"/* ]] && return 0
    done
    return 1
}

drop_old_copies() {
    local root="$1" current copy kept=0
    current="$(readlink "$root/current")"
    while IFS= read -r copy; do
        [[ "$copy" == "$current" ]] && continue
        kept=$((kept + 1))
        ((kept < KEEP)) && continue
        in_use "$root/$copy" && { log "kept $copy: still running"; continue; }
        rm -rf -- "${root:?}/$copy"
        log "removed the old copy $copy"
    done < <(find "$root" -mindepth 1 -maxdepth 1 -type d -name '[0-9a-f]*' \
        -not -name '*.tmp' -printf '%T@ %f\n' | sort -rn | cut -d' ' -f2)
}

main() {
    local force=0 root="${HOME}/.local/lib/leetcode-guard" stamp current name
    if [[ "${1:-}" == --force ]]; then
        force=1
        shift
    fi
    if (($#)); then root="$1"; fi
    mkdir -p "$root"
    root="$(cd "$root" && pwd -P)"

    # Two builds at once would write into the same app/build.
    exec 9>"$root/.lock"
    flock 9

    stamp="$(source_stamp)"
    current="$(readlink "$root/current" 2>/dev/null || true)"
    if ((!force)) && [[ "${current%%.*}" == "$stamp" ]]; then
        log "nothing new since the copy $stamp -- build skipped"
        return
    fi
    rm -rf -- "$root"/*.tmp
    # A copy of these files may be running: never touch it, take a new name.
    name="$stamp"
    [[ -e "$root/$name" ]] && name="$stamp.$(date +%s)"
    # What a failed pass over these very files built is used again, unless forced.
    local done="${APP_DIR}/build/done/$stamp" old
    for old in "${APP_DIR}"/build/done/*; do
        if ((force)) || [[ "$old" != "$done" ]]; then rm -rf -- "$old"; fi
    done
    (build_programs "$root/$name.tmp" "$done")
    rm -rf -- "$done"
    check_copy "$root/$name.tmp"
    mv "$root/$name.tmp" "$root/$name"
    ln -sfn "$name" "$root/current.new"
    mv -T "$root/current.new" "$root/current"
    drop_old_copies "$root"
    log "live copy is $root/$name"
}

main "$@"
