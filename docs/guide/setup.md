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
know, and says which. When its address or a port has changed, it corrects its own records in [DNS](dns.md).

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
| `db/` | The directory: accounts, groups, policies, DNS records, schema. Also which sessions web applications have from this server. That part stays here and goes to no other server |
| `secrets.key` | The key that password keys are encrypted with in `db/`. Without it nobody can sign in |
| `machine.secret` | This server's own password |
| `sysvol/` | The files of Group Policy |
| `sysvol.whole` | Says that this server has had all of those files |
| `tls/ca.pem` | The authority that clients trust. This one file may be given to anybody |
| `openid.key` | The key that signs tokens for web applications, made when `openid` is first on |
| `tls/server.pem`, `tls/server.key` | The certificate for TLS and Kerberos, and its key. You can put your own there. See [certificates](../certificates.md#the-servers-own-certificate) |
| `tls/applications.pem` | Put it there yourself, if web applications have an authority of their own. See [Signing out](web-applications.md#signing-out) |
| `partners` | On a server that joined: whom it joined through, and that server's authority |
| `home.id` | Which folder is this server's own, so that it notices when it runs from a copy. Changing the rights or the owner of `secrets.key` makes it think so too. That loses nothing, but with several servers it does not act in its roles, and makes no accounts, until it has reached the others |
| `sysvol.before-…` | Policy files with changes that no other server had, set aside before [newer ones replaced them](servers.md#policy-files-after-that). Delete it when you have looked at it |
| `dns.registered` | What this server last wrote about itself into DNS. It writes again when its address or ports differ from that |
| `ldapi` | The socket that the admin commands use, while the server runs |

## Back up

A backup is a copy of the whole home folder, made while the server is stopped. A copy of a running server
is not a backup: files change while they are copied.

<!-- not run here: tests/lifecycle does these steps -->
```sh skip
# In the server's window press Ctrl-C, and wait for "bloodwood: stopped". Then:
cp -Rp lab backup-2026-12-30
bloodwood serve --home lab
```

- **The copy holds every secret of the domain.** Whoever has it can become anybody. Encrypt it, and keep it away
  from the server.
- **With several servers** stop only one and copy that. The others go on, and each has the whole directory.
  Copy the one with the PDC emulator role now and then, because the policy files start there
  (`bloodwood roles`).
- **How often:** what changed after the last backup is lost when you need it. With two servers you need it far
  less often. And never let the only backup get older than 180 days, see below.
- **Snapshots of a virtual machine are no backup.** The server cannot see that one was put back unless another
  server tells it. See [below](#a-snapshot-of-the-only-server).
- **Try it.** Put a copy on another machine without a network once, and sign in there.

## Restore

First find out which of these it is:

| What happened | What to do |
|---|---|
| Something was deleted by mistake | Take it from the [recycle bin](accounts.md#the-recycle-bin), not from a backup |
| The server was killed, or the power failed | Start it again. Whatever it had confirmed is there |
| The disk was full | Make room. The server says `NOTHING CAN BE SAVED` and refuses changes until then, and goes on by itself afterwards |
| The only server is broken | [Put the backup back](#put-a-backup-back) |
| One of several servers is broken | [Remove it and join a new one](servers.md#a-server-that-is-gone-for-good). That is simpler than a restore, and nothing is lost |
| All servers are gone, and there is a backup of one | [Begin again from one server](servers.md#all-servers-are-gone) |

### Put a backup back

This works on the same machine or on another one. The other machine needs the `bloodwood` program, the same or a
newer version, and nothing else. When its address is different, change `listen` and `addresses` in
`bloodwood.conf` before the start, and `replication_address` as well if that is set. The server then corrects its own records in DNS, and says so. If there are other
servers it waits until it has heard from one. Clients have to
find it at its new address, so change where they look for DNS, if that was this server.

**Never run the original and the copy at the same time.** Both would be one and the same server, with one account and
the same roles, and what they do would clash. If the old machine may come back, disconnect it first.

<!-- not run here: tests/lifecycle does these steps -->
```sh skip
# The broken server is stopped. Keep its folder until you are sure.
mv lab broken
cp -Rp backup-2026-12-30 lab
bloodwood serve --home lab
```

The server notices that it runs from a copy, and says:

```text
this folder is a copy, such as a backup that was put back. This server goes on under a new identity, asks the others for what it is missing, and takes new RIDs
```

That line is right and needs no action. From then on nothing that it does can be mistaken for something from
before. New accounts get numbers from 100,000 further on, so that none gets the security identifier of an account
that was made after the backup and is lost now.

Sign in, and look at a few accounts: `bloodwood user list`. If all your servers are gone,
[disable whoever left since the backup, take back rights that people have lost since, and then take the roles](servers.md#all-servers-are-gone). Then go through the rest of what the backup does not know.

### What changed after the backup

Whatever changed after the backup is gone, unless another server has it. **The server cannot tell you what that was.** Ask the people team, look
through your tickets and mail, and go through this list. The first two lines come first, and before you [take the roles](servers.md#all-servers-are-gone), because they let somebody in:

| Since the backup | It is now | Do this |
|---|---|---|
| **Somebody left, and you disabled them** | **Enabled again, with their old password** | [Disable them](accounts.md#somebody-leaves) again, before you tell anybody that people can sign in |
| You took somebody out of a group, or limited an application to a group | They are in it again, and the limit is gone | Do it again |
| Somebody started, and you made their account | Gone | Make it again. It is a new account: give it its groups, and whatever it had rights to by itself. **Web applications see somebody new**, see below |
| Somebody changed their password, or you reset it | They have the one from before, which they may not remember | [Reset it](accounts.md#users). If the old one had leaked, do that at once |
| You replaced the [secret of an application](web-applications.md#replace-a-secret-while-people-work) | The old one counts, so the application says that its secret is wrong | Make a new one, and give it to the application. Do not put the old one back there, least of all if it had leaked |
| Somebody signed in to a [web application](web-applications.md#when-the-server-stops-or-is-gone) | Not known here, so nothing here ends that session | If somebody must not have access any more, end their sessions in the application |
| A computer joined, or changed its own password. Windows does that every 30 days | It cannot sign in | Join it again |
| You changed Group Policy, a password policy, DNS or the `bloodwood.conf` | As it was | Do it again |
| You replaced the server's certificate | The old one is back | [Replace it](sign-in-address.md#prepare-it-on-a-quiet-day) again, and hand out its `ca.pem` |

**When an account had to be made again,** a web application does not connect it with what the person did there before: it goes by an identifier that no two accounts share, and that cannot be
given to another one. Ask whoever looks after the application to move the person's things over. They need both identifiers. `bloodwood user show NAME` has the new one, under `identifier`. The
old one is in the application, as `sub`, or on [the disk of an old server](servers.md#one-of-the-old-servers-comes-back) if that can still be read.

A program that follows changes with DirSync is told once that its cookie is not valid, and starts again by itself.

**A backup that is older than 180 days** (`tombstoneLifetime`) must not go back into a domain with other servers.
They have forgotten what was deleted meanwhile, so the old copy would still have it. They refuse such a server and
say why. They can only do that for deletions that they have forgotten since they run a version of 30 December 2026
or later, so do not rely on it. With the recycle bin on, a deletion is remembered for twice as long.

### A snapshot of the only server

When the disk or the virtual machine of the only server is put back, the folder looks as it always did, and nobody can
tell the server. It would give new accounts numbers that lost ones had, and whatever those could open is then open to
the new ones. So before its first start delete `home.id`:

```sh skip
rm lab/home.id
bloodwood serve --home lab
```

It then leaves out 100,000 numbers, and says `the first start of this version here`. If it has run already, stop it and
do this now: accounts that are made afterwards are safe. With several servers you need not do this. See
[a snapshot was put back](servers.md#a-snapshot-was-put-back).

## Upgrade

### One server

<!-- not run here: tests/lifecycle does these steps -->
```sh skip
# 1. Press Ctrl-C in the server's window, wait for "bloodwood: stopped", and make a copy.
cp -Rp lab before-upgrade
# 2. Build the new version, and start it with the same home.
blood build bloodwood.main -o build/bloodwood
build/bloodwood serve --home lab
# 3. Look around.
build/bloodwood user list
```

People keep their passwords, computers stay joined, and tickets from before stay good. Nobody can sign in
while the server is stopped, so do it when that does no harm.

### Several servers

One after the other. The old and the new version work together, so the domain goes on.

1. Begin with a server that holds no roles (`bloodwood roles`). Do the steps above on it.
2. Wait until `bloodwood repl` says `in step` on it and on the others, and nothing about waiting.
3. Go on with the next one. The server with the roles comes last.

Do not leave the versions mixed for long, and do not put a backup back meanwhile: an older server does not notice as
surely that somebody has gone back in time, and cannot tell whose policy files are newer. What only the new version knows,
such as
[passkeys](passkeys.md#what-changes-on-upgrade), waits until the server with the schema role has it.

### Back to the old version

Only with the copy from step 1: stop the server, move the folder away, and put the copy in its place. What
changed since is lost. An old version may start with a folder that a new one has used, but do not count on it. It
refuses settings that it does not know, for one. **With several servers do not go back with one of them.** An old
version does not notice that it has gone back in time. Remove that server instead and join it again. If an old version
has run in the folder of a new one all the same, the new one says that `the history of this server's starts is lost`, and
takes a new identity when it hears from the others. Nothing is lost by that.

### What an upgrade changes

The settings file is never rewritten. A setting that is new keeps its default until you add its line.
What a new version adds to new forests, such as console property pages, is not added to an old one.
[Passkeys](passkeys.md#what-changes-on-upgrade) are the exception.

Since 30 December 2026 a server notes which folder is its own, in `home.id`. A folder without that note may be an
upgrade or an old backup, and the server cannot tell. So at the first start of this version it leaves out 100,000
numbers for new accounts, and says so:

```text
the first start of this version here. New accounts get numbers from a later block, in case this folder is an old backup
```

There are a thousand million numbers, so this does not matter. With several servers, one that does not have the `rid`
role makes no accounts for the few seconds until it has asked the one that does.

`tests/lifecycle` upgrades a domain with one server and one with two from the version of 29 December 2026, and does
the restores on this page. [What has been tested](../evidence.md) has the results.

Files from before 29 December 2026 may still say `allow_rc4`, `allow_unsigned` or
`allow_cleartext_bind`. The lines are ignored when they say `false`. When one says `true` the server
does not start, because what it allowed is gone. [Where Bloodwood is going](../direction.md) says what to
use instead.

## When it goes wrong

| It says | Do this |
|---|---|
| `Cannot reach the server at lab/ldapi. Is it running?` | Start it, or point `--home` at the right folder. Run the command as the user that runs the server |
| `Another Bloodwood server is using lab` | One is running already with that home |
| `Another setup is at work in lab` | If none is, an `init` or `join` was cut off. Remove what it made, which is the whole folder `lab` if that did not exist before, and begin again. After a `join`, look at `bloodwood server list` on another server first: if the new name is there, [remove it](servers.md#a-server-that-is-gone-for-good) |
| `this folder is a copy` | It runs from a backup, or somebody copied or moved the folder to another disk. Nothing to do, as long as **the original does not run any more**. With several servers, start the others too: until it has heard from them it does not act in its roles. If it does, stop one of the two now |
| `another server knows later changes of this one` | An old snapshot of the disk was put back. It deals with that, except for accounts that share an identifier, which `bloodwood repl` names. See [servers](servers.md#a-snapshot-was-put-back) |
| `NOTHING CAN BE SAVED` | The disk is full or broken. Make room. It goes on by itself |
| `lab already has a database` | `init` never overwrites. Choose another folder, or remove that one yourself |
| `Cannot read share/schema/attributes.tsv` | Run it in the source folder, or use `--schema` |
| `Unknown setting 'x' on line 12` | A typing error, or a setting from another version |
| A port is in use | Change it in the settings, or use `--port-offset` when you create the forest |

The server writes one line for each thing worth knowing to its output. There is no log file unless you
send the output to one.

**Roadmap:** [settings](../roadmap/settings.md), [releases](../roadmap/releases.md).
