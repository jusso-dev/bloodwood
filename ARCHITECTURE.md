# Architecture

Bloodwood has one program and a set of packages. The packages hold all the
protocol and directory logic and cannot touch the outside world. The program
owns the sockets, the clock and the disk.

```text
               app (bloodwood)
     event loop, TLS, storage, admin CLI
                    |
                    dc
   LDAP, KDC, kpasswd, DNS, locator, SMB, RPC, web services
     |        |       |       |        |        |
   ldap    krb pki   gss     dns   smb rpc ndr  web   wire formats
           passkey openid                       http
     |        |       |       |        |        |
     +--------+--- asn1 ------+--------+--------+
                    |
                   dir
  schema, object tree, search, updates, accounts
          |                    |
         sec                 crypt
   SIDs, ACLs, SDDL     AES, Kerberos profiles
```

The console is a second program, a client of the first:

```text
          console (bloodwood-console)
     window, drawing, TLS to one server
                    |
                  admin
   the console's logic: LDAP session, lists,
   forms, jobs. Bytes in, bytes out
                    |
          ldap   dir   sec   asn1
                  gss   krb
```

It signs in with a password over TLS, or with a Kerberos ticket. For the second, `pkg/krb` reads the cache
file that `kinit` wrote and makes and checks the messages, `pkg/gss` frames them, and the program only opens
the file and the connection to the KDC. The server has to prove itself with its certificate and with the
ticket. The two are not bound together, since the TLS package does not give out the certificate it checked.

`pkg/admin` has no host access either, so its tests run it against the server's own session code with
no sockets. It asks for nothing that another LDAP client could not: the server checks every request.
A save removes the value that was read and adds the new one, so a change made by someone else in
between fails the whole save instead of being overwritten.

## Rules

**Parsers have no permissions.** Every package under `pkg/` declares `caps: []`,
and the compiler refuses code there that opens a file or socket. A bug in a
parser can produce a wrong answer, but it has no direct way to reach the system.
The LDAP, Kerberos, DNS, GSS, BER, SMB, RPC, binary XML and security
descriptor parsers each have a test that feeds them damaged input.

**Protocol code does no I/O.** An LDAP session takes bytes in and puts bytes
out. The KDC, the DNS server and the password service each take one message and
return one. Tests call them directly, with a chosen clock and random bytes.

**One thread owns the directory.** The event loop handles one event at a time,
so there are no locks and no half-made changes for another client to see. A
slow request delays the others, which is acceptable in a lab.

## The directory (`pkg/dir`)

Every object is in memory. `put` replaces a whole object and updates the
indexes: by name, GUID, attribute value and link target.

- **Names.** An attribute that refers to another object stores its internal id.
  Renaming or moving an object therefore never leaves an old name behind.
- **Transactions.** `begin` starts one, and the first old version of each
  changed object is kept. The caller saves the result of `writes` as one atomic
  batch, then calls `commit`. If the save fails, `abort` puts everything back.
- **Replication stamps.** Each attribute records its version, time, originating
  server and update number, as MS-ADTS section 3.1.1.1.9 describes. Conflict
  resolution needs these, so they were there from the start.
- **Schema.** A new forest is made from the tables in `share/schema`. After that
  the schema comes from the directory's own objects, so clients can extend it.
- **Access.** `Viewer` is the caller's identity. Reads, filters and writes all
  check it. A filter on an attribute the caller cannot read is undefined rather
  than false, so searches cannot be used to guess hidden values.
- **Secrets.** Credential attributes are never returned by a read or matched by
  a filter, whoever asks.

A search may ask for `isDeleted;x-change` (an option for private use, RFC 4512 section 2.5). For a deleted object it gives
the time, the server's invocation id and the update number of the change that deleted it. Everything that went with one
request has the same, on every server, so the console and `bloodwood trash` can bring it back together. `whenChanged` would
not do: it moves when something goes that the tombstone points to, and each server has its own.

## Replication (`pkg/dir/replicate.blood`)

Each server keeps an up-to-dateness vector: the newest change it has seen from
every other server. It sends that vector to a partner and gets back what it is
missing. Attributes, names, descriptors and single link values each carry their
own stamp, and the newer stamp wins.

A server that went back in time would give new changes numbers that others have seen, and they would skip them. So
it takes a new identity (`Dit.renew_identity`) and throws away its RIDs when it notices. At its start it compares
the inode and change time of `secrets.key` with what it noted in `home.id`, which no copy can keep.

