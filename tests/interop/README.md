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

Each run of `linux-join.sh` joins a machine called `CLIENT1`, so start a fresh
lab before running it again.
