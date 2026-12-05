#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
app="dist/Kill Switch.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/KillSwitchMac "$app/Contents/MacOS/"
for bundle in .build/release/*.bundle; do
  [ ! -d "$bundle" ] || cp -R "$bundle" "$app/Contents/Resources/"
done
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>design.mikevo.killswitch.preview</string>
<key>CFBundleExecutable</key><string>KillSwitchMac</string>
<key>CFBundleName</key><string>Kill Switch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
codesign --force --deep --sign - "$app"
ditto -c -k --keepParent "$app" dist/KillSwitch-macOS-experimental.zip
