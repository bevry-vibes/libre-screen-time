#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
MACOS_TCC_DIR=${MACOS_TCC_DIR:-$ROOT/../macos-tcc}
[ -x "$MACOS_TCC_DIR/scripts/embed-login-agent.sh" ] || {
	echo "missing macos-tcc at $MACOS_TCC_DIR; set MACOS_TCC_DIR" >&2
	exit 1
}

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
rm -f "$APP_DEST/Contents/Resources/com.bevry.libre-screen-time.login.plist"

"$MACOS_TCC_DIR/scripts/embed-login-agent.sh" "$APP_DEST" com.bevry.libre-screen-time.login

# Keep one macOS app bundle on disk: remove the Xcode product after staging it.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "$APP_SOURCE" >/dev/null 2>&1 || true
rm -rf "$APP_SOURCE"
echo "built: $APP_DEST"
