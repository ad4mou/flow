#!/bin/zsh
# Builds Flow.app into ./build and signs it.
#
# Usage: scripts/build-app.sh [debug|release] [install]   (default: release)
#
# "install" also copies the app to /Applications, where Raycast, Alfred,
# Spotlight and Launchpad find it, and makes that copy the one macOS opens
# for flow:// links.
#
# Signing uses your "Apple Development" certificate if you have one, so macOS
# remembers the "Flow wants to control Music" permission across rebuilds.
# Override with SIGN_IDENTITY="…" or SIGN_IDENTITY="-" for ad-hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG=release
INSTALL=0
for arg in "$@"; do
  case "$arg" in
    debug|release) CONFIG="$arg" ;;
    install) INSTALL=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done
APP="build/Flow.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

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

if (( INSTALL )); then
  DEST=/Applications/Flow.app
  [[ -w /Applications ]] || DEST="$HOME/Applications/Flow.app"
  mkdir -p "$(dirname "$DEST")"
  # Quit the running copy so the new one starts fresh.
  if pgrep -xq Flow; then osascript -e 'quit app id "com.adamdamou.flow"' 2>/dev/null || pkill -x Flow || true; sleep 1; fi
  rm -rf "$DEST"
  ditto "$APP" "$DEST"
  # Only the installed copy should show up in launchers and open flow:// links.
  "$LSREGISTER" -u "$PWD/$APP" 2>/dev/null || true
  "$LSREGISTER" -f "$DEST"
  echo "Installed $DEST"
fi
