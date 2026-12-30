# Where Bloodwood is going

Bloodwood is a rewrite, not a copy. It keeps what current Windows and Linux clients need from a
domain, drops what is only there for old ones, and adds what people expect from a sign-in service now.

## What is left out

These are gone for good. No setting brings them back.

| Left out | Use instead |
|---|---|
| NTLM, Digest and WDigest | Kerberos, or a certificate |
| DES and RC4 in Kerberos | AES |
| Passwords and unsigned sessions on clear LDAP connections | TLS, or Kerberos signing and encryption |
| LDAP version 2, and reading the directory without signing in | LDAP version 3, signed in |
| Account passwords stored so that they can be read back | Keys only |
| SMB 1, 2.0 and 2.1 | SMB 3 |
| WINS, NetBIOS names on the network and mailslots | DNS |
| Replication by e-mail, and FRS for SYSVOL | Replication over TLS |
| Windows NT domain controllers, mixed mode, and forest levels before Windows Server 2016 | A forest at the 2016 level |
| Matching a certificate to an account by name | The account's SID, or an exact mapping |
| WS-Federation, WS-Trust, and OAuth's implicit and password grants | OpenID Connect |

The [roadmap](../ROADMAP.md) marks each of these items as `left out`, with its replacement.

A settings file from before may still say `allow_rc4 = false` and the like. The server ignores those
lines, and refuses to start when one of them says `true`.

## What stays although it is old

| Kept | Why |
|---|---|
| AES with SHA-1 in Kerberos | Windows has the SHA-2 types off by default |
| The Netlogon secure channel, with an MD4 hash of each computer's password (off by default) | Windows members need it until they are tested with the Kerberos form |
| Encrypted timestamps, unless `encrypted_timestamps` is off | Windows knows no better way outside armor, and a server that is behind with a password needs them for a moment |
| A first message in the form of SMB 1 | Some clients begin that way. The server answers with SMB 3 or not at all |
| HMAC-MD5 in one Kerberos checksum | Services that ask for a ticket in a user's name have to send it |
| MD5 over the body of a ticket request | Windows sends it, inside an encrypted part |
| The password of a trust, sealed but readable by the server | Both forests need it to make their keys |
| SHA-1 in two places of certificate sign-in | The protocol fixes them. See [certificates.md](certificates.md) |

Each goes when current clients stop needing it.

## What comes next

[The modern list](roadmap/modern.md) has everything, with sources. The order is by how much each one
protects or helps, and by whether real clients can test it:

1. **Passkeys**: people can add them and sign in to the account site ([guide](guide/passkeys.md)). Kerberos
   tickets for them are still to come.
2. **OpenID Connect**: web applications can use the same accounts, and hear when somebody signs out or leaves
   ([guide](guide/web-applications.md)). Tokens for other services are still to come.
3. **SCIM and events**, so that other systems hear about joiners, leavers and risky sign-ins at once.
4. **Keys that quantum computers cannot break**, first for TLS.

Here already:

- **Passwords that cannot be guessed from a recording.** SPAKE replaces the encrypted timestamp, so
  somebody who listens to a sign-in has nothing to try passwords against.
- **[Certificates](certificates.md)** in their modern form only.
- **Kerberos over HTTPS**, for people outside the network.
