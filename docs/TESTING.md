# Test coverage

`tests/run.ps1` runs offline checks. It does not register a service, alter real firewall rules or disconnect VPN.

| Area | Covered |
| --- | --- |
| Firewall engine | IPv4 boundaries and exceptions, rule replacement ordering, failed-update rollback, disabled versus absent adapters, effective coverage |
| Adapter trust | GUID selection, rename, GUID recreation, exclusion of unrelated VPN-looking adapters |
| Service | Persisted intent, reconciliation, no rewrites for healthy coverage, error recovery, bounded IPC messages, SCM command-line quoting |
| UI | Embedded locales, language fallback, text layout, custom help open/close, title/help bounds |
| Mascot | Waiting for success, failed operations, timing, interruption, reduced motion |

`tests/locales.ps1` checks keys and placeholders in all included translations.

The installed service was checked locally through a read-only status request from a standard user. Earlier manual tests confirmed blocking of one IPv4 HTTPS endpoint and a UDP DNS query with VPN disconnected, with connectivity restored on reconnection. They were not a complete test matrix for this preview.

## Still unverified

- **IPv6 leak blocking on a working IPv6 connection.** Previous probes failed before a useful baseline could be established.
- Reboot/startup ordering and real USB/Ethernet hot-plug.
- The interval between a new interface appearing and the corresponding firewall rule becoming effective.
- Every VPN client, enterprise policy, split-tunnel configuration or third-party WFP provider.

No test result here is a claim that all network leaks are prevented.
