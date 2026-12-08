#!/bin/bash
# Entfernt App und Autostart wieder.
set -euo pipefail
LABEL="de.sven.claude-usage-bar"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/Claude Usage Bar.app"
echo "Entfernt. Die Config unter ~/.config/claude-usage-bar bleibt bestehen."
