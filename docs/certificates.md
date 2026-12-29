# Sign-in with certificates

A user or computer can prove who it is to Kerberos with a certificate instead of a password, for
example one on a smart card. This is PKINIT ([RFC 4556](https://www.rfc-editor.org/rfc/rfc4556)), with
Microsoft's rules for finding the account ([MS-PKCA](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-pkca/)).
It is off until you trust an authority.

## Set it up

You need a certificate authority. Bloodwood does not issue users' certificates.

```sh
# Trust the authority that issues the certificates themselves, not only the root above it.
bloodwood certificate trust issuing-ca.pem --home lab

# Tie a certificate to an account. This is not needed when it carries the account's SID.
bloodwood certificate map ann ann.pem --home lab

# Publish the authority's list of revoked certificates.
bloodwood certificate publish issuing-ca.crl --home lab

bloodwood certificate list --home lab
```

With MIT Kerberos, name both authorities in `krb5.conf` and sign in:

```sh
# pkinit_anchors = FILE:/path/to/lab/tls/ca.pem
# pkinit_anchors = FILE:/path/to/issuing-ca.pem
kinit -X X509_user_identity=FILE:ann.pem,ann.key ann
```

To make an account use its certificate only, run `bloodwood user flag ann smartcard-required on`.
Its password becomes random, and Kerberos and LDAP refuse any that is set later. A certificate cannot
be used to change a password, so a stolen card cannot leave one behind.

## What a certificate needs

- It comes straight from a trusted authority and is in date.
- Its purposes include smart card logon, Kerberos client or TLS client, and it may sign.
- It belongs to the account beyond doubt. Either it carries the account's SID, in Microsoft's
  extension or in a `tag:microsoft.com,2022-09-14:sid:` name, or `altSecurityIdentities` names this
  exact certificate or key (issuer and serial number, key identifier, or key hash).

A matching name or e-mail address alone never counts, because names can be asked for. Windows
accepted such matches until 2025.

## Revocation

An authority without a published list is taken at its word. Once it has a list, the list has to stay
current: after its end date nobody can sign in with that authority's certificates until a new one is
published. A list older than the published one is refused. Only lists in the directory count. The server does not fetch lists from the web or ask
OCSP servers, and it does not read delta lists.

Disabling the account also stops a lost card at once. Tickets that are already out last until they
end, ten hours by default.

## Left out on purpose

| Old way | Instead |
|---|---|
| Sending the reply key to the client's RSA key | A fresh key for each sign-in, so a stolen card cannot open old recordings |
| The 1024-bit Diffie-Hellman group | P-256, or the 2048-bit group |
| MD5 and SHA-1 signatures | SHA-256, SHA-384 and SHA-512 |
| Finding the account by name alone | The SID, or an exact mapping |
| The messages of Windows 2000 and XP | The ones from RFC 4556 |

SHA-1 is still used in two places where the protocol fixes it: a checksum of the request, beside a
stronger one from newer clients, and the way older clients derive the reply key.

## The server's own certificate

`bloodwood init` and `bloodwood join` make a certificate that serves TLS and Kerberos. A server that
was set up before this feature has one for TLS only, and says so in its log. To use a certificate of
your own, put it in `tls/server.pem` with its key in `tls/server.key`. It needs a P-256 key, the
purposes for a server and a KDC, and the names that clients look for.
