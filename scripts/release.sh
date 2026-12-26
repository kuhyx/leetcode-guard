#!/bin/bash
# release.sh -- ship one commit of origin/main to both: the PC lock (deploy.sh)
# and the phone app (the app store builds the last pushed commit, and skips it
# when the shelf already has it). The PC goes first: a failed deploy ships
# nothing to the phone. Arguments go to deploy.sh.
# Test seam: RELEASE_STORE.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly STORE="${RELEASE_STORE:-${HOME}/src/app-store/scripts/store.sh}"

"$here/deploy.sh" "$@"
"$STORE" release-all com.kuhy.leetcode_guard --detach
