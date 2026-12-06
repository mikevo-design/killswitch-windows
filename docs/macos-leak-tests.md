# macOS leak-test checklist

These checks have **not** been run for the current macOS build. GitHub Actions compiles the app, runs the unit tests, and asks `pfctl -nf` whether the generated rules parse. It does not install the helper and it does not send packets. A green check is not evidence that traffic is blocked.

Run this on a Mac you can recover locally. Keep Terminal open before you turn protection on. The recovery command does not need a network:

```sh
sudo /bin/sh "/Library/Application Support/Kill Switch/recover.sh"
```

Use a VPN that creates a `utun` interface (TUN/adapter mode). A proxy-only profile will not match. Use a documentation address in notes; do not paste VPN keys or private packet captures into the repository.

Record the macOS version, the Mac's chip, the VPN client, and whether the network had working IPv6 before protection was enabled.

## Before protection

- [ ] With the VPN connected, a normal HTTPS site loads.
- [ ] `dig example.com` returns an answer. Note which server answered.
- [ ] `curl -4 -I https://example.com` works. If the network has IPv6, `curl -6 -I https://example.com` works too. If IPv6 never worked, write that down and do not treat a later IPv6 failure as a successful block.
- [ ] `route -n get default` shows the VPN `utun` interface when the VPN is a full tunnel.

## After protection is on, VPN still connected

- [ ] The same HTTPS site still loads.
- [ ] `curl --interface en0 https://example.com` fails. Repeat for every physical interface (`en1`, a phone hotspot, and so on).
- [ ] `dig @1.1.1.1 example.com` fails.
- [ ] `dig @<lan-router> example.com` fails even when **Allow private local network** is on. DNS to the LAN is supposed to be blocked.
- [ ] `dig @203.0.113.42 example.com` to the VPN server's own IPv4 fails. The VPN protocol itself (not port 53) should stay up.
- [ ] With IPv6 actually working in the baseline, `curl -6 --interface en0 https://example.com` fails. Traffic that the VPN carries inside the tunnel may still succeed; that is not a physical-interface leak.
- [ ] Start a long download or `ping` **before** enabling protection. After protection is on, that session stops within a few seconds instead of continuing on the old route.
- [ ] The VPN stays connected. Reaching the server endpoint is an intentional exception.

## VPN drop and return

- [ ] Disconnect the VPN. New connections to the public internet fail, including DNS, until the tunnel is back.
- [ ] Connect it again. If the client creates one new `utun` and that tunnel owns the default route, the app should show the new name without a manual choice. If several tunnels appear, the app should ask instead of guessing.
- [ ] While it is disconnected, a private-LAN address such as a printer still answers when the local-network option is on, and stops answering when that option is off. DHCP renewal is still allowed either way.

## Reboot and sleep

- [ ] Turn protection on, restart the Mac, and sign in. Before the VPN connects, a direct HTTPS request on Wi-Fi or Ethernet fails. After the VPN connects, that request works again and a direct request on `en0` still fails.
- [ ] Close the lid, wait, open it, and repeat the `en0` check. The helper should still be loaded (`launchctl print system/design.mikevo.killswitch.helper`).

## Recovery

- [ ] With protection on, run the recovery command above from the local Terminal. Direct internet works again without rebooting.
- [ ] Restart once more and confirm the rules did not come back by themselves.
- [ ] Remove the helper from the app, restart, and confirm `launchctl print system/design.mikevo.killswitch.helper` says the service is not found.

## How to read a failure

A failed check means that case is not protected, even if the unit tests passed. Interface detection is polled about every two seconds, so a short burst right as a tunnel appears can still leak. IPv6 can only be judged when the "before" step had a working IPv6 connection.

## Что это за список

Эти пункты ещё никто не проходил на живом Mac. Галочка в GitHub Actions значит только то, что проект собрался и `pfctl` принял текст правил. Перед включением защиты откройте Терминал и держите под рукой команду восстановления из начала файла.
