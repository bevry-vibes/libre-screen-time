#!/bin/bash
set -eu

# Remove Libre Screen Time from this Mac. Use --purge to remove caches, logs, and preferences too.
PURGE=no
if [ "${1:-}" = "--purge" ]; then PURGE=yes; fi

BUNDLE_ID=com.bevry.libre-screen-time
LABEL=com.bevry.libre-screen-time.login
LEGACY_PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DEST_APP="$HOME/Applications/Libre Screen Time.app"
DEST_BIN="$HOME/.local/bin/libre-screen-time"

if [ -x "$DEST_APP/Contents/MacOS/Libre Screen Time" ]; then
	"$DEST_APP/Contents/MacOS/Libre Screen Time" --unregister-login-agent >/dev/null 2>&1 || true
fi
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
rm -f "$LEGACY_PLIST"
pkill -x "Libre Screen Time" >/dev/null 2>&1 || true
rm -rf "$DEST_APP"
rm -f "$DEST_BIN"

if [ "$PURGE" = yes ]; then
	rm -rf "$HOME/Library/Application Support/LibreScreenTime"
	rm -rf "$HOME/Library/Logs/LibreScreenTime"
	defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
fi

echo "uninstalled Libre Screen Time"
