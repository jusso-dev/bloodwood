# Set up a server

> [!WARNING]
> Bloodwood is for labs only. Keep it away from real accounts and networks.

One program, `bloodwood`, creates a domain, runs the server and administers it. Everything it keeps is
in one folder, its **home**.

## Build it

You need Blood 0.0.25 and Clang 16 or later. macOS on Apple silicon and Ubuntu 24.04 are tested.

<!-- not run by the test -->
```sh skip
git clone https://github.com/jusso-dev/bloodwood && cd bloodwood
blood build bloodwood.main -o build/bloodwood
export PATH="$PWD/build:$PATH"
```

## Create a forest

Run this in the folder of the source, because it reads the schema from `share/schema`. From elsewhere,
name that folder with `--schema` or `BLOODWOOD_SCHEMA`.

```sh
export BLOODWOOD_HOME=lab
echo 'Red-Gum-Sap-2027' | bloodwood init --domain corp.example.test
```

| Option | Default | What it is |
|---|---|---|
| `--domain` | none, required | The domain's DNS name, with at least two parts. It cannot be changed later |
| `--netbios` | the first part, in capitals | The short name, as in `CORP\ann` |
| `--host` | `dc1` | This server's name in the domain |
| `--site` | `Default-First-Site-Name` | The first site |
| `--address` | `127.0.0.1` | The address to listen on, and that DNS gives out |
| `--port-offset` | `0` | Added to every port, so that several servers fit on one machine |
| `--schema` | `share/schema` | Where the schema tables are |
| `--home` | `lab`, or `BLOODWOOD_HOME` | The folder to make |

The password is the one of `Administrator`. It needs 14 characters of three kinds. If anything fails,
`init` leaves nothing behind.

### A server for other machines

The defaults suit one machine that talks to itself. Other machines look for the standard ports, which are
exactly 10000 lower. So give the offset and the machine's own address when you create the forest, because
the server writes both into its [DNS](dns.md) then:

```sh
echo 'Red-Gum-Sap-2027' | bloodwood init --domain corp.example.test --address 10.1.0.10 --port-offset -10000 --home standard
```

Then use `--home standard` instead of `lab` in everything below, starting with
`bloodwood serve --home standard`.

Ports below 1024 need permission from the system. On Linux `setcap cap_net_bind_service=+ep
build/bloodwood` gives it to the program, and nothing else changes. With `sudo bloodwood serve` the
server belongs to root, and every other command needs `sudo` too.

## Run it

```sh background
bloodwood serve
```

It prints its ports and stays in the foreground. Ctrl-C, or the TERM signal, stops it cleanly. It needs
no root access on the default ports. Try it from another terminal:

```sh
export BLOODWOOD_HOME=lab
bloodwood user show Administrator
bloodwood policy show
```

## Who may do what

Whoever can read the home folder owns the domain: the key that opens the stored secrets is in it. A
folder that `init` makes can only be read by the user who ran it. One that was there already keeps its
permissions, so check them. The admin commands only work for the user that runs the server. Over
the network the server checks a client's sign-in and its [permissions](permissions.md).

## Every setting

Settings are in `bloodwood.conf` in the home folder, one `name = value` to a line. The server reads them
when it starts, so restart it after a change. It refuses to start on a name or value that it does not
know, and says which. A changed port or address also has to be corrected in [DNS](dns.md).

