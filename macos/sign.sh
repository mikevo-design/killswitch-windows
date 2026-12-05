#!/bin/bash
# Sign Kill Switch.app. Ad-hoc by default.
# Developer ID signing and notarization run only when the corresponding
# environment variables are present, so a normal CI build needs no secrets.
set -euo pipefail

APP="${1:?app path}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
ENT="$ROOT/entitlements.plist"
IDENTITY="-"

if [ -n "${MACOS_CERTIFICATE_P12_BASE64:-}" ] && [ -n "${MACOS_CERTIFICATE_PASSWORD:-}" ]; then
  KEYCHAIN="${RUNNER_TEMP:-/tmp}/killswitch-signing.keychain"
  P12="${RUNNER_TEMP:-/tmp}/killswitch-signing.p12"
  security create-keychain -p actions "$KEYCHAIN"
  security default-keychain -s "$KEYCHAIN"
  security unlock-keychain -p actions "$KEYCHAIN"
  security set-keychain-settings -t 3600 -u "$KEYCHAIN"
  printf '%s' "$MACOS_CERTIFICATE_P12_BASE64" | base64 -D > "$P12"
  security import "$P12" -k "$KEYCHAIN" -P "$MACOS_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
  rm -f "$P12"
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k actions "$KEYCHAIN" >/dev/null
  FOUND="$(security find-identity -p codesigning -v "$KEYCHAIN" | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1)"
  if [ -n "$FOUND" ]; then
    IDENTITY="$FOUND"
    echo "Using Developer ID certificate."
  else
    echo "No Developer ID Application identity was found. Falling back to an ad-hoc signature."
  fi
else
  echo "No Developer ID certificate configured. Using an ad-hoc signature."
fi

sign_item() {
  if [ "$IDENTITY" = "-" ]; then
    codesign --force --sign - "$1"
  else
    codesign --force --options runtime --timestamp --entitlements "$ENT" --sign "$IDENTITY" "$1"
  fi
}

sign_item "$APP/Contents/MacOS/KillSwitchHelper"
sign_item "$APP/Contents/MacOS/KillSwitchMac"
sign_item "$APP"
codesign --verify --deep --strict "$APP"
codesign -dv "$APP" 2>&1 | head -n 12 || true

if [ "$IDENTITY" != "-" ] && [ -n "${MACOS_NOTARY_APPLE_ID:-}" ] && [ -n "${MACOS_NOTARY_PASSWORD:-}" ] && [ -n "${MACOS_NOTARY_TEAM_ID:-}" ]; then
  ARCHIVE="${RUNNER_TEMP:-/tmp}/KillSwitch-notarize.zip"
  ditto -c -k --keepParent "$APP" "$ARCHIVE"
  xcrun notarytool submit "$ARCHIVE" \
    --apple-id "$MACOS_NOTARY_APPLE_ID" \
    --team-id "$MACOS_NOTARY_TEAM_ID" \
    --password "$MACOS_NOTARY_PASSWORD" \
    --wait
  xcrun stapler staple "$APP"
  rm -f "$ARCHIVE"
  echo "Notarized and stapled."
else
  echo "Notarization skipped. Gatekeeper will not treat an ad-hoc build as a signed download."
fi
