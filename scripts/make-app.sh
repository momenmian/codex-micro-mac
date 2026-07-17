#!/bin/bash
# Assembles CodexMicroPanel.app from the SwiftPM release build.
# Usage: scripts/make-app.sh [debug|release]
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/CodexMicroPanel.app"

cd "$ROOT"
swift build -c "$CONFIG"

BIN="$(swift build -c "$CONFIG" --show-bin-path)/CodexMicroPanel"
BUNDLE_RES="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CodexMicroPanel"
# Copy SPM resource bundles (KeyboardShortcuts localizations, etc.)
find "$BUNDLE_RES" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/Contents/Resources/" \;
cp "$ROOT/scripts/Info.plist" "$APP/Contents/Info.plist"

codesign --force --sign - --options runtime "$APP" 2>/dev/null || codesign --force --sign - "$APP"
echo "Built $APP"
