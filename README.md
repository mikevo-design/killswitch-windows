<p align="center">
  <img src="src/logo.png" width="128" alt="Kill Switch mascot">
</p>
<h1 align="center">Kill Switch</h1>
<p align="center">A small VPN kill switch for Windows.</p>
<p align="center">
  <a href="https://github.com/mikevo-design/killswitch-windows/releases"><img alt="Preview release" src="https://img.shields.io/github/v/release/mikevo-design/killswitch-windows?include_prereleases&color=b5ff00&label=preview"></a>
  <a href="https://github.com/mikevo-design/killswitch-windows/actions/workflows/build.yml"><img alt="Windows build" src="https://github.com/mikevo-design/killswitch-windows/actions/workflows/build.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-b5ff00"></a>
</p>

[Русский](docs/README.ru.md) · [Download](https://github.com/mikevo-design/killswitch-windows/releases) · [Changelog](CHANGELOG.md)

An experimental native macOS port is in [macos](macos/README.md). It is not part of the Windows release and is not verified for leak protection.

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

Code and included artwork: [MIT](LICENSE). Mascot frames were generated with image_gen; source images and prompts are included in `src/mascot`.
