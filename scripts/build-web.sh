#!/usr/bin/env bash
# Builds the Flutter web app and publishes it into backend/public/app (served at /app/).
#
# Every build gets a unique id, compiled into the app (APP_BUILD_ID) and written to
# /app/build.json. Open copies of the app compare the two and reload into the new build.
#
# Usage: scripts/build-web.sh [build-id]
# Extra flutter arguments can be passed in FLUTTER_WEB_ARGS (e.g. a local API_BASE_URL).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_ID="${1:-$(cd "$ROOT" && git rev-parse --short HEAD)-$(date -u +%Y%m%d%H%M%S)}"
OUT="$ROOT/backend/public/app"

echo "Building web app $BUILD_ID"
cd "$ROOT/mobile"
# shellcheck disable=SC2086
flutter build web --release --base-href /app/ --dart-define=APP_BUILD_ID="$BUILD_ID" ${FLUTTER_WEB_ARGS:-}

printf '{"build_id":"%s","built_at":"%s"}\n' "$BUILD_ID" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > build/web/build.json

# Copy over the published files (router.php and other server-only files there are kept).
mkdir -p "$OUT"
cp -r build/web/. "$OUT/"
echo "Published to backend/public/app (build $BUILD_ID)"
