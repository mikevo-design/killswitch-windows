<p align="center">
  <img src="src/logo.png" width="128" alt="Kill Switch mascot">
</p>
<h1 align="center">Kill Switch</h1>
<p align="center">A small VPN kill switch for Windows.</p>
<p align="center">
  <a href="https://github.com/mikevo-design/killswitch-windows/releases"><img alt="Preview release" src="https://img.shields.io/github/v/release/mikevo-design/killswitch-windows?include_prereleases&color=b5ff00&label=preview"></a>
  <a href="https://github.com/mikevo-design/killswitch-windows/actions/workflows/build.yml"><img alt="Windows build" src="https://github.com/mikevo-design/killswitch-windows/actions/workflows/build.yml/badge.svg"></a>
  <a href="https://github.com/mikevo-design/killswitch-windows/actions/workflows/macos.yml"><img alt="macOS build" src="https://github.com/mikevo-design/killswitch-windows/actions/workflows/macos.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-b5ff00"></a>
</p>

[Русский](docs/README.ru.md) · [Download](https://github.com/mikevo-design/killswitch-windows/releases) · [Changelog](CHANGELOG.md)

There is also a macOS app in [macos](macos/README.md). It is ad-hoc signed, built for Apple silicon, and has not been leak-tested on a physical Mac.

Kill Switch uses Windows Firewall to block direct internet connections outside a selected VPN adapter. A background service keeps the rules active when the window is closed and reapplies them after network changes.

**Public preview. IPv6 leak blocking has not been tested on a working IPv6 connection. New-adapter detection has a delay.** See [limitations](#limitations) before relying on it.

<p align="center"><img src="docs/images/app.png" width="480" alt="Kill Switch window with a demo VPN connection"></p>

## Use

1. Download the ZIP from [Releases](https://github.com/mikevo-design/killswitch-windows/releases) and extract it.
2. Keep `VPN-KillSwitch.exe` and `KillSwitch.Service.exe` together. Run `VPN-KillSwitch.exe`.
3. Select **Install service** once and approve Windows UAC.
4. Connect your VPN in TUN/adapter mode. A single active virtual adapter is selected automatically; choose one if prompted.
5. Enter the VPN server's **IPv4 address without a port**, then turn on protection.

The saved server address is filled in next time. New endpoints are not discovered automatically. The language follows Windows: English, Russian, Spanish or Simplified Chinese; other languages use English.

Closing the window hides it in the tray. Exiting the UI leaves protection running. **Turn off protection** removes only this app's rules. Proxy-only VPN mode is not supported.

Requires Windows 10/11, .NET Framework 4.x and Windows PowerShell 5.1. No MSI or third-party runtime. The UI runs without elevation; the service needs one-time registration and runs as LocalSystem. Executables are unsigned.

## Limitations

- **IPv6 leak blocking is unverified.** Previous IPv6 probes failed with VPN connected, so there was no usable baseline.
- **New adapters can send traffic before detection and rule creation finish.** Rules are reconciled after network events and periodic checks, not atomically with adapter creation.
- VPN server IPs, private/local networks and link-local/multicast traffic remain directly reachable by any process.
- A VPN adapter is identified by GUID. If the client recreates it with a new GUID, select it again. Its name alone does not restore trust.
- Status describes firewall rules and adapter state. It does not verify VPN encryption or prove the absence of leaks.
- Reboot ordering and real hardware hot-plug have not been verified end to end. This is not protection against an administrator or a malicious local proxy.

## Recovery and removal

Use **Turn off protection** to restore direct access. Stopping the service alone leaves the persistent firewall rules installed.

To unregister the service and remove its rules, open PowerShell **as administrator** in the app folder:

```powershell
.\VPN-KillSwitch.exe --remove-service
```

Service files in `%ProgramFiles%\VPN-KillSwitch` and configuration in `%PROGRAMDATA%\VPN-KillSwitch` remain on disk. No VPN profile or private key is required by this app.

## Build

```powershell
.\tests\run.ps1
.\tests\locales.ps1
.\build.ps1
.\package.ps1
```

The EXEs are written to `output/build`; the ZIP and SHA-256 checksum to `output/release`. A fresh clone contains everything needed to build. Automated tests use fake firewall operations and do not install a service or change your network.

[Contributing](CONTRIBUTING.md) · [Translations](TRANSLATING.md) · [Security](SECURITY.md) · [Test coverage](docs/TESTING.md)

## macOS

The Mac build is a menu-bar app plus a background helper. The helper keeps the filter rules active after the window is closed, after reboot, and after sleep. It allows the VPN server, loopback, and (by default) private local networks, and it blocks other direct IPv4 and IPv6 traffic, including DNS. A full-tunnel `utun` interface that comes back under a new name is picked up when it is the only tunnel carrying the default route.

This path has **not** been verified on a physical Mac. Continuous integration checks rule text, interface selection, and that `pfctl` accepts the generated rules. It does not send traffic. See the [manual checklist](docs/macos-leak-tests.md). Do not treat a green build as proof that leaks are blocked.

1. Download `KillSwitch-*-macos.zip` or the DMG from [Releases](https://github.com/mikevo-design/killswitch-windows/releases) and move **Kill Switch** to Applications. The current build is Apple silicon.
2. macOS will refuse a normal double-click because the app is ad-hoc signed and not notarized. Right-click the app, choose **Open**, and confirm. If macOS still blocks it, use **System Settings → Privacy & Security → Open Anyway**, or run `xattr -dr com.apple.quarantine "/Applications/Kill Switch.app"`.
3. Open the app and choose **Install helper** once. Approve the administrator password. That installs a LaunchDaemon; quitting the app leaves it running.
4. Connect the VPN in TUN mode. One tunnel that owns the default route is selected automatically; otherwise choose the `utun` interface.
5. Enter the VPN server IPv4 address without a port and turn protection on.

**Turn off protection** removes only this app's filter rules. Closing the window leaves the menu-bar icon. **Remove helper** deletes the daemon and the rules.

If the network is stuck and the app will not open, run this on the Mac:

```sh
sudo /bin/sh "/Library/Application Support/Kill Switch/recover.sh"
```

If that file is already gone:

```sh
sudo launchctl bootout system/design.mikevo.killswitch.helper
printf '%s\n' false | sudo tee "/Library/Application Support/Kill Switch/enabled"
sudo /sbin/pfctl -a 'com.apple/killswitch' -F rules
```

Developer ID signing and notarization stay off until these repository secrets exist: `MACOS_CERTIFICATE_P12_BASE64`, `MACOS_CERTIFICATE_PASSWORD`, `MACOS_NOTARY_APPLE_ID`, `MACOS_NOTARY_PASSWORD`, `MACOS_NOTARY_TEAM_ID`. Publishing a GitHub Release attaches the macOS zip, DMG, and checksums from that workflow. Details, including why this build does not use a Network Extension, are in [macos/README.md](macos/README.md).

Code and included artwork: [MIT](LICENSE). Mascot frames were generated with image_gen; source images and prompts are included in `src/mascot`.