| Setting | Default | What it does |
|---|---|---|
| `listen` | `127.0.0.1` | The address to listen on. `0.0.0.0` is every address of the machine |
| `addresses` | `127.0.0.1` | The IPv4 addresses that DNS gives for this server, separated by spaces |
| `ldap_port`, `ldaps_port` | `10389`, `10636` | LDAP, and LDAP over TLS |
| `gc_port`, `gcs_port` | `13268`, `13269` | The global catalog, and the same over TLS |
| `kerberos_port`, `kpasswd_port` | `10088`, `10464` | Kerberos, and password changes |
| `dns_port` | `10053` | DNS |
| `smb_port` | `10445` | File sharing, for SYSVOL and NETLOGON |
| `mapper_port`, `rpc_port` | `10135`, `10049` | Remote procedure calls over TCP |
| `web_services` | `true` | Active Directory Web Services |
| `web_port` | `19389` | Its port. Microsoft's module only looks at 9389 |
| `kdc_proxy` | `false` | Kerberos over HTTPS. See [Signing in](sign-in.md) |
| `passkeys` | `false` | The account site, for passkeys. See [Passkeys](passkeys.md) for this and the next three |
| `passkey_addresses` | none | The addresses that people open it at, if not this server's name with `https_port` |
| `passkey_domain` | none | The domain that passkeys belong to, if not this one |
| `synced_passkeys` | `true` | Take passkeys that a person's devices share |
| `openid` | `false` | Let web applications sign people in. See [Web applications](web-applications.md) |
| `https_port` | `10443` | The port of Kerberos over HTTPS and the account site |
| `ticket_hours` | `10` | How long a Kerberos ticket lasts |
| `renew_days` | `7` | How long it can be renewed. `0` turns renewing off |
| `clock_skew_minutes` | `5` | How far a client's clock may be off |
| `kerberos_armoring` | `supported` | `off`, `supported` or `required`. See [Signing in](sign-in.md) |
| `encrypted_timestamps` | `true` | Accept the older proof of a password, which Windows needs |
| `replicate_seconds` | `15` | How often to pull changes from other servers, 1 to 86400 |
| `replication_address` | none | The address and LDAPS port that other servers use for this one, if a forwarder changes them |
| `allow_netlogon` | `false` | Netlogon secure channels, which Windows and Samba members need. Keeps an MD4 hash of each computer's password |
| `netlogon_kerberos` | `false` | The same channel set up with Kerberos, with no hash. Tested with Samba 4.22 only |

Clients expect the standard ports: 53, 88, 135, 389, 445, 464, 636, 3268, 3269 and 9389.

## What is in the home folder

| Name | What it is |
|---|---|
| `bloodwood.conf` | The settings |
| `db/` | The directory: accounts, groups, policies, DNS records, schema |
| `secrets.key` | The key that password keys are encrypted with in `db/`. Without it nobody can sign in |
| `machine.secret` | This server's own password |
| `sysvol/` | The files of Group Policy |
| `sysvol.whole` | Says that this server has all of those files |
| `tls/ca.pem` | The authority that clients trust. This one file may be given to anybody |
| `openid.key` | The key that signs tokens for web applications, made when `openid` is first on |
| `tls/server.pem`, `tls/server.key` | The certificate for TLS and Kerberos, and its key. You can put your own there. See [certificates](../certificates.md#the-servers-own-certificate) |
| `partners` | On a server that joined: whom it joined through, and that server's authority |
| `ldapi` | The socket that the admin commands use, while the server runs |

## Back up and restore

Stop the server, copy the whole home folder, and start it again. The copy holds every secret of the
domain, so protect it like the original.

To restore, stop the server and put the copy in its place. Do this only when the domain has **one**
server. With more than one, a server that goes back in time hands out numbers that the others have seen
already, and they miss changes. Remove the broken server instead and [join a new one](servers.md).

There is no way to restore one object from a backup. The [recycle bin](accounts.md#the-recycle-bin)
does that.

## Upgrade

1. Stop the server and copy its home folder.
2. Build the new version, and start it with the same home.

The settings file is never rewritten. A setting that is new keeps its default until you add its line.
What a new version adds to new forests, such as console property pages, is not added to an old one.
[Passkeys](passkeys.md#what-changes-on-upgrade) are the exception.
There is no test that upgrades from one version to the next, which is why the copy comes first.

Files from before 29 December 2026 may still say `allow_rc4`, `allow_unsigned` or
`allow_cleartext_bind`. The lines are ignored when they say `false`. When one says `true` the server
does not start, because what it allowed is gone. [Where Bloodwood is going](../direction.md) says what to
use instead.

## When it goes wrong

| It says | Do this |
|---|---|
| `Cannot reach the server at lab/ldapi. Is it running?` | Start it, or point `--home` at the right folder. Run the command as the user that runs the server |
| `Another Bloodwood server is using lab` | One is running already with that home |
| `Another setup is at work in lab` | If none is, an `init` was cut off. Remove `lab/setup.lock` |
| `lab already has a database` | `init` never overwrites. Choose another folder, or remove that one yourself |
| `Cannot read share/schema/attributes.tsv` | Run it in the source folder, or use `--schema` |
| `Unknown setting 'x' on line 12` | A typing error, or a setting from another version |
| A port is in use | Change it in the settings, or use `--port-offset` when you create the forest |

The server writes one line for each thing worth knowing to its output. There is no log file unless you
send the output to one.

**Roadmap:** [settings](../roadmap/settings.md), [releases](../roadmap/releases.md).
