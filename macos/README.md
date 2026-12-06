# Kill Switch for macOS

Menu-bar app and a root helper for macOS 13 and later. The download built by GitHub Actions is an Apple silicon binary with an ad-hoc signature. It has not been leak-tested on a physical Mac. [Manual checklist](../docs/macos-leak-tests.md).

```sh
cd macos
swift test
bash build.sh
```

`build.sh` needs full Xcode. Command Line Tools on the maintainer's Mac (macOS 27, arm64) are not a supported build path: SwiftUI macros fail there, and an optimized build has crashed that compiler. This app is AppKit, and CI is the release build (`macos-15`, Xcode).

The ZIP and DMG are written to `macos/dist`, with SHA-256 files beside them. Tests do not install the helper or change the network.

## What it does

`KillSwitchHelper` is installed once to `/Library/PrivilegedHelperTools` and started by the LaunchDaemon `design.mikevo.killswitch.helper`. The app asks for an administrator password a single time through `osascript`. After that the helper:

- loads rules only into the PF anchor `com.apple/killswitch` (the stock ruleset already contains `anchor "com.apple/*"`, so `/etc/pf.conf` is not edited)
- turns PF on with `pfctl -e` when protection is on and PF is off, and does not turn PF off later
- rewrites the anchor about every two seconds when the desired rules changed or the anchor was cleared. The helper stays running through sleep, so the same timer covers wake
- removes existing PF states that the policy classifies as leaks, at most 40 address pairs per pass, and never runs `pfctl -F states`
- keeps running when the window is closed and starts again at boot

Allowed while protection is on:

- loopback, so a VPN's local DNS proxy can keep working
- the current `utun` tunnel, once it has been identified
- the configured VPN server IPv4 addresses, except DNS (TCP/UDP port 53)
- DHCP (UDP 68→67) and DHCPv6 (UDP 546→547)
- IPv4 link-local, multicast, and broadcast, plus IPv6 link-local and multicast
- private networks `10/8`, `172.16/12`, and `192.168/16` when **Allow private local network** is on (the default, matching Windows)

Everything else outbound, IPv4 and IPv6, is `block drop`. DNS to the LAN resolver and to the VPN server is blocked on purpose, the same way the Windows port blocks port 53 on non-VPN adapters. The server address is IPv4 only.

Rules use `no state`, so new tunnel packets are allowed only while the pass rule names that interface. States that already existed are a separate problem: PF evaluates them before the new rules. The helper parses `pfctl -ss` and kills pairs that the same policy would block. Lines it does not recognize are left in place. That parser was checked against sample output, not against a live Mac.

## Tunnel identity

The helper stores the selected `utun` name and its interface index.

- While that name is up and the index still matches, it stays selected, including for a split tunnel that does not own the default route.
- If the interface disappears, goes down, or comes back with a new index, the helper adopts a replacement only when exactly one up `utun` owns the IPv4 or IPv6 default route.
- Several default-route tunnels, or a renamed split tunnel with no default route, are not guessed. The window asks for a choice, and until then the block rules have no tunnel exception.
- With nothing selected yet, a single default-route `utun` is selected automatically.

There is a gap of about two seconds, plus the time `pfctl` takes, before a new interface is covered. A new interface can pass traffic during that gap.

## Recovery

Protection off flushes this anchor only. The helper stays installed.

```sh
sudo /bin/sh "/Library/Application Support/Kill Switch/recover.sh"
```

The same script is inside the app bundle as `install.sh` and accepts `recover` or `uninstall`. If the files are already gone:

```sh
sudo launchctl bootout system/design.mikevo.killswitch.helper
printf '%s\n' false | sudo tee "/Library/Application Support/Kill Switch/enabled"
sudo /sbin/pfctl -a 'com.apple/killswitch' -F rules
```

`enabled` is cleared first so a helper that is still running does not put the rules back. Uninstall removes the daemon, the binary, and `/Library/Application Support/Kill Switch`.

## Signing

`macos/sign.sh` ad-hoc signs unless both `MACOS_CERTIFICATE_P12_BASE64` and `MACOS_CERTIFICATE_PASSWORD` are set. It then looks for a **Developer ID Application** identity and signs the helper, the app binary, and the bundle with the hardened runtime and a timestamp. If `MACOS_NOTARY_APPLE_ID`, `MACOS_NOTARY_PASSWORD`, and `MACOS_NOTARY_TEAM_ID` are also set, it submits the app with `notarytool` and staples the ticket. Empty secrets leave the ad-hoc path. No Apple Developer account is required for the current build.

An ad-hoc app downloaded from the internet is quarantined. The first launch needs Right-click → Open, or **Open Anyway** in Privacy & Security, or `xattr -dr com.apple.quarantine` on the app. The helper copied out of the bundle keeps the signature it had at build time; ad-hoc signing does not prove the binary was unmodified after download. Check the `.sha256` file before opening the archive.

Publishing a GitHub Release runs `.github/workflows/macos.yml` and attaches the zip, DMG, and checksums. Pull requests only upload the CI artifact `killswitch-macos`.

## Network Extension

A Network Extension is the supported long-term design. [TN3165](https://developer.apple.com/documentation/technotes/tn3165-packet-filter-is-not-api) says Packet Filter is not API. Shipping a filter provider would need a paid Apple Developer Program membership, a Developer ID certificate, notarization, and the Network Extension entitlement `com.apple.developer.networking.networkextension`. A content filter (`NEFilterDataProvider` or `NEFilterPacketProvider`) also needs Apple to grant that restricted entitlement; a provisioning profile from a normal developer account is not enough. This release stays on the LaunchDaemon and PF anchor so it runs without that account.

## Tests and limits

`swift test` covers rule generation, endpoint validation, tunnel reconciliation, `ifconfig`/`netstat` parsing, state classification, config parsing, and the four locale files. CI also runs `pfctl -nf` on the generated rules and checks the bundle signature. None of that installs the helper or opens a socket to the internet.

Not verified on hardware: DNS leaks, IPv6 on a working IPv6 network, an existing connection started before protection, VPN disconnect and reconnect, reboot, sleep and wake, other PF consumers, or Gateway behavior on macOS 27. Status describes the anchor and the tunnel interface. It does not prove encryption or the absence of leaks. Another `com.apple/*` anchor that passes outbound traffic with `quick` before this one would win, and this app does not reorder Apple's anchors.
