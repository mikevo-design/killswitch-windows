# Security

This is preview software. It is not a verified fail-closed network boundary.

- IPv6 leak blocking has not been tested on a working IPv6 connection.
- A new adapter can transmit before detection and rule creation finish.
- VPN endpoint IPs, local/private networks and link-local/multicast traffic are exceptions.
- The app does not verify VPN encryption, handshake or routing.

Report a vulnerability through the repository's **Security → Report a vulnerability** page. If private reporting is unavailable, open an issue requesting a private channel without publishing exploit details or credentials.

Do not include VPN profiles, private keys, tokens or packet captures containing personal traffic. Only the latest preview is maintained.
