# DNS and sites

Clients find the domain through DNS. Bloodwood answers for its own zones, keeps them in the directory,
and writes the records that clients look for by itself.

**Who may:** the commands act as the administrator. Machines that have joined may update their own
records, with a signed update. So may any account that has signed in, for a name that nobody has yet.
Unsigned updates are refused.

## Zones and records

```sh
bloodwood dns zones
bloodwood dns list
bloodwood dns add corp.example.test files A 10.1.0.20
bloodwood dns add corp.example.test www CNAME files.corp.example.test
bloodwood dns add corp.example.test @ MX 10 mail.corp.example.test
bloodwood dns add corp.example.test note TXT 'Lab network'
bloodwood dns add-zone lab.example.test
bloodwood dns add lab.example.test printer A 10.1.0.30
bloodwood dns remove lab.example.test printer A 10.1.0.30
```

`@` is the zone itself. Types are A, AAAA, CNAME, NS, PTR, TXT, MX (`PREFERENCE HOST`) and SRV
(`PRIORITY WEIGHT PORT TARGET`). A record made here may stay an hour in caches.

The server writes its own records, such as its address and the names that start with `_`, when it is created or
joins. When it starts after `addresses` or a port in the settings has changed, it takes out what is no longer right and
adds what is new, and nothing else. So a record that you change, add or remove by hand stays as you made it. (Another time to live alone does not
make its own address yours: when that address is no longer right, the record goes.) It notes
what it wrote in `dns.registered`. At the first start without that file, which is the first of a version from
30 December 2026 or later, it replaces its addresses only if none of them is right, and says which it took out. If one is right, it only adds those
that are missing. So do not change a port in the settings together with that first start, but afterwards.

Ask it:

<!-- not run by the test -->
```sh skip
dig @127.0.0.1 -p 10053 _ldap._tcp.dc._msdcs.corp.example.test SRV
```

## Names of another domain

Questions about another domain can go to its own servers. Two forests that [trust](trusts.md) each other
need this both ways.

```sh
bloodwood dns forward wattle.example.test 10.2.0.10 10.2.0.11
bloodwood dns unforward wattle.example.test
```

The port is 53 unless you add one, as in `10.2.0.10:10053`. For every other name the server says that it
is not responsible. It does not resolve names on the internet.

## Sites and subnets

A site is a place with a fast network. A client asks which one its address is in, and then uses the
servers there.

```sh
bloodwood site add Melbourne
bloodwood subnet add 10.2.0.0/16 Melbourne
bloodwood subnet list
bloodwood subnet delete 10.2.0.0/16
```

An address in no subnet counts as being in the server's own site. A site can also carry
[Group Policy](group-policy.md) links.

## When it goes wrong

| What happens | Do this |
|---|---|
| A client cannot find the domain | Its DNS server has to be this one, on port 53. See [a server for other machines](setup.md#a-server-for-other-machines) |
| It finds the name and cannot connect | `bloodwood dns list` shows which address and ports it was told. They are the ones from when the server was created |
| `There is no zone called 'x'` | `bloodwood dns zones` lists them |
| `That zone has records of its own, so it is not a forwarder` | Take out its records with `dns remove`. A whole zone can only be deleted with another LDAP program, such as `ldapdelete -r` with its distinguished name |

**Limits:** no zone transfers, no DNSSEC, no stub zones, no ageing of old records. Microsoft's DNS
console does not work with it, because the protocol it uses is not there.

**Roadmap:** [DNS and the locator](../roadmap/dns-locator.md).
