# Interoperability tests

These run real clients against a lab server on this machine. The server listens
only on loopback, on high ports. Nothing changes the system's DNS or Kerberos
settings, and no real domain is involved.

| Script | Where it runs | Clients |
|---|---|---|
| `host.sh LAB` | This machine | OpenLDAP, MIT Kerberos, OpenSSL, `dig`, macOS Heimdal |
| `replication.sh LAB NEW_DIR` | This machine | Two Bloodwood servers, MIT Kerberos, `dig` |
| `linux-join.sh` | Container | `adcli`, SSSD, PAM, `nsupdate`, Samba `net` |
| `linux-kerberos.sh` | Container | MIT `kinit` and `kvno`, Samba, Impacket |
| `linux-smb.sh` | Container | Samba `smbclient`, `rpcclient` and `net rpc`, Impacket |
| `linux-rpc.sh` | Container | Samba `rpcclient` and Impacket over TCP |
| `linux-policy.sh` | Container | `samba-tool gpo`, `samba-gpupdate`, `smbclient` |
| `trust.sh`, `linux-trust.sh` | Both | Two forests, MIT Kerberos, OpenLDAP, Samba |
| `linux-winbind.sh` | Container | Samba `net ads join` and winbind, Impacket |

```sh
blood build bloodwood.main -o build/bloodwood
tests/interop/lab.sh start /tmp/bloodwood-lab
tests/interop/host.sh /tmp/bloodwood-lab
tests/interop/replication.sh /tmp/bloodwood-lab /tmp/bloodwood-lab2

docker build -t bloodwood-interop tests/interop
docker run --rm --hostname client1 -v "$PWD/tests/interop:/t:ro" bloodwood-interop /t/linux-join.sh
docker run --rm --hostname client1 -v "$PWD/tests/interop:/t:ro" bloodwood-interop /t/linux-kerberos.sh

tests/interop/lab.sh stop /tmp/bloodwood-lab
```

The container reaches the server through the address in `BLOODWOOD_HOST`. The
default, `192.168.5.2`, is the host's loopback under Colima and Lima. Forwarders
inside the container put the server on the standard ports, because clients such
as SSSD expect them there.

`all.sh` runs every script, each against its own lab, with the container ones side by
side. `LAB_OFFSET` moves a lab's ports up to make that possible, and
`BLOODWOOD_OFFSET` tells the container. `FIRST_OFFSET` moves every suite but
`host` away from another run, so of two runs at the same time only one may include `host`. Name suites to run only those.

`linux-winbind.sh` and `linux-policy.sh` need a switch that is off by default. Start their labs with
`LAB_SETTINGS=allow_netlogon=true tests/interop/lab.sh start DIR`. The `channel` suite
is `linux-winbind.sh` with `KERBEROS_CHANNEL=1`, against a lab with
`LAB_SETTINGS=netlogon_kerberos=true`.

The `roles` suite runs two servers of one domain and moves the operations master roles
between them. It stops and restarts them on the way, so it needs the host as well as the
container (`roles.sh`).

The `ldap` suite runs OpenLDAP's tools on the host, without a container (`ldap.sh`).
Then `crowd_check.py` crowds the server with long queues, clients that do not read and
silent strangers, while others have to be served.
The `changes` suite follows changes with ldap3 (`linux-changes.sh`).
The `directory` suite checks the directory's rules with ldap3 and samba-tool
(`linux-directory.sh`).
The `pdc` suite runs two servers on the host and checks that sign-ins which fail on one are
tried again on the PDC emulator (`pdc.sh`).
The `spake` suite signs in with passwords on a server that refuses encrypted timestamps
(`spake.sh`).
The `proxy` suite signs in over HTTPS (`proxy.sh`), and `proxy_check.py` sends requests that no
proper client would.
The `passkeys` suite uses the account site in Chromium and Firefox (`passkeys.sh`, which starts
`linux-passkeys.sh` and `passkeys_check.py`), with the authenticators that they simulate for tests. It has an
image of its own:
`docker build -t bloodwood-browsers - < tests/interop/Dockerfile.browsers`.
The `openid` suite protects two sites on Apache with `mod_auth_openidc` and visits them in both browsers
(`openid.sh`, `linux-openid.sh`, `openid_check.py`), and checks that signing out reaches them. The server on this machine
finds the sites as `localhost`, on ports that the container passes on. It uses the same image, and the two share
`linux-browsers.sh` and `browser.py`.
The `cards` suite signs in with certificates, using MIT Kerberos and an authority made by OpenSSL
(`cards.sh`). `card_check.py` then sends requests that no proper client would.
The `tickets` suite checks ticket rules with MIT Kerberos (`linux-tickets.sh`).
The `armor` suite signs in with MIT Kerberos on a server that requires armoring
(`linux-armor.sh`).

The `takeover` suite gives two sites on Apache one address, kills the server that looks after it while somebody is signed in, and has a second server take over
(`takeover.sh`, `linux-takeover.sh`, `takeover_check.py`). Only the first server's forwarding is switched, which is what a change in DNS does elsewhere.

The `web` suite needs a client built on Microsoft's WCF libraries for .NET. Build it
once with `tests/interop/adws/build.sh`, which needs the .NET 10 SDK. It is a test tool,
and the only thing here that is not Blood, shell or Python.

Each run of `linux-join.sh`, `linux-kerberos.sh` or `linux-winbind.sh` joins a
machine called `CLIENT1`, so start a fresh lab before each one.
