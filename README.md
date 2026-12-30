<p align="center"><img src="docs/assets/banner.svg" alt="Bloodwood: an open-source alternative to Active Directory, written in Blood" width="100%"></p>

Bloodwood is a directory server that Active Directory clients can use: LDAP,
Kerberos, DNS and password changes over one directory, with an admin command
line, and a desktop console to administer it. It is written entirely in the
[Blood](https://blood-lang.org) programming language.

> [!WARNING]
> **Bloodwood is for labs only. Do not put real accounts or real networks behind it.**
>
> Blood is pre-alpha. Its cryptography and TLS have not been audited, and its
> ownership checker is documented as accepting some unsafe programs. Bloodwood
> adds its own unaudited AES, Kerberos and access control code on top. It is an
> experiment in what the language can do.

It is an early release. Linux machines and Windows Server 2025 can join a domain,
sign users in and apply Group Policy.

It is a rewrite, not a copy: [legacy features are left out and modern ones come
in](docs/direction.md).

[![What Active Directory should have been: play the film, 52 seconds](docs/film/cover.png)](https://films.middler.io/bloodwood)

[Play the film](https://films.middler.io/bloodwood), 52 seconds. [About it](docs/film/README.md): what is real in it, and who made the music.

## The console

A desktop program that does the job of Active Directory Users and Computers: search first, the
directory as a tree and a list, properties beside the list instead of in a stack of windows, nested
membership at a glance, who may do what and which password policy counts for whom in plain words, the web applications that people sign in to, every job from the keyboard,
light and dark. It signs in with a password or a Kerberos ticket.

![The Bloodwood Console: a tree of folders, the people in Engineering, and one person's properties open beside the list](docs/assets/console/user-properties.png)

![The members of the group All staff, with each group inside it and that group's members indented under it](docs/assets/console/group-members.png)

![Searching the whole domain for "ma" lists people, groups and folders with where each one is](docs/assets/console/search.png)

![The new user form open beside the list, with the domain's password rules under the password boxes](docs/assets/console/new-user.png)

![Handing jobs over: the service desk is given password resets and unlocking for the folder People](docs/assets/console/give-access.png)

![Dark mode: a locked-out account, with an Unlock button and its properties](docs/assets/console/dark-mode.png)

The pictures show the real program, signed in to a lab server with a made-up company in it. They were
drawn into memory by the toolkit's renderer; **the console has not yet been used in a real window**.
[docs/console.md](docs/console.md) says how to build and use it, what host code Blood's `ui` package
brings, and what is missing.

## What works, and with which clients

Everything here has been used by software that Bloodwood did not write.

| Feature | Tested with |
|---|---|
| Domain join and machine accounts | Windows Server 2025, `adcli`, Samba `net ads join` |
| User and group lookup, sign-in through PAM | SSSD (`ad` provider) |
| LDAP search, add, change, rename, delete, paging, sorting, list views | OpenLDAP tools |
| LDAPS and StartTLS (TLS 1.3) | OpenLDAP, OpenSSL |
| Signed and encrypted LDAP with Kerberos (GSSAPI, SPNEGO) | OpenLDAP, `adcli`, SSSD, Impacket |
| Kerberos tickets with AES-256 and AES-128 | MIT Kerberos, macOS Heimdal |
| Password sign-in with SPAKE, which gives a listener nothing to try passwords against | MIT Kerberos |
| Kerberos over HTTPS, for people outside the network (off by default) | MIT Kerberos |
| Passkeys: a small site where people add them, sign in and remove them (off by default) | Chromium and Firefox, with simulated authenticators |
| OpenID Connect, so that web applications sign people in with their account, and hear when they sign out or leave (off by default) | Apache `mod_auth_openidc`, Chromium and Firefox. By hand: [Grafana](docs/guide/app-grafana.md), [Gitea](docs/guide/app-gitea.md) and [Nextcloud](docs/guide/app-nextcloud.md) |
| One address for all web applications, which another server takes over when the first is lost (off by default) | The same, in Chromium |
| Kerberos armoring (FAST), which hides sign-ins and can be required | MIT Kerberos |
| Sign-in with certificates, such as those on smart cards (PKINIT), over P-256 or the 2048-bit group | MIT Kerberos, with OpenSSL as the authority |
| Following changes with DirSync and change notifications | ldap3 |
| PAC with user, group and signature data | Samba `net ads kerberos pac dump` |
| Constrained and resource-based delegation, and protocol transition | MIT `kvno` |
| Password changes that explain which rule failed | MIT `kpasswd`, `adcli` |
| SYSVOL and NETLOGON shares over SMB 3, always signed | Samba `smbclient` |
| Remote procedure calls for users, groups, names and shares (SAMR, LSA, SRVSVC) | Samba `rpcclient` and `net rpc`, Impacket |
| The same calls over TCP, signed or encrypted with Kerberos, with an endpoint mapper | Samba `rpcclient`, Impacket |
| Group Policy: create, edit, link, delete, filter and delegate policies | `samba-tool gpo`, Microsoft's GroupPolicy module |
| A member applying a policy | Windows Server 2025, `samba-gpupdate` |
| Active Directory Web Services: search and change objects, passwords, group membership, domain and forest information | Microsoft's WCF client for .NET (not yet the PowerShell module) |
| Member servers with a Netlogon secure channel (off by default) | Windows Server 2025, Samba winbind |
| The same channel set up with Kerberos, with no password hash kept (off by default) | Samba 4.22 winbind |
| Trust between two forests: sign-in, file access and group membership across it | MIT Kerberos, OpenLDAP, Samba |
| DNS records that clients use to find the server | `dig`, `adcli`, SSSD |
| Conditional DNS forwarding, so that trusted forests find each other | `dig`, MIT Kerberos |
| DNS updates signed with Kerberos | BIND `nsupdate -g` |

Several servers can share a domain. Each takes changes and pulls the others'
changes over TLS, and conflicts settle the same way everywhere. Password changes
and lockouts are passed on at once. SYSVOL files are
changed on the PDC emulator and copied to the rest. The operations master roles
move between servers with `bloodwood roles take` or `samba-tool`. This uses
Bloodwood's own protocol, so a Windows domain controller cannot take part.

It also has password and lockout policies, fine-grained password policies,
access control lists with inheritance, AdminSDHolder protection, Protected
Users, tombstones, a recycle bin that restores group membership, and schema extension over LDAP.

The [roadmap](ROADMAP.md) lists every Active Directory feature found so far,
with sources and an honest status for each. Of 6,382 items, about 950 work and
have tests, about 620 are partial, 315 are legacy and left out on purpose, and
**the rest are not started**. The large missing pieces are trusts with Windows domains, replication with Windows servers,
issuing certificates, and the AD LDS, AD CS, AD FS and AD RMS roles.

## What has been tested, and what has not

[docs/evidence.md](docs/evidence.md) lists it on one page, with the results.
[CHANGELOG.md](CHANGELOG.md) says what changed, and what to do about it on an upgrade.

## Tested with real Windows

Windows Server 2025 joined a Bloodwood domain on 28 December 2026, in a private
network on Azure that was deleted afterwards. The machine ran Microsoft's own image
and tools, and the server ran commit `3ed9d2f` with a new forest.

**A member of the domain.** Windows finds the domain controller and trusts its
secure channel.

![A Windows Server 2025 desktop. nltest reports that the domain controller was found and that the secure channel is verified.](docs/assets/windows/member.png)

**Microsoft's own console.** Active Directory Users and Computers shows the
accounts and groups in Bloodwood's directory.

![Active Directory Users and Computers showing the Users container of corp.example.test.](docs/assets/windows/users-and-computers.png)

**Group Policy, both ways.** Microsoft's tools created the policy "Windows proof" on
Bloodwood, and Windows applied it.

![Group Policy Management listing the policy Windows proof, enabled and linked to corp.example.test.](docs/assets/windows/policy-console.png)

![A registry value reads "Set by Group Policy from Bloodwood", and gpresult says the policy came from dc1.corp.example.test.](docs/assets/windows/group-policy.png)

**An ordinary user.** Ann signs in with an AES-256 Kerberos ticket, can read SYSVOL
and cannot write to it.

![An ordinary user lists the policies in SYSVOL and is refused when writing a file there.](docs/assets/windows/ordinary-user.png)

[docs/windows-test.md](docs/windows-test.md) says how the test was done, what else was
checked and what did not work.

## Try it

You need Blood 0.0.25 and Clang 16 or later. See the
[Blood install instructions](https://github.com/anomalyco/blood#install).

```sh
git clone https://github.com/jusso-dev/bloodwood && cd bloodwood
blood build bloodwood.main -o build/bloodwood

# Create a forest. The administrator's password is read from standard input.
echo 'Red-Gum-Sap-2027' | build/bloodwood init --domain corp.example.test --home lab

# Run the server on loopback, on high ports. It needs no root access.
build/bloodwood serve --home lab
```

In another terminal:

```sh
echo 'New-Gum-Leaf-99' | build/bloodwood user add ann --name 'Ann Lee' --home lab
build/bloodwood group add staff --home lab
build/bloodwood group add-member staff ann --home lab

ldapsearch -x -H ldap://127.0.0.1:10389 -b '' -s base defaultNamingContext
dig @127.0.0.1 -p 10053 _ldap._tcp.dc._msdcs.corp.example.test SRV
```

[The guide](docs/guide/README.md) takes it from there: accounts, password policies, handing jobs over,
Group Policy, more servers, trusts, and members. It also says where each of Microsoft's tools went.
`build/bloodwood help` lists every command. To use Kerberos clients without
touching your system's settings, point `KRB5_CONFIG` at a file of your own, as
[tests/interop/host.sh](tests/interop/host.sh) does.

## Security defaults

Old protocols such as NTLM, RC4, SMB 1 and 2, and LDAP without signing or encryption
are not switched off here. They are not in it. [docs/direction.md](docs/direction.md) lists what is
left out, what to use instead, and what comes next. One weak option remains as a
switch in `lab/bloodwood.conf`, and it starts off:

| Setting | Default | What it allows |
|---|---|---|
| `allow_netlogon` | `false` | Netlogon secure channels, which Samba and Windows members need. The server then keeps an MD4 hash of each computer's password |

`netlogon_kerberos` is off for another reason. It lets members set up that channel
with Kerberos, which is stronger and needs no hash. Only Samba 4.22 has been tested
with it so far, so it stays off until a Windows member has been too.

`encrypted_timestamps` is on, because Windows has no newer way to prove a password to
Kerberos. Turn it off when every client uses MIT Kerberos, as SSSD and adcli do. They sign
in with SPAKE, and a recorded encrypted timestamp can be used to try passwords offline.

A new domain needs 14-character passwords, remembers 24, and locks an account
for 15 minutes after 10 wrong guesses. Ordinary users cannot add computers.
Secrets are encrypted on disk with a key in `lab/secrets.key`.

## How it is built

Protocol code is pure. The packages that parse untrusted input have no
permission to open files or sockets, and the Blood compiler enforces that. One
program owns the sockets and the disk.
[ARCHITECTURE.md](ARCHITECTURE.md) explains the design.

```sh
blood test                              # unit, property and fuzz tests
tests/interop/lab.sh start /tmp/lab     # a lab with test accounts
tests/interop/host.sh /tmp/lab          # clients on this machine
tests/interop/replication.sh /tmp/lab /tmp/lab2   # two servers
tests/interop/all.sh                    # everything, side by side
tests/docs/run.py                       # the steps in the guide
tests/console/e2e.sh                    # the console against a lab; build console.e2e.main first
```

The Linux tests run in a container. [tests/interop/README.md](tests/interop/README.md)
explains how.

## Licence and trademarks

Bloodwood is under the [MIT licence](LICENSE). It is written from public
specifications and contains no code from Samba or any other GPL project.

Bloodwood is not affiliated with, endorsed by or supported by Microsoft. Active
Directory and Windows are trademarks of Microsoft Corporation.
