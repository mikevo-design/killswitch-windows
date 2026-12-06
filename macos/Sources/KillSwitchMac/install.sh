#!/bin/sh
# Install, recover, or remove the Kill Switch helper. Run as root.
set -eu

LABEL="design.mikevo.killswitch.helper"
DOMAIN="system/${LABEL}"
SUPPORT="/Library/Application Support/Kill Switch"
HELPER_DST="/Library/PrivilegedHelperTools/design.mikevo.killswitch.helper"
PLIST="/Library/LaunchDaemons/${LABEL}.plist"
SOCKET="/var/run/design.mikevo.killswitch.sock"
ANCHOR="com.apple/killswitch"

if [ "$(/usr/bin/id -u)" -ne 0 ]; then
  echo "Run with administrator privileges." >&2
  exit 1
fi

bootout() {
  /bin/launchctl bootout "$DOMAIN" >/dev/null 2>&1 || /bin/launchctl bootout system "$PLIST" >/dev/null 2>&1 || true
}

flush_rules() {
  /sbin/pfctl -a "$ANCHOR" -F rules >/dev/null 2>&1 || true
}

ACTION="${1:-}"
case "$ACTION" in
  install)
    SRC="${2:?helper binary}"
    OWNER="${3:?owner uid}"
    printf '%s\n' "$OWNER" | /usr/bin/grep -Eq '^[0-9]+$'
    if [ -L "$SRC" ] || [ ! -f "$SRC" ]; then
      echo "Helper binary is missing." >&2
      exit 1
    fi
    /bin/mkdir -p "$SUPPORT" /Library/PrivilegedHelperTools
    /usr/sbin/chown root:wheel "$SUPPORT" /Library/PrivilegedHelperTools
    /bin/chmod 755 "$SUPPORT" /Library/PrivilegedHelperTools
    /bin/rm -f "$HELPER_DST"
    /usr/bin/install -m 755 -o root -g wheel "$SRC" "$HELPER_DST"
    /usr/bin/install -m 755 -o root -g wheel "$0" "$SUPPORT/recover.sh"
    /bin/cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>${LABEL}</string>
<key>ProgramArguments</key>
<array><string>${HELPER_DST}</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
<key>ThrottleInterval</key><integer>5</integer>
<key>StandardOutPath</key><string>${SUPPORT}/helper.log</string>
<key>StandardErrorPath</key><string>${SUPPORT}/helper.log</string>
</dict></plist>
EOF
    /bin/chmod 644 "$PLIST"
    /usr/sbin/chown root:wheel "$PLIST"
    [ -f "$SUPPORT/enabled" ] || printf '%s\n' false > "$SUPPORT/enabled"
    [ -f "$SUPPORT/allow-local" ] || printf '%s\n' true > "$SUPPORT/allow-local"
    [ -f "$SUPPORT/follow-default" ] || printf '%s\n' true > "$SUPPORT/follow-default"
    [ -f "$SUPPORT/endpoints" ] || : > "$SUPPORT/endpoints"
    [ -f "$SUPPORT/pinned-name" ] || : > "$SUPPORT/pinned-name"
    [ -f "$SUPPORT/pinned-index" ] || : > "$SUPPORT/pinned-index"
    printf '%s\n' "$OWNER" > "$SUPPORT/owner-uid"
    /usr/sbin/chown root:wheel "$SUPPORT"/*
    /bin/chmod 644 "$SUPPORT/enabled" "$SUPPORT/allow-local" "$SUPPORT/follow-default" "$SUPPORT/endpoints" "$SUPPORT/pinned-name" "$SUPPORT/pinned-index" "$SUPPORT/owner-uid"
    /bin/chmod 755 "$SUPPORT/recover.sh"
    bootout
    /bin/launchctl enable "$DOMAIN" || true
    /bin/launchctl bootstrap system "$PLIST"
    echo "installed"
    ;;
  uninstall)
    if [ -f "$SUPPORT/enabled" ]; then
      printf '%s\n' false > "$SUPPORT/enabled"
    fi
    bootout
    /bin/sleep 0.4
    flush_rules
    flush_rules
    /bin/rm -f "$PLIST" "$HELPER_DST" "$SOCKET"
    /bin/rm -rf "$SUPPORT"
    echo "removed"
    ;;
  recover)
    /bin/mkdir -p "$SUPPORT"
    printf '%s\n' false > "$SUPPORT/enabled"
    bootout
    /bin/sleep 0.4
    flush_rules
    flush_rules
    if [ -f "$PLIST" ]; then
      /bin/launchctl enable "$DOMAIN" || true
      /bin/launchctl bootstrap system "$PLIST" || true
    fi
    echo "Kill Switch rules removed. Protection stays off until it is turned on again."
    ;;
  *)
    echo "Usage: install.sh install <helper> <uid> | uninstall | recover" >&2
    exit 1
    ;;
esac
