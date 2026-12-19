#!/bin/zsh
# 停止并卸载 RemoteKeyBar.app 及其开机自启（LaunchAgent）。
set -euo pipefail

LABEL="${BUNDLE_ID:-io.github.moonwfa.remotekeybar}"
APP="$HOME/Applications/RemoteKeyBar.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x RemoteKeyBar 2>/dev/null || true
rm -f "$PLIST"
rm -rf "$APP"

echo "卸载完成。"
