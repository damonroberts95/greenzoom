#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

LABEL="io.greenzoom"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
BINARY="$PWD/greenzoom"

echo "Building..."
swiftc -O main.swift -o greenzoom

echo "Installing LaunchAgent..."
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$BINARY</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ThrottleInterval</key>
    <integer>10</integer>
    <key>StandardErrorPath</key>
    <string>/tmp/greenzoom.log</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo
echo "Installed. Now grant Accessibility permission:"
echo "  System Settings > Privacy & Security > Accessibility"
echo "  Click +, add: $BINARY"
echo
echo "Opening the settings pane and revealing the binary..."
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" || true
open -R "$BINARY" || true
echo
echo "The daemon relaunches automatically after the grant. Verify with:"
echo "  tail /tmp/greenzoom.log"
