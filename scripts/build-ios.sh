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

DEVICE="${DEVICE_ID:-}"
if [ -z "$DEVICE" ]; then
	DEVICE=$(xcrun devicectl list devices 2>/dev/null | awk '/available \(paired\)/ { for (i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) { print $i; exit } }')
fi

if [ -n "$TEAM" ]; then
	if [ -n "$DEVICE" ]; then
		DEST="platform=iOS,id=$DEVICE"
	else
		DEST='generic/platform=iOS'
	fi
	env -u LIBRARY_PATH -u LDFLAGS -u CPPFLAGS -u CGO_LDFLAGS -u CGO_CPPFLAGS \
		xcodebuild "${COMMON_ARGS[@]}" -configuration "$CONFIG" -derivedDataPath "$DERIVED" \
		-destination "$DEST" -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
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
	[ -n "$DEVICE" ] || { echo "no paired iPhone found; set DEVICE_ID" >&2; exit 1; }
	xcrun devicectl device install app --device "$DEVICE" "$APP"
	if ! LAUNCH_OUTPUT=$(xcrun devicectl device process launch --device "$DEVICE" com.bevry.libre-screen-time 2>&1); then
		printf '%s\n' "$LAUNCH_OUTPUT" >&2
		echo
		echo "The app is installed, but iOS did not launch it yet."
		if printf '%s' "$LAUNCH_OUTPUT" | grep -q 'Locked'; then
			echo "The iPhone is locked. Unlock it, then open Libre Screen Time from the home screen."
		else
			echo "On the iPhone, open Settings > General > VPN & Device Management (not the top-level Settings > VPN row)."
			echo "Tap the Apple Development certificate, tap Trust, allow the restart, then open Libre Screen Time."
		fi
		if [ "$MODE" = "device" ]; then
			echo "A free Personal Team build runs the app shell and Mac Sync."
		fi
	fi
fi
