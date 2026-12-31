#!/bin/zsh
# Builds the Flow installer people can download: a universal app (Apple Silicon
# and Intel), signed with Developer ID, notarized by Apple, inside a DMG.
#
# Usage: scripts/release.sh      → build/release/Flow.dmg
#
# Only the maintainer needs this. It requires a "Developer ID Application"
# certificate and a saved notarization login:
#   xcrun notarytool store-credentials "mac-apps" --team-id TEAM --apple-id EMAIL
# Override the login's name with NOTARY_PROFILE="…".
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-mac-apps}"
OUT=build/release
APP="$OUT/dmg/Flow.app"
DMG="$OUT/Flow.dmg"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep -m1 'Developer ID Application' | sed -E 's/.*"(.*)"/\1/' || true)}"
[[ -n "$IDENTITY" ]] || { echo "No Developer ID Application certificate found." >&2; exit 1; }

# Sends a file to Apple and fails unless it is accepted.
notarize() {
  local result id state
  result="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --output-format json)"
  id="$(plutil -extract id raw - <<<"$result")"
  state="$(plutil -extract status raw - <<<"$result")"
  echo "Apple: $state ($1, $id)"
  if [[ "$state" != Accepted ]]; then
    xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2
    return 1
  fi
}

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Flow"

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Flow"
strip -S "$APP/Contents/MacOS/Flow"   # drops debug info, including local file paths
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --options runtime --timestamp --entitlements Resources/Flow.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"

# Approve the app itself first, so it also opens offline once copied out.
ditto -c -k --keepParent "$APP" "$OUT/Flow.zip"
notarize "$OUT/Flow.zip"
xcrun stapler staple -q "$APP"
rm "$OUT/Flow.zip"

ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -quiet -volname Flow -srcfolder "$OUT/dmg" -format UDZO "$DMG"
codesign --timestamp --sign "$IDENTITY" "$DMG"
notarize "$DMG"
xcrun stapler staple -q "$DMG"
rm -rf "$OUT/dmg"

spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "Ready: $DMG"
