# Trusts

A trust lets people from one forest use services of another with their own account. Both forests have to
be Bloodwood. Trusts with Windows domains are not there yet.

**Who may:** the commands act as the administrator, and each side has to do its half.

## Set one up

Say `corp.example.test` and `wattle.example.test` should trust each other.

1. **Let the names be found.** On each side, forward the other's DNS names ([more](dns.md)):

   ```sh
   bloodwood dns forward wattle.example.test 10.2.0.10
   ```

2. **Look up what to type.** On each side:

   ```sh
   bloodwood trust list
   ```

   The first line gives the domain, its short name and its SID. The other side needs all three.

3. **Make the trust on both sides, with the same password.** Use a long random one. It is needed once.
   On `corp.example.test`, with the SID that `wattle.example.test` showed:

   ```sh
   echo 'Two-Forest-Handshake' | bloodwood trust add wattle.example.test --netbios WATTLE --sid S-1-5-21-1111111111-2222222222-3333333333
   bloodwood trust list
   ```

   Then the same on the other side, with the names the other way round.

| Option | Default | What it is |
|---|---|---|
| `--netbios` | none, required | The partner's short name |
| `--sid` | none, required | The partner's SID |
| `--direction` | `two-way` | `incoming`: people from **here** may use services **there**. `outgoing`: people from there may use services here. The other side takes the opposite |

The password needs at least 14 characters.

Give them access by putting them in a **domain local** group, by their SID. The other side finds it with
`bloodwood search '(sAMAccountName=ann)' objectSid`. Then, signed in as an administrator:

```sh skip
LDAPTLS_CACERT=wattle/tls/ca.pem ldapmodify -H ldaps://dc1.wattle.example.test:10636 -D administrator@wattle.example.test -W <<LDIF
dn: CN=Project files,OU=Groups,DC=wattle,DC=example,DC=test
changetype: modify
add: member
member: <SID=S-1-5-21-1111111111-2222222222-3333333333-1103>
LDIF
```

`bloodwood group add-member` cannot name them yet. Use domain local groups only. A global or universal
group refuses somebody who is new here, but not somebody who is in another group here already.

## Change the password, or end it

```sh
echo 'New-Handshake-Words-2' | bloodwood trust password wattle.example.test
bloodwood trust delete wattle.example.test
```

Do both on both sides, one right after the other. Between the two, people of the side that changed first
cannot get to the other.

## What a partner can and cannot do

- Its own users can come in. Users of a third forest that it trusts cannot.
- It cannot claim to be somebody from here, or an administrator: every SID that it has no say over is
  dropped.
- Visitors cannot have a service here act for them elsewhere.

## When it goes wrong

| What happens | Do this |
|---|---|
| `Server not found in Kerberos database` | DNS forwarding is missing on the user's side, or the trust is |
| Sign-in works, and access does not | The person is in no local group that has access |
| It stopped after a password change | Both sides need the same one. Set it again on both |

**Roadmap:** [topology](../roadmap/topology.md).
