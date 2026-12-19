#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

"$ROOT/scripts/build-cli.sh"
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

"$ROOT/scripts/sign.sh" "$APP_DEST"
echo "built: $APP_DEST"
