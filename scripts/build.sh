#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --build-system native -c release --product MuseoBridge
APP="$PWD/dist/Museo Bridge.app"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/MuseoBridge "$APP/Contents/MacOS/MuseoBridge"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MuseoBridge</string>
<key>CFBundleIdentifier</key><string>app.haseab.museo-bridge</string>
<key>CFBundleName</key><string>Museo Bridge</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.3.2</string>
<key>CFBundleVersion</key><string>16</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Museo Bridge connects to your ring to receive its microphone audio.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
for RESOURCE in .build/release/MuseoKit_MuseoFirmware.bundle .build/release/ZIPFoundation_ZIPFoundation.bundle; do
    [ -d "$RESOURCE" ] || continue
    ditto "$RESOURCE" "$APP/Contents/Resources/$(basename "$RESOURCE")"
done
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"