A snapshot looks the same, so the others have to tell. `pkg/dir/lives.blood` gives every start of a server a random
number, and that history travels with the up-to-dateness vector. Two histories of one server that part somewhere mean that
it went back, and to where. Update numbers alone would not do: work on the old state soon reaches the same ones. Every
request between servers carries the history, so a server checks it before it gives away changes, RIDs, files or a role.
After that the lives that did not count are published too (`Past.voided`), so that a third server which heard of them asks
again for what it missed. SYSVOL has a history of its own, a chain of numbers that each follow from the one before and from what the files look
like (`Past.files`). A PDC emulator that went back (`Past.files_stale`) compares it with that of every other server, and
takes the files of one that is ahead.

When tombstones are removed, the newest deletion from each server is remembered (`Dit.forgotten`). A partner whose
vector does not cover them may still hold what was deleted, so nothing is exchanged with it.

Some edits are fine alone but clash together. The merge repairs these with new
changes that replicate in turn:

- Two objects with one name: the newer keeps it, and the other gets a `CNF:` name.
- An object whose parent was deleted elsewhere moves to LostAndFound.
- Two moves that would make a loop: one object moves to LostAndFound.
- An object deleted on one server and changed on another stays deleted.
- Two accounts with one name: the older becomes `$DUPLICATE-` and its RID.

`replicate_tests.blood` makes random changes on three servers, syncs them in random
order and checks that all three end up equal. It runs the real directory code,
not a model of it.

New servers join with an administrator's password over TLS. Each server's address and
certificate authority then stand in the directory (`pkg/dc/contact.blood`), so every
server pulls from every other, signed in with its own machine account. A server whose
address changed tells the others when it next pulls from them. The RID master hands out
blocks of RIDs, so servers never give two accounts the same SID.

### Operations master roles (`pkg/dir/roles.blood`, `pkg/dc/roles.blood`)

The server that wants a role asks its holder. The holder writes the new name down and
stops acting before it answers, so two servers never act in one role. The client that
asked waits, and so do its later requests on that connection. Nobody else waits.

- **The PDC emulator owns SYSVOL**, and the others copy from it. So its role only moves
  once both servers have the same files. Files opened before the move turn read-only.
- **Seizing** takes a role without asking, for a holder that cannot be reached. A holder
  that takes the connection is alive and would go on acting, so then `roles take` and
  the web services refuse. Writing `fSMORoleOwner` over LDAP, which `samba-tool` does,
  always works, as it does in Active Directory. A seized
  RID master role skips 10,000 RIDs, and the count of RIDs handed out never goes back.
- **After a restart** a holder waits until it has heard from another server and has tried
  them all, because its roles may have been seized. An administrator can tell it to go ahead by seizing them.
- Schema changes are referred to the schema master, and changes to the list of
  partitions to the domain naming master.

## Storage (`app/storage.blood`)

Records go in Blood's `kv` package, one per object plus one for server state.
Each transaction is one synced batch. Secret attributes are sealed with
AES-256-GCM, bound to their object and attribute, under a key that is kept in a
separate file.

## Cryptography (`pkg/crypt`)

Hashes, HMAC, PBKDF2 and GCM come from Blood's standard library. The standard
library does not expose the AES block cipher that Kerberos needs, so
`pkg/crypt/aes.blood` has one. It computes S-boxes instead of looking them up,
so that memory access does not depend on secrets. `pkg/crypt/edwards.blood` adds points on
edwards25519 for SPAKE, which the standard library keeps to itself, in constant time. RC4 and
DES are not here at all. MD4 is, for the Netlogon channel of Windows members, and stays
unused unless `allow_netlogon` is on. The S4U2Self request checksum is HMAC-MD5 because
MS-SFU fixes it.

## Sign-in with certificates (`pkg/pki`, `pkg/dc/certificates.blood`)

`pkg/pki` reads and writes certificates, signed messages and revocation lists, and holds the
2048-bit Diffie-Hellman group. `pkg/dc` decides who a certificate belongs to. Neither touches a
private key: the program checks and makes signatures with Blood's `tls` package, behind a small
service called `PublicKeys`. A certificate has to pass that package's stricter parser before
anything read from it counts. [docs/certificates.md](docs/certificates.md) has the rules.

## Sign-in with a password (`pkg/dc/spake.blood`, `pkg/dc/doubt.blood`)

SPAKE takes two messages from the client. The server keeps no state between them: what it has to
remember goes to the client and back in a cookie sealed with a key that every domain controller has.

A password that was just changed elsewhere may not have arrived yet. When a sign-in fails, the server
asks the PDC emulator to check the same request. That is impossible for SPAKE, because the server's own
password is part of its first answer. So there it asks beforehand, waits at most half a second, and
refuses SPAKE if the PDC emulator has a newer password. The client then sends an encrypted timestamp,
which can be checked there. When those are off, it hears that this server is not available, and tries
the next one.

