# macOS experiment

Native SwiftUI app for macOS 13+. This is an experimental port, not a verified macOS release. Do not rely on it to prevent leaks.

Build on a Mac with Xcode command-line tools:

```sh
cd macos
swift test
bash build.sh
```

The ZIP is in `dist`. The app has an ad-hoc signature, not a Developer ID signature or notarization. CI verifies compilation, tests, bundle resources and signature consistency; that does not make it a trusted distribution build.

## Behaviour

Select the correct `utun` interface and enter the VPN server IPv4. macOS requests administrator authorization for PF operations. The app validates input and the active parent anchor, requires PF to be enabled already, validates the rules with `pfctl -n`, and loads only `com.apple/kill-switch-preview`.

It never rewrites `/etc/pf.conf`, enables/disables PF globally, clears global states or disconnects VPN. Remove app rules using the button, or run locally:

```sh
sudo /sbin/pfctl -a com.apple/kill-switch-preview -F rules
```

Rules allow loopback, the selected tunnel and the endpoint IP; they block other outgoing IPv4/IPv6 traffic. Local-network access has no blanket exception. Loading/removal can require multiple authorization prompts in this prototype.

## Before this can be a release

- Test actual routing, DNS, IPv6, existing TCP/UDP states and VPN loss on a physical Mac. Existing PF states may survive rule loading, so this is not currently a complete kill switch.
- Test a VPN recreating/reusing utun interfaces, sleep/wake, reboot and other PF consumers. The selected name is not a stable identity; no persistent privileged helper or automatic reconciliation is included.
- Test UI rendering and authorization flows interactively. Confirm that PF errors leave recovery possible.
- Provide Developer ID signing/notarization and review the privilege boundary.
- Prefer a supported Network Extension architecture for a distributed product. Apple explicitly says [Packet Filter is not API](https://developer.apple.com/documentation/technotes/tn3165-packet-filter-is-not-api). The Windows service design cannot be directly reused on macOS.

No real leak tests have been run for this macOS port. There is no claim of protection merely because the build succeeds. PF experiments should be done with a separate recovery channel and a known local recovery command.
