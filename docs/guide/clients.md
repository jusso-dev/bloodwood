# Clients and members

A **member** is a machine with an account in the domain. It lets domain users sign in to it. A
**client** only talks to the directory.

Members look for the standard ports, and for the domain in DNS. Create the server
[for other machines](setup.md#a-server-for-other-machines), and give those machines its address as their
DNS server.

**Who may join a machine:** Domain Admins, Administrators and Account Operators, and whoever got the job "Create, delete
and manage computers" for the unit. Ordinary users may not, unless `machine-quota` is raised.

## Linux with SSSD

```sh skip
adcli join --domain corp.example.test -U Administrator
```

Then `/etc/sssd/sssd.conf`, readable by root only:

```ini
[sssd]
domains = corp.example.test
services = nss, pam
[domain/corp.example.test]
id_provider = ad
access_provider = ad
ad_domain = corp.example.test
krb5_realm = CORP.EXAMPLE.TEST
ad_gpo_access_control = disabled
```

Restart SSSD, and `id ann` shows the user with their groups. Needs no change on the server.

## Samba with winbind

Samba needs the Netlogon secure channel. Choose one in the server's settings:

- `netlogon_kerberos = true`, with `client use krb5 netlogon = yes` in `smb.conf`. For Samba 4.22 or
  newer. No password hash is kept. **Prefer this.**
- `allow_netlogon = true`, for older versions.

Then `net ads join -U administrator --use-kerberos=required` and start `winbindd`.

## Windows

Windows Server 2025 has been tested, as a member server. Set `allow_netlogon = true`, and join as
`administrator@corp.example.test`, not `CORP\Administrator`: a machine outside the domain would try NTLM
for the short name. [What was tried, and what failed](../windows-test.md).

## LDAP programs

Any LDAP version 3 program works, over TLS or signed with Kerberos. Give it `tls/ca.pem` to trust, and
sign in with `ann@corp.example.test`, `CORP\ann` or a distinguished name.

```sh skip
LDAPTLS_CACERT=lab/tls/ca.pem ldapsearch -H ldaps://dc1.corp.example.test:10636 -D ann@corp.example.test -W \
    -b DC=corp,DC=example,DC=test '(sAMAccountName=ann)' memberOf
```

A password on a connection without TLS is refused. So is every search without a sign-in, except for the
server's own description.

From the terminal of the server, `bloodwood search` does the same without a password:

```sh
bloodwood search '(objectClass=group)' cn | tail -1
```

**Changes with a condition.** A program that reads, thinks and writes can send the assertion control
(RFC 4528), so that nothing is changed if the object is different by then. With OpenLDAP:
`ldapmodify -e '!assert=(description=old text)'`. It works for changes, renames and deletions. When the
condition is false the answer is `assertionFailed` (122). On a search or an addition the request is
refused. A condition on something that the caller may not read is never true.

## Follow what changes

| Way | Good for |
|---|---|
| **DirSync** (`1.2.840.113556.1.4.841`) | A program that copies accounts elsewhere. Each answer has a cookie, and the next search with it returns only what changed since |
| **Change notification** (`1.2.840.113556.1.4.528`) | A program that waits: the search stays open and reports each change. It takes the filter `(objectClass=*)` only |
| `uSNChanged` | Simple programs: search for a higher number than last time. The numbers belong to one server |

DirSync over the whole domain needs the right "Replicating Directory Changes", which administrators
have. With the flag "object security" any account can use it, and sees what it may read.

## Microsoft's PowerShell module

Active Directory Web Services are on by default, on port 19389. The module only looks at 9389,
which is where a server with the standard ports has them. Every message is encrypted, with Kerberos. Microsoft's WCF libraries work with it.
The module itself (`Get-ADUser` and the rest) has **not been run** against it yet. `web_services = false`
turns them off.

## When it goes wrong

| What happens | Look at |
|---|---|
| The domain is not found | The machine's DNS server, and [DNS](dns.md#when-it-goes-wrong) |
| The join is refused | The account's rights, and the clock |
| Windows: "the trust relationship failed" | `allow_netlogon` is off, or was turned on after the machine got its password. Join again |
| LDAP: `strongerAuthRequired` | The program sent a password without TLS. Use LDAPS |
| Certificate errors | Give the program `tls/ca.pem`, and use the name in the certificate, not the address |

**Roadmap:** [LDAP](../roadmap/ldap.md), [RPC and members](../roadmap/domain-services-rpc.md).
