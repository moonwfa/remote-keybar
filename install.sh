#!/bin/zsh
# 编译 RemoteKeyBar.app（远控快捷键），签名并注册为开机自启（LaunchAgent）。
set -euo pipefail

cd "$(dirname "$0")"
APP="$HOME/Applications/RemoteKeyBar.app"
LABEL="${BUNDLE_ID:-io.github.moonwfa.remotekeybar}"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SIGN_ID="${CODESIGN_IDENTITY:-}"

mkdir -p build "$APP/Contents/MacOS" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"

echo "正在编译 RemoteKeyBar..."
xcrun swiftc -O \
  -target arm64-apple-macosx14.0 \
  Sources/*.swift \
  -o build/RemoteKeyBar \
  -framework AppKit \
  -framework SwiftUI \
  -framework Combine \
  -framework ApplicationServices \
  -framework Carbon \
  -framework CoreGraphics

# 先停止旧进程再覆盖可执行文件
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x RemoteKeyBar 2>/dev/null || true
sleep 0.3

cp build/RemoteKeyBar "$APP/Contents/MacOS/RemoteKeyBar"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>RemoteKeyBar</string>
  <key>CFBundleDisplayName</key><string>远控快捷键</string>
  <key>CFBundleExecutable</key><string>RemoteKeyBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>2026 moonwfa</string>
</dict>
</plist>
EOF

if [[ -n "$SIGN_ID" ]] && security find-identity -v -p codesigning | grep -q "$SIGN_ID"; then
  codesign --force --sign "$SIGN_ID" "$APP"
else
  codesign --force --sign - "$APP"
fi

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$APP/Contents/MacOS/RemoteKeyBar</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict>
    <key>SuccessfulExit</key><false/>
  </dict>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/RemoteKeyBar.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/RemoteKeyBar.log</string>
</dict>
</plist>
EOF

launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "安装并启动完成：$APP"
