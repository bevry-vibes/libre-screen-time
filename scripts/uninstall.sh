#!/bin/bash
set -eu

# Remove Open Screen Time from this Mac. Use --purge to remove caches and logs too.
PURGE=no
if [ "${1:-}" = "--purge" ]; then PURGE=yes; fi

LABEL=com.bevry.open-screentime.server
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DEST_APP="$HOME/Applications/Open Screen Time.app"
DEST_BIN="$HOME/.local/bin/open-screentime"

launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
rm -f "$PLIST"
pkill -x "Open Screen Time" >/dev/null 2>&1 || true
rm -rf "$DEST_APP"
rm -f "$DEST_BIN"

if [ "$PURGE" = yes ]; then
	rm -rf "$HOME/Library/Application Support/OpenScreenTime"
	rm -rf "$HOME/Library/Logs/OpenScreenTime"
fi

echo "uninstalled Open Screen Time"
