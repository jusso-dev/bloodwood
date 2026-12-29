# Signing in

People and machines sign in with Kerberos and get a ticket. With the ticket they reach every service in
the domain without typing the password again. NTLM does not exist here.

**Who may:** everybody with an account that is enabled, not locked, not expired and within its logon hours. The settings on this
page are lines in `bloodwood.conf` and need a restart, so only whoever runs the server can change them.

## What a client needs

- The realm: the domain's name in capitals, `CORP.EXAMPLE.TEST`.
- The server. Clients that use the domain's [DNS](dns.md) find it by themselves.
- A clock that is right within five minutes (`clock_skew_minutes`).

To try it without touching the system's own settings, give a client a file of its own:

```sh
cat > krb5.conf <<CONF
[libdefaults]
 default_realm = CORP.EXAMPLE.TEST
 dns_lookup_kdc = false
[realms]
 CORP.EXAMPLE.TEST = {
  kdc = 127.0.0.1:$((10088 + ${DOCS_OFFSET:-0}))
  kpasswd_server = 127.0.0.1:$((10464 + ${DOCS_OFFSET:-0}))
 }
CONF
```

Then, with MIT Kerberos installed:

<!-- not run by the test -->
```sh skip
export KRB5_CONFIG=$PWD/krb5.conf
kinit ann
klist
kpasswd ann
```

`klist -e` shows `aes256-cts-hmac-sha1-96` for a normal ticket.

The [console](../console.md#with-a-kerberos-ticket) can use the ticket too, with
`kinit -c FILE:$HOME/tickets ann`.

## How the password is proved

| Way | When | What somebody who records it can do |
|---|---|---|
| SPAKE | MIT Kerberos, SSSD and `adcli` use it by themselves | Nothing: there is nothing to try passwords against |
| Inside armor (FAST) | When the client has another ticket already, usually its computer's | Nothing without that ticket |
| Encrypted timestamp | Windows, and other clients that know no SPAKE | Try passwords offline, as fast as their hardware can |
| [Certificate](../certificates.md) | When you trust an authority | Nothing |

| Setting | Default | Change it when |
|---|---|---|
| `encrypted_timestamps` | `true` | Set `false` when every client uses MIT Kerberos. Windows can then not sign in outside armor |
| `kerberos_armoring` | `supported` | `required` refuses people who sign in without armor. Computers never need it, since the armor comes from them. `off` hides that it is there |
| `ticket_hours` | `10` | Shorter tickets limit what a stolen one is good for |
| `renew_days` | `7` | How long a ticket can be renewed without the password |

Members of **Protected Users** get tickets for four hours, and no service can act for them.

## From outside the network: Kerberos over HTTPS

With `kdc_proxy = true` the server also takes Kerberos messages over HTTPS, on `https_port` (10443), at
`/KdcProxy`. Someone at home can then sign in without a VPN. It is off by default, because whoever can
reach the port can try passwords. Keep the [lockout](passwords.md) on.

The client checks the certificate in `tls/server.pem`, so that has to carry the name that clients use.
In `krb5.conf`:

```text
[realms]
 CORP.EXAMPLE.TEST = {
  kdc = https://dc1.corp.example.test:10443/KdcProxy
  kpasswd_server = https://dc1.corp.example.test:10443/KdcProxy
  http_anchors = FILE:/path/to/ca.pem
 }
```

The server answers for its own domain and passes nothing on. Only MIT Kerberos has been tested with it.

## Let a service act for its users

A web server that reads a database **as the person using it** needs delegation. From narrow to wide:

1. **Resource-based.** The database's account lists who may act towards it
   (`msDS-AllowedToActOnBehalfOfOtherIdentity`). Set it with Microsoft's or Samba's tools.
2. **Constrained.** The web server's account lists the services that it may go to:
   `bloodwood user set web msDS-AllowedToDelegateTo=HTTP/db.corp.example.test`.
3. **Unconstrained**, the flag `trusted-for-delegation`. The service gets the user's whole ticket and can
   go anywhere with it. Avoid it.

The flag `sensitive-not-delegated` on a user, or membership of Protected Users, stops all three.

## When it goes wrong

| Client says | Why |
|---|---|
| `Client not found in Kerberos database` | No such account, or the wrong realm |
| `Preauthentication failed` | Wrong password |
| `Client's credentials have been revoked` | The account is disabled, locked or expired, or it is outside of its logon hours |
| `Password has expired` | It has to be changed. `kinit` asks for a new one |
| `Clock skew too great` | The clocks differ by more than `clock_skew_minutes` |
| `KDC policy rejects request` | Armor is required and the client sent none, or a certificate is |
| `KDC has no support for encryption type` | The client only offers old types. AES is needed |
| `Server not found in Kerberos database` | No account has that [service name](accounts.md#service-names-and-key-files) |

When a password was just changed at another server, this one asks the PDC emulator before it refuses.

**Limits:** no ticket in a cloud, no ticket for a [passkey](passkeys.md) yet, no cross-realm trust with anything but
[another Bloodwood forest](trusts.md).

**Roadmap:** [authentication](../roadmap/authentication.md).
