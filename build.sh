#!/bin/bash
# Nutzung: ./build.sh test | once | run | app
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build

SWIFTC="swiftc -swift-version 5"
APP_SOURCES="Sources/Core.swift Sources/Access.swift Sources/StatusImage.swift Sources/main.swift"

build_bin() {
    $SWIFTC -O $APP_SOURCES -o build/claude-usage-bar
}

case "${1:-}" in
    test)
        $SWIFTC Sources/Core.swift Tests/main.swift -o build/coretests
        build/coretests
        ;;
    once)
        build_bin
        build/claude-usage-bar --once
        ;;
    run)
        build_bin
        exec build/claude-usage-bar
        ;;
    app)
        build_bin
        APP="build/Claude Usage Bar.app"
        rm -rf "$APP"
        mkdir -p "$APP/Contents/MacOS"
        cp build/claude-usage-bar "$APP/Contents/MacOS/claude-usage-bar"
        cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>claude-usage-bar</string>
    <key>CFBundleIdentifier</key><string>de.sven.claude-usage-bar</string>
    <key>CFBundleName</key><string>Claude Usage Bar</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
        codesign --force --sign - "$APP"
        echo "Fertig: $APP"
        ;;
    *)
        echo "Nutzung: ./build.sh test | once | run | app"
        exit 1
        ;;
esac
