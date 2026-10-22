#!/bin/bash
set -euo pipefail
desktop_root="$(cd "$(dirname "$0")" && pwd)"
desktop_app="$desktop_root/电脑控制Intel版.app"
mkdir -p "$desktop_app/Contents/MacOS"
/usr/bin/swiftc -O -target x86_64-apple-macosx13.0 "$desktop_root/native/main.swift" -o "$desktop_app/Contents/MacOS/intel-desktop"
cat > "$desktop_app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.Dean202305.intel-mac-desktop</string>
<key>CFBundleName</key><string>电脑控制Intel版</string>
<key>CFBundleDisplayName</key><string>电脑控制Intel版</string>
<key>CFBundleExecutable</key><string>intel-desktop</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>Capture the display for user-authorized Codex desktop tasks.</string>
</dict></plist>
PLIST
/usr/bin/codesign --force --sign - --identifier io.github.Dean202305.intel-mac-desktop "$desktop_app"
/usr/bin/codesign --verify --strict "$desktop_app"
/usr/bin/file "$desktop_app/Contents/MacOS/intel-desktop"
