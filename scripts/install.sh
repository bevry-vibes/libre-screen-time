#!/bin/bash
set -eu

# Install Open Screen Time on this Mac: app bundle, CLI, and HTTP API LaunchAgent.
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

if [ "$BUILD" = yes ] || [ ! -d "$ROOT/build/Open Screen Time.app" ]; then
	"$ROOT/scripts/build-macos.sh"
fi

SOURCE_APP="$ROOT/build/Open Screen Time.app"
[ -d "$SOURCE_APP" ] || { echo "missing app: $SOURCE_APP" >&2; exit 1; }

LABEL=com.bevry.open-screentime.server
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DEST_APP="$HOME/Applications/Open Screen Time.app"
DEST_BIN="$HOME/.local/bin/open-screentime"
LOG_DIR="$HOME/Library/Logs/OpenScreenTime"

# Stop old processes before replacing files.
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
rm -f "$PLIST"
pkill -x "Open Screen Time" >/dev/null 2>&1 || true

mkdir -p "$HOME/Applications" "$HOME/.local/bin" "$LOG_DIR" "$HOME/Library/LaunchAgents"
rm -rf "$DEST_APP"
ditto "$SOURCE_APP" "$DEST_APP"
rm -f "$DEST_BIN"
cp "$DEST_APP/Contents/Helpers/open-screentime" "$DEST_BIN"
chmod +x "$DEST_BIN"

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -f "$DEST_APP" >/dev/null 2>&1 || true

if [ "$SERVER" = yes ]; then
	cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>$DEST_APP/Contents/Helpers/open-screentime</string>
		<string>serve</string>
		<string>--port</string>
		<string>${OPEN_SCREENTIME_PORT:-47129}</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>AssociatedBundleIdentifiers</key>
	<array>
		<string>com.bevry.open-screentime</string>
	</array>
	<key>StandardOutPath</key>
	<string>$LOG_DIR/server.log</string>
	<key>StandardErrorPath</key>
	<string>$LOG_DIR/server.log</string>
</dict>
</plist>
EOF
	launchctl bootstrap "gui/$(id -u)" "$PLIST"
	launchctl enable "gui/$(id -u)/$LABEL"
fi

if [ "$OPEN_APP" = yes ]; then
	open "$DEST_APP"
fi

echo "installed app: $DEST_APP"
echo "installed CLI: $DEST_BIN"
if [ "$SERVER" = yes ]; then
	echo "installed HTTP API LaunchAgent: $PLIST (http://127.0.0.1:${OPEN_SCREENTIME_PORT:-47129})"
fi
echo
echo "Next step: grant Full Disk Access to Open Screen Time.app in System Settings > Privacy & Security > Full Disk Access."
echo "Do not grant Full Disk Access to a terminal. After the grant, relaunch the app and the HTTP API."
