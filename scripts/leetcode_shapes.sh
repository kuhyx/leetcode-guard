#!/bin/bash
# ============================================================================
# leetcode_shapes.sh -- asks the real LeetCode whether its answers still have
# the shape our tests claim (app/tool/leetcode_shapes.dart says what and why).
#
# Needs the network. Ends with 1 only when LeetCode itself has changed.
# ============================================================================

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../app"
exec dart run tool/leetcode_shapes.dart
