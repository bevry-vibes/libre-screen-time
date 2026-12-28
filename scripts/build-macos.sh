#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

"$ROOT/scripts/build-cli.sh"
swift build -c release --product libre-screen-time-login
xcodegen generate

env -u LIBRARY_PATH -u LDFLAGS -u CPPFLAGS -u CGO_LDFLAGS -u CGO_CPPFLAGS \
	xcodebuild \
	-project LibreScreenTime.xcodeproj \
	-scheme LibreScreenTimeMac \
	-configuration Release \
	-derivedDataPath build/DerivedData \
	-destination 'platform=macOS' \
	build

APP_SOURCE="build/DerivedData/Build/Products/Release/Libre Screen Time.app"
APP_DEST="$ROOT/build/Libre Screen Time.app"
rm -rf "$APP_DEST"
ditto "$APP_SOURCE" "$APP_DEST"
mkdir -p "$APP_DEST/Contents/Helpers"
rm -f "$APP_DEST/Contents/Helpers/libre-screen-time"
cp "$ROOT/build/libre-screen-time" "$APP_DEST/Contents/Helpers/libre-screen-time"
chmod +x "$APP_DEST/Contents/Helpers/libre-screen-time"
cp "$ROOT/.build/release/libre-screen-time-login" "$APP_DEST/Contents/Helpers/libre-screen-time-login"
chmod +x "$APP_DEST/Contents/Helpers/libre-screen-time-login"

mkdir -p "$APP_DEST/Contents/Library/LaunchAgents"
cp "$ROOT/Apps/MacOS/LaunchAgents/com.bevry.libre-screen-time.login.plist" "$APP_DEST/Contents/Library/LaunchAgents/com.bevry.libre-screen-time.login.plist"

"$ROOT/scripts/sign.sh" "$APP_DEST"

# Keep one macOS app bundle on disk: remove the Xcode product after staging it.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "$APP_SOURCE" >/dev/null 2>&1 || true
rm -rf "$APP_SOURCE"
echo "built: $APP_DEST"
