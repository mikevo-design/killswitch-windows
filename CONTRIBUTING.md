# Contributing

Open an issue before changing firewall behaviour or service permissions. Include the Windows version, VPN client and whether it uses a virtual network adapter.

To build and run the offline checks on Windows:

```powershell
.\tests\run.ps1
.\tests\locales.ps1
.\build.ps1
```

Tests use fake firewall commands. Do not add a test that changes the developer's network, installs a service or disconnects VPN without a separate opt-in.

Keep UI text short. Describe what the app knows; adapter state is not proof of a working VPN or the absence of leaks. See [TRANSLATING.md](TRANSLATING.md) for locale files.

For a pull request, describe the behaviour changed and the checks you ran. Use documentation-range IP addresses in examples; do not attach private keys, VPN configurations or unredacted network captures.
