#!/bin/bash
set -eu

# Build the iOS app and its two Screen Time extensions without signing by default.
# Use --device to build for a physical device; signing needs your Apple Developer team.
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

MODE=simulator
if [ "${1:-}" = "--device" ]; then
	MODE=device
fi

xcodegen generate

COMMON_ARGS=(
	-project OpenScreenTime.xcodeproj
	-scheme OpenScreenTimeIOS
	-configuration Debug
)

if [ "$MODE" = "simulator" ]; then
	DERIVED=build/DerivedData-iOS-sim
	DEST='generic/platform=iOS Simulator'
	EXTRA=(ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO)
else
	DERIVED=build/DerivedData-iOS-dev
	DEST='generic/platform=iOS'
	if [ -n "${DEVELOPMENT_TEAM:-}" ]; then
		EXTRA=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CODE_SIGN_STYLE=Automatic)
	else
		EXTRA=(CODE_SIGNING_ALLOWED=NO CODE_SIGN_ENTITLEMENTS="")
		echo "warning: DEVELOPMENT_TEAM is not set; building unsigned without entitlements" >&2
	fi
fi

env -u LIBRARY_PATH -u LDFLAGS -u CPPFLAGS -u CGO_LDFLAGS -u CGO_CPPFLAGS \
	xcodebuild "${COMMON_ARGS[@]}" -derivedDataPath "$DERIVED" -destination "$DEST" "${EXTRA[@]}" build

echo "built iOS app in $ROOT/$DERIVED/Build/Products"