## Kerberos over HTTPS (`pkg/http`, `app/proxy.blood`)

A client that cannot reach the KDC's port posts the same messages to `/KdcProxy`. `pkg/http` reads one
request and gives one response, and refuses anything that two readers could take differently: repeated
or odd lengths, chunked bodies, bare line ends. The server answers for its own domain only and never
passes a message on, so it cannot be used to reach other machines. These connections last 20 seconds at
most and get a quarter of all places, at most 64, so that a crowd outside cannot shut out the clients
inside.

## Passkeys (`pkg/passkey`, `pkg/dc/site.blood`, `pkg/dc/site_page.blood`)

`pkg/passkey` holds what the WebAuthn standard says: CBOR in its one form, the data of an authenticator, the
rules for a new passkey and for a sign-in, and the form in which the directory keeps one
(`msDS-KeyCredentialLink`). It checks no signatures, because that needs the TLS package. The program does,
through `PublicKeys`, as it does for certificates.

`site.blood` answers the account site on the HTTPS port: one page with its script, and a few requests in JSON.
A question to a browser is a random value with an end and a keyed hash over both, what it is for and whom
it is for, so nothing is kept until it is answered. An answer counts once. Visits are kept in memory by the
hash of what the browser holds, and each request looks at the account again. Requests that change something
need the site's own `Origin` and a JSON body, which a page elsewhere cannot send.

Using a passkey writes nothing to it. The directory merges the values of a link one by one, so a value that
was rewritten at one server would bring back a passkey that another server has just removed.

`site_page.blood` is the only script in the project. It puts what the server says on the page as text, and its
headers forbid anything from another place.

A forest from before this learns the two attributes from the server with the schema role
(`Core.prepare_passkeys`).

## Web applications (`pkg/openid`, `pkg/dc/openid.blood`, `app/openid.blood`)

`pkg/openid` holds the rules of OpenID Connect: forms, return addresses, requests, PKCE and tokens. An
application is a `serviceConnectionPoint` in the configuration, with its addresses in
`serviceBindingInformation` and the hash of its secret in `keywords`.

The browser arrives at `/openid/authorize` and gets the account site's page. Its script passes the request on as
it came, and the server checks it again at each step, so nothing about a request is kept before the person has
signed in. The page goes back with a code. Codes and access tokens are kept in memory by their hash, and each use
looks at the account, its password, its passkey and its groups again. The entry has to say that an application
is public. One with neither that nor a secret counts as damaged.

The program keeps the key that signs tokens and offers it as `TokenKey`. It is not the key for TLS and Kerberos,
so nothing that was signed for one purpose is good for another.

`pkg/dc/sign_out.blood` remembers which sessions applications have because of a sign-in here: a random name for each, which
the application learns in its ID token, with the browser and the account behind it. Each is a small record in the server's own database, beside the directory
and not part of it: no other server gets it, because applications only believe the one with the address and the key that they
know. It is written before the application gets its token. When the session has to end, the record says so, and it goes when the
application has confirmed that, or has refused it with the one answer that the standard has for this (400). So stopping the server at any moment loses nothing. Once a second it
looks at some of them again (`Core.review_links`), in rounds that begin when the directory has changed or a minute is over. What
a browser asks for can only end sessions of that same browser, so nothing depends on whether a request's token is genuine.

`app/sign_out.blood` tells the applications. Finding an address by name waits for as long as the system's resolver likes, and the
server has one thread. So it starts its own program again as `tell-application` for each application that has to hear something,
sixteen at most, and hands it the signed notices on standard input. That program connects, checks the certificate, tries each
notice once, and writes one line for each to standard output. The server decides what to try again, and when.

## File sharing and remote procedure calls (`pkg/dc/smb_session.blood`, `rpc_*.blood`)

An SMB session is bytes in and bytes out, like an LDAP one. It signs clients in
with the same Kerberos code that LDAP and DNS use, and refuses any message that is
not signed. The files come from a small service, `Files`, that the program
provides. Named pipes carry RPC to `rpc_session.blood`, which puts fragments
together and hands each call to its interface.

The account calls are a second door to the same directory. Each one checks the
caller's directory rights and makes ordinary directory changes, so nothing is
allowed there that LDAP would refuse.

Over TCP nothing outside the connection says who the client is. It can ask for a
port or a domain controller, and set up a secure channel. Everything else needs a
Kerberos sign-in that signs or encrypts each message (`rpc_shield.blood`).

