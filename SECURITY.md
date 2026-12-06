# Security

This is preview software. It is not a verified fail-closed network boundary.

The macOS build installs a root LaunchDaemon and loads an anchor under `com.apple/*`. It does not rewrite `/etc/pf.conf` and it does not flush every PF state. Ad-hoc signing does not make a downloaded build trustworthy; check the published SHA-256 before opening it. Live DNS, IPv6, reboot, and sleep behaviour have not been verified on a Mac.

- IPv6 leak blocking has not been tested on a working IPv6 connection.
- A new adapter can transmit before detection and rule creation finish.
- VPN endpoint IPs, local/private networks and link-local/multicast traffic are exceptions.
- The app does not verify VPN encryption, handshake or routing.

Report a vulnerability through the repository's **Security → Report a vulnerability** page. If private reporting is unavailable, open an issue requesting a private channel without publishing exploit details or credentials.

Do not include VPN profiles, private keys, tokens or packet captures containing personal traffic. Only the latest preview is maintained.
