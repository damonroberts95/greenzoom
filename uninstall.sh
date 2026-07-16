#!/bin/bash
set -euo pipefail

LABEL="io.greenzoom"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$PLIST"

echo "LaunchAgent removed and daemon stopped."
echo "Also remove the greenzoom entry in System Settings > Privacy & Security > Accessibility."