Windows needs a few more doors than other clients. `rpc_directory.blood` looks names
up for a machine that is joining, `dfs.blood` turns `\\domain\SYSVOL` into a server's
name, and `rpc_machine.blood` answers the questions that administration tools ask
about the server itself.

A policy's folder in SYSVOL has no permissions of its own. They are worked out from
the policy's directory object every time (`share_access.blood`), so the two cannot
drift apart. A client may set permissions that match, or that are wider. Stricter ones
are refused, because nothing would enforce them.

The Netlogon secure channel only comes in its AES form, and every call on it must
be sealed. Its key comes from an MD4 hash of the computer's password. The protocol
allows nothing better, so the feature is a switch that starts off. That hash is
kept under a type that Kerberos never uses.

Newer members can set the channel up with Kerberos instead (`netlogon_kerberos`). The
ticket shows which computer is calling, and Kerberos seals and numbers each message,
so there is no Netlogon key and no hash. A computer may only open a channel for the
account on its own ticket. The specification does not say what goes in the fields that
used to prove knowledge of the key, or how a new password is protected. Bloodwood
sends zeros and relies on the sealed connection, and Samba 4.22 agrees with both.

SYSVOL has one owner, the PDC emulator. The other servers send it a list of their
files with hashes, and it answers with what to change. They refuse writes
themselves, because the next copy would undo them.

Of the directory replication interface (MS-DRSR), only what administration tools need
is there: name lookups, service names, and lists of controllers, sites and role holders
(`rpc_directory.blood`, `rpc_controllers.blood`). Replication itself is not.

## Web services (`pkg/web`, `pkg/dc/web_*.blood`)

Microsoft's PowerShell module for Active Directory does not use LDAP. It sends SOAP
messages in a binary form of XML, over .NET's own message framing, on port 9389.
`pkg/web` reads and writes all three layers. `web_session.blood` takes a connection
from its preamble through a Kerberos sign-in to sealed messages. It refuses clients
that only want signing.

The services add no rules of their own. Each request becomes the same search or
change that LDAP makes, with the same access checks and in the same transaction
code, so the two cannot disagree about who may do what. `web_view.blood` turns
objects into XML and errors into SOAP faults.

Two more endpoints hold the actions that have no LDAP equivalent (`web_accounts.blood`
and `web_topology.blood`): password changes, group membership through nested groups,
name translation, and one-call descriptions of the domain, the forest and its
controllers. They use the caller's rights for every attribute they return.

A search is a cursor that belongs to one connection. A connection may have five, and
each lasts at most 30 minutes, as on Windows.

## DNS forwarding (`app/forward.blood`)

A zone can be a conditional forwarder: questions about its names go to other servers.
The event loop never waits for them. Each question has its own socket, port and
number, and an answer counts only if all of them match. Clients with the same question
share one answer, which also stops two servers that forward to each other from
passing a question round for ever.

## Trusts (`pkg/dc/trust.blood`)

A trust is one password that both forests know. The KDC in a user's forest seals a
referral with a key made from it. The other KDC opens the referral, drops every SID
that the partner has no say over, adds the local groups that list the user, and
issues a ticket for its own service. Neither side learns the other's secrets.

Only the direct partner's own users are accepted. Visitors never get a ticket for the
KDC itself, and delegation stops at the border. A test plays a dishonest partner that
claims to be an administrator, a user of this domain and a user of a third one, and
checks that every claim is dropped or refused.

## Tests

| Where | What it does |
|---|---|
| `blood test` | Unit tests of every package, with servers that exchange changes in memory |
| `tests/interop` | Clients that others wrote, each against its own lab |
| `tests/lifecycle` | Upgrades, backups, restores and accidents, with real servers |
| `tests/console` | The console through a day of work, off screen |
| `tests/docs` | The steps in the guide |

[docs/evidence.md](docs/evidence.md) says what they cover and what they do not.

## Growing to cover the roadmap

| Area | Where it goes |
|---|---|
| Replication with Windows servers | MS-DRSR over RPC, feeding the merge that exists now. |
| Trusts with Windows | Creating them over LSA, and chains of trust through several domains. |
| AD LDS | The same `dir` package without the account rules. |
| AD CS, AD FS and AD RMS | Separate programs that use `dir` through LDAP. |

## Differences from Windows

- The KDC works out group membership for each service ticket again, instead of
  copying it from the ticket-granting ticket. Changes take effect sooner.
- The built-in Administrator account is never locked out.
- Ticket requests must carry the checksum that RFC 4120 requires. Windows
  accepts requests without it.
- A bind with a name and an empty password is refused. Windows treats it as
  anonymous.
- String comparison ignores case but not accents. Windows ignores both.
