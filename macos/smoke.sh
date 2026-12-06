#!/bin/bash
# Launch the packaged app and the helper the way a download is opened.
# Fails if either process crashes or a new crash report appears.
set -euo pipefail
cd "$(dirname "$0")"

zip=$(echo dist/KillSwitch-*-macos.zip)
dmg=$(echo dist/KillSwitch-*-macos.dmg)
test -f "$zip"
test -f "$dmg"

reports_dir="$HOME/Library/Logs/DiagnosticReports"
mkdir -p "$reports_dir"

fail() {
  echo "smoke: $*" >&2
  exit 1
}

new_reports() {
  local stamp="$1"
  find "$reports_dir" /Library/Logs/DiagnosticReports \
    -name '*KillSwitch*' -newer "$stamp" -type f 2>/dev/null || true
}

launch_packaged_app() {
  local app="$1"
  local label="$2"
  local stamp
  stamp="$(mktemp)"
  touch "$stamp"
  local bin="$app/Contents/MacOS/KillSwitchMac"
  test -x "$bin"
  local log
  log="$(mktemp)"
  "$bin" >"$log" 2>&1 &
  local pid=$!
  sleep 4
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "----- $label output -----"
    cat "$log" || true
    local crashed
    crashed="$(new_reports "$stamp")"
    if [ -n "$crashed" ]; then
      echo "$crashed"
    fi
    fail "$label app exited within 4 seconds (pid $pid)"
  fi
  local crashed
  crashed="$(new_reports "$stamp")"
  if [ -n "$crashed" ]; then
    kill "$pid" 2>/dev/null || true
    echo "$crashed"
    fail "$label app wrote a crash report"
  fi
  kill "$pid" 2>/dev/null || true
  for _ in 1 2 3 4 5; do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.4
  done
  kill -9 "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  "$app/Contents/MacOS/KillSwitchHelper" --version | grep -q KillSwitchHelper
  echo "smoke: $label stayed up and the helper --version flag exited cleanly"
}

zip_dir="$(mktemp -d)"
ditto -x -k "$zip" "$zip_dir"
zip_app="$(find "$zip_dir" -name 'Kill Switch.app' -type d -print -quit)"
test -n "$zip_app"
xattr -cr "$zip_app" 2>/dev/null || true
launch_packaged_app "$zip_app" "zip"

dmg_dir="$(mktemp -d)"
hdiutil attach "$dmg" -mountpoint "$dmg_dir" -nobrowse >/dev/null
dmg_app="$(find "$dmg_dir" -name 'Kill Switch.app' -type d -print -quit)"
test -n "$dmg_app"
launch_packaged_app "$dmg_app" "dmg"
hdiutil detach "$dmg_dir" >/dev/null || true
