#!/bin/bash
set -eu

# Sign an app bundle with the shared Bevry self-signed identity.
# A stable identity keeps the Files & Folders folder grant valid across rebuilds.
APP=${1:?usage: sign.sh <path/to/App.app>}
IDENTITY=${BEVRY_SIGN_IDENTITY:-}

if [ -z "$IDENTITY" ]; then
	if security find-certificate -c 'Bevry Self-Signing' -p >/dev/null 2>&1; then
		IDENTITY='Bevry Self-Signing'
	else
		IDENTITY='-'
		echo "warning: no Bevry Self-Signing identity found; using ad-hoc signing" >&2
		echo "warning: an ad-hoc signature changes on every build, so macOS asks for folder access again" >&2
	fi
fi

# Sign nested helpers first, then the app bundle.
if [ -d "$APP/Contents/Helpers" ]; then
	for helper in "$APP/Contents/Helpers/"*; do
		if [ -f "$helper" ]; then
			codesign --force --sign "$IDENTITY" "$helper"
		fi
	done
fi

codesign --force --sign "$IDENTITY" "$APP"
printf 'identity: %s\n' "$IDENTITY"
codesign -d -r- "$APP" 2>&1 | tail -1
