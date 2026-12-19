#!/bin/bash
set -eu

# Build the iOS app and its two Screen Time extensions.
# Default: simulator build without signing.
# --device: Debug build with sideload entitlements (works with a free Personal Team when signing is available).
# --family-controls: Release build with Family Controls entitlements (needs a paid Apple Developer Program team).
# --install: install and launch the device build on the connected iPhone (needs --device or --family-controls).
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

MODE=simulator
INSTALL=no
for arg in "$@"; do
	case "$arg" in
	--device) MODE=device ;;
	--family-controls) MODE=family-controls ;;
	--install) INSTALL=yes ;;
	*) echo "unknown option: $arg" >&2; exit 2 ;;
	esac
done

xcodegen generate

COMMON_ARGS=(
	-project LibreScreenTime.xcodeproj
	-scheme LibreScreenTimeIOS
)

if [ "$MODE" = "simulator" ]; then
	env -u LIBRARY_PATH -u LDFLAGS -u CPPFLAGS -u CGO_LDFLAGS -u CGO_CPPFLAGS \
		xcodebuild "${COMMON_ARGS[@]}" -configuration Debug -derivedDataPath build/DerivedData-iOS-sim \
		-destination 'generic/platform=iOS Simulator' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build
	echo "built iOS simulator app in $ROOT/build/DerivedData-iOS-sim/Build/Products"
	exit 0
fi

TEAM="${DEVELOPMENT_TEAM:-}"
if [ -z "$TEAM" ]; then
	TEAM=$(security find-certificate -c "Apple Development" -p 2>/dev/null | openssl x509 -noout -subject -nameopt sep_multiline 2>/dev/null | awk -F= '/^[[:space:]]*OU=/{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit}' || true)
fi

if [ "$MODE" = "family-controls" ]; then
	CONFIG=Release
	DERIVED=build/DerivedData-iOS-family
else
	CONFIG=Debug
	DERIVED=build/DerivedData-iOS-dev
fi

if [ -n "$TEAM" ]; then
	env -u LIBRARY_PATH -u LDFLAGS -u CPPFLAGS -u CGO_LDFLAGS -u CGO_CPPFLAGS \
		xcodebuild "${COMMON_ARGS[@]}" -configuration "$CONFIG" -derivedDataPath "$DERIVED" \
		-destination 'generic/platform=iOS' -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
		DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic build
	PRODUCT_DIR="$ROOT/$DERIVED/Build/Products/$CONFIG-iphoneos"
else
	echo "warning: no Apple Development team found; building unsigned without entitlements" >&2
	env -u LIBRARY_PATH -u LDFLAGS -u CPPFLAGS -u CGO_LDFLAGS -u CGO_CPPFLAGS \
		xcodebuild "${COMMON_ARGS[@]}" -configuration "$CONFIG" -derivedDataPath "$DERIVED" \
		-destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO CODE_SIGN_ENTITLEMENTS="" build
	PRODUCT_DIR="$ROOT/$DERIVED/Build/Products/$CONFIG-iphoneos"
	INSTALL=no
fi

echo "built iOS app: $PRODUCT_DIR/Libre Screen Time.app"

if [ "$INSTALL" = yes ]; then
	APP="$PRODUCT_DIR/Libre Screen Time.app"
	DEVICE="${DEVICE_ID:-}"
	if [ -z "$DEVICE" ]; then
		DEVICE=$(xcrun devicectl list devices 2>/dev/null | awk '/available \(paired\)/ { for (i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) { print $i; exit } }')
	fi
	[ -n "$DEVICE" ] || { echo "no paired iPhone found; set DEVICE_ID" >&2; exit 1; }
	xcrun devicectl device install app --device "$DEVICE" "$APP"
	xcrun devicectl device process launch --device "$DEVICE" com.bevry.libre-screen-time || true
fi
