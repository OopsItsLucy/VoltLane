#!/usr/bin/env bash
# Build from the repository root or Android/. No credentials or car needed.
set -euo pipefail
cd "$(dirname "$0")"
repo="$(cd .. && pwd)"
for tool in node npm python3 go java; do
    command -v "$tool" >/dev/null || { echo "Missing tool $tool" >&2; exit 1; }
done
test -s "$repo/RenderSource/package-lock.json"
test -s "$repo/CommandSDK/go.mod"
(
    cd "$repo/RenderSource"
    npm ci --no-fund --no-audit --ignore-scripts
    npm run build
    npm test
)
node "$repo/Tests/Report.mjs"
python3 tools/studio.py
bash tools/native.sh
echo "Android assets and native bridge ready. Run ./gradlew :app:assembleDebug from Android/."
