# Changelog

## 0.3.0-preview.1 — 2026-12-05

First public preview.

- Background Windows service with persistent firewall rules.
- VPN adapter selection by GUID, with automatic selection when only one virtual adapter is active.
- Rule reconciliation after network changes; absent adapters are excluded.
- Minimal window, tray controls, custom help and animated mascot.
- Windows UI language detection: English, Russian, Spanish and Simplified Chinese.

IPv6 leak blocking, reboot behaviour and hardware hot-plug have not been verified end to end. New-adapter detection has a delay. Executables are unsigned.
