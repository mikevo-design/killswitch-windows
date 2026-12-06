# Changelog

## 0.4.0-preview.3 — 2026-12-06

- macOS launch no longer crashes before the window opens.
- Apple system utun interfaces are not offered as the VPN.
- The selected tunnel is kept, and the window follows the Windows layout.
- Protection does not turn on without a tunnel and a server address.
- The VPN server is allowed on any interface, with state, before the tunnel and DNS blocks. A client that binds its upstream socket to the physical NIC keeps working while the default route is the tunnel.

## 0.4.0-preview.1 — 2026-12-05

macOS app and background helper, alongside the existing Windows preview.

- Menu-bar app (English, Russian, Spanish, Simplified Chinese) and a LaunchDaemon that keeps PF rules loaded when the window is closed, after reboot, and after sleep.
- Outbound IPv4 and IPv6 outside the tunnel are blocked, including DNS. The VPN server, loopback, DHCP, link-local, multicast, and an optional private-network exception stay reachable.
- Existing PF states classified as leaks are removed without flushing the global state table.
- A `utun` interface that disappears or changes index is adopted again when it is the only tunnel carrying the default route.
- GitHub Actions builds an ad-hoc signed app, ZIP, and DMG on `macos-15`. Developer ID signing and notarization run when the repository secrets are set. A published GitHub Release gets those macOS files attached.
- Windows app and `build.yml` are unchanged.

No live macOS leak test was run. DNS, IPv6, VPN loss, reboot, and sleep are listed in `docs/macos-leak-tests.md` and are still unchecked. The CI `pfctl -nf` step only checks that the rules parse.

## 0.3.0-preview.1 — 2026-12-05

First public preview.

- Background Windows service with persistent firewall rules.
- VPN adapter selection by GUID, with automatic selection when only one virtual adapter is active.
- Rule reconciliation after network changes; absent adapters are excluded.
- Minimal window, tray controls, custom help and animated mascot.
- Windows UI language detection: English, Russian, Spanish and Simplified Chinese.

IPv6 leak blocking, reboot behaviour and hardware hot-plug have not been verified end to end. New-adapter detection has a delay. Executables are unsigned.
