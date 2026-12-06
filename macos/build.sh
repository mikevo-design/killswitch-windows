#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(tr -d '[:space:]' < VERSION)"
if ! printf '%s' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+'; then
  echo "Invalid version: $VERSION" >&2
  exit 1
fi

if [ -d /Applications/Xcode.app ]; then
  sudo xcode-select -s /Applications/Xcode.app
fi

swift test
swift build -c release

APP="dist/Kill Switch.app"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/KillSwitchMac "$APP/Contents/MacOS/"
cp .build/release/KillSwitchHelper "$APP/Contents/MacOS/"
chmod 755 "$APP/Contents/MacOS/KillSwitchMac" "$APP/Contents/MacOS/KillSwitchHelper"

for bundle in .build/release/*.bundle; do
  [ -d "$bundle" ] || continue
  cp -R "$bundle" "$APP/Contents/Resources/"
done

ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Sources/KillSwitchMac/logo.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" Sources/KillSwitchMac/logo.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET")"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>design.mikevo.killswitch</string>
<key>CFBundleExecutable</key><string>KillSwitchMac</string>
<key>CFBundleName</key><string>Kill Switch</string>
<key>CFBundleDisplayName</key><string>Kill Switch</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION}</string>
<key>CFBundleVersion</key><string>4.0.0</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHumanReadableCopyright</key><string>MIT</string>
</dict></plist>
PLIST

bash sign.sh "$APP"

ROOT="$(pwd)"
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
cp ../LICENSE ../README.md "$STAGE/"
ZIP="$ROOT/dist/KillSwitch-${VERSION}-macos.zip"
DMG="$ROOT/dist/KillSwitch-${VERSION}-macos.dmg"
(
  cd "$STAGE"
  ditto -c -k . "$ZIP"
)

DMG_SRC="$(mktemp -d)"
cp -R "$APP" "$DMG_SRC/"
ln -s /Applications "$DMG_SRC/Applications"
hdiutil create -volname "Kill Switch" -srcfolder "$DMG_SRC" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE" "$DMG_SRC"

for file in "$ZIP" "$DMG"; do
  hash="$(shasum -a 256 "$file" | awk '{print $1}')"
  printf '%s  %s\n' "$hash" "$(basename "$file")" > "$file.sha256"
done

echo "Packaged $ZIP"
echo "Packaged $DMG"
