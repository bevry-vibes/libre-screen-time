#!/bin/bash
set -eu

# Install Libre Screen Time on this Mac: app bundle, CLI, and login agent.
# Usage: scripts/install.sh [--build] [--no-server] [--no-open]
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BUILD=no
SERVER=yes
OPEN_APP=yes

for arg in "$@"; do
	case "$arg" in
	--build) BUILD=yes ;;
	--no-server) SERVER=no ;;
	--no-open) OPEN_APP=no ;;
	*) echo "unknown option: $arg" >&2; exit 2 ;;
	esac
done

SOURCE_APP="$ROOT/build/Libre Screen Time.app"
DEST_APP="$HOME/Applications/Libre Screen Time.app"

if [ "$BUILD" = yes ] || { [ ! -d "$SOURCE_APP" ] && [ ! -d "$DEST_APP" ]; }; then
	"$ROOT/scripts/build-macos.sh"
fi
if [ ! -d "$SOURCE_APP" ] && [ ! -d "$DEST_APP" ]; then
	echo "missing app: $SOURCE_APP" >&2
	exit 1
fi
HAVE_SOURCE=no
if [ -d "$SOURCE_APP" ]; then HAVE_SOURCE=yes; fi

BUNDLE_ID=com.bevry.libre-screen-time
LABEL=com.bevry.libre-screen-time.login
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DEST_BIN="$HOME/.local/bin/libre-screen-time"
LOG_DIR="$HOME/Library/Logs/LibreScreenTime"

# Stop old processes before replacing files.
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
rm -f "$PLIST"
pkill -x "Libre Screen Time" >/dev/null 2>&1 || true

# Clear stale other-app data entries so Files & Folders lists only our folder grants.
tccutil reset SystemPolicyAppDataDetailed "$BUNDLE_ID" >/dev/null 2>&1 || true
tccutil reset SystemPolicyAppData "$BUNDLE_ID" >/dev/null 2>&1 || true

mkdir -p "$HOME/Applications" "$HOME/.local/bin" "$LOG_DIR" "$HOME/Library/LaunchAgents"
if [ "$HAVE_SOURCE" = yes ]; then
	rm -rf "$DEST_APP"
	ditto "$SOURCE_APP" "$DEST_APP"
fi
rm -f "$DEST_BIN"
cp "$DEST_APP/Contents/Helpers/libre-screen-time" "$DEST_BIN"
chmod +x "$DEST_BIN"

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -f "$DEST_APP" >/dev/null 2>&1 || true

# Remove the staging bundle so launchers only see the installed app.
if [ "$HAVE_SOURCE" = yes ]; then
	"$LSREGISTER" -u "$SOURCE_APP" >/dev/null 2>&1 || true
	rm -rf "$SOURCE_APP"
fi
rm -rf "$ROOT/build/DerivedData/Build/Products/Release/Libre Screen Time.app"

if [ "$SERVER" = yes ]; then
	# Launch the app bundle through LaunchServices so the TCC identity is the app.
	cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>/usr/bin/open</string>
		<string>-g</string>
		<string>-a</string>
		<string>$DEST_APP</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
	<key>AssociatedBundleIdentifiers</key>
	<array>
		<string>$BUNDLE_ID</string>
	</array>
</dict>
</plist>
EOF
	launchctl bootstrap "gui/$(id -u)" "$PLIST"
	launchctl enable "gui/$(id -u)/$LABEL"
else
	defaults write "$BUNDLE_ID" serverEnabled -bool false
fi

if [ "$OPEN_APP" = yes ]; then
	open "$DEST_APP"
fi

echo "installed app: $DEST_APP"
echo "installed CLI: $DEST_BIN"
if [ "$SERVER" = yes ]; then
	echo "installed login agent: $PLIST (opens the app at login)"
fi
echo
echo "Next step: open System Settings > Privacy & Security > Files & Folders (the Libre Screen Time button opens it)."
echo "Find Libre Screen Time.app in the list. If it is missing, click +, choose Choose App..., press Command-Shift-G, paste $DEST_APP, and select it."
echo "Click the info button beside Libre Screen Time.app, click +, and add only these two folders (use Command-Shift-G in the folder picker):"
echo "  $HOME/Library/Biome"
echo "  $HOME/Library/Application Support/Knowledge"
echo "Do not grant Full Disk Access or access to a terminal. The app detects the grant automatically."
