#!/bin/bash
# Builds the public browser version into app/build/site (~/src/utils/site_app).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../app"
flutter pub get
flutter build web --release --csp --no-web-resources-cdn --no-source-maps --no-wasm-dry-run \
    --base-href "${SITE_BASE:-/apps/leetcode-guard/}" -t lib/site/main.dart \
    -o build/site

# The stock page describes the desktop's read-only view.
sed -i \
    -e 's|LeetGuard: read-only view of the leetcode-guard status snapshot\.|Log LeetCode solves, pay each day with them and see your debt and pace. Kept in your browser.|' \
    build/site/index.html

# --no-source-maps still ships flutter.js.map, and the publisher refuses maps.
find build/site -name '*.map' -delete
