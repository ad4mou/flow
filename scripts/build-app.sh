#!/bin/zsh
# Builds Flow.app into ./build and signs it.
#
# Usage: scripts/build-app.sh [debug|release]   (default: release)
#
# Signing uses your "Apple Development" certificate if you have one, so macOS
# remembers the "Flow wants to control Music" permission across rebuilds.
# Override with SIGN_IDENTITY="…" or SIGN_IDENTITY="-" for ad-hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/Flow.app"

swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Flow"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Flow"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep -m1 'Apple Development' | sed -E 's/.*"(.*)"/\1/' || true)}"
IDENTITY="${IDENTITY:--}"
codesign --force --options runtime --entitlements Resources/Flow.entitlements --sign "$IDENTITY" "$APP"
echo "Built $APP (signed with: $IDENTITY)"
