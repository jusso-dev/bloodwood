# Sign in to web applications

A web application can let Bloodwood find out who somebody is, with **OpenID Connect**. The person is sent to
the [account site](passkeys.md), signs in there with a passkey or a password, and comes back. The application
learns their name and groups. It never sees the password.

This takes the place of AD FS and similar services. It is off by default.

**Who may:** whoever runs the server turns it on. Administrators add applications. After that everybody with a
user account that may sign in can use them, unless an application is for one group only. Computer accounts
cannot.

![The page that somebody sees who comes from an application: Sign in to Team Wiki](../assets/site/application.png)

## Turn it on

1. Set up the [account site](passkeys.md#turn-it-on) first, with `passkeys = true`. Browsers **and** applications have to
   reach it by its name and trust its certificate.
2. Turn this on in `bloodwood.conf` as well, and start the server again:

   ```sh
   sed -i.bak 's/^passkeys = .*/passkeys = true/; s/^openid = .*/openid = true/' lab/bloodwood.conf
   grep '^openid = true' lab/bloodwood.conf
   ```

   A settings file from before 30 December 2026 has no such lines. Add `openid = true` at its end.

| Setting | Default | What it does |
|---|---|---|
| `openid` | `false` | `true` lets the applications that you add sign people in. It needs `passkeys = true` |

The address, port and certificate are those of the account site.

## Add an application

Give it a client ID, and the address that it takes people back at. The application's own documentation calls
that the redirect URI or callback URL.

```sh
bloodwood app add wiki https://wiki.example.test/oauth2/callback --title 'Team Wiki'
bloodwood app list
```

The first command prints a secret, **once**. Copy it now. The directory only keeps a hash of it.

| Part | What it is |
|---|---|
| `wiki` | The client ID: small letters, digits, `-` and `.` |
| The addresses | One or more. They start with `https://`, or with `http://127.0.0.1`, `http://[::1]` or `http://localhost` for a program on the person's own computer. The application has to use one of them exactly, letter for letter. Only with `127.0.0.1` and `[::1]` may the port differ, because such programs get another one each time |
| `--title` | What people see on the sign-in page. Without it they see the client ID |
| `--group staff` | Only members of this group may use the application, directly or through other groups |
| `--public` | For a program on a person's computer, which cannot keep a secret. It gets none |

`bloodwood app secret wiki` makes a new secret, and the old one stops working. `bloodwood app delete wiki`
removes the application. To change its addresses, delete it and add it again. While `openid` is off, `app add` works and
reminds you to turn it on.

## Set up the application

Most applications need three things and find out the rest by themselves:

| They ask for | Give them |
|---|---|
| Issuer, provider or discovery address | `https://dc1.corp.example.test:10443`, the address of the account site without `/account`. Some want `/.well-known/openid-configuration` after it |
| Client ID | `wiki` |
| Client secret | What the command printed |

They also have to:

- use the **authorization code flow with PKCE** (method `S256`). Some have a switch for it.
- accept **ES256** as the signature of ID tokens.
- trust the authority that issued the account site's certificate. In a lab that is `tls/ca.pem` in the server's home.

For Apache with `mod_auth_openidc`, in the site's `<VirtualHost>`:

```text
OIDCProviderMetadataURL https://dc1.corp.example.test:10443/.well-known/openid-configuration
OIDCClientID wiki
OIDCClientSecret (the secret)
OIDCRedirectURI https://wiki.example.test/oauth2/callback
OIDCCryptoPassphrase (any long random text)
OIDCScope "openid profile email groups"
OIDCPKCEMethod S256
OIDCIDTokenSignedResponseAlg ES256
OIDCRemoteUserClaim sub
<Location />
  AuthType openid-connect
  Require valid-user
</Location>
```

With `OIDCRemoteUserClaim preferred_username` the application sees names instead of long identifiers. Then
somebody who later gets the user name of a person who left also gets what that person had in the application.

## What an application learns

It asks for scopes, and gets these claims in the ID token and from the userinfo address:

| Scope | Claim | From the directory |
|---|---|---|
| `openid` | `sub` | `objectGUID`. It never changes, so applications should remember people by it and not by name |
| `profile` | `preferred_username`, `name`, `given_name`, `family_name` | `sAMAccountName`, `displayName`, `givenName`, `sn` |
| `email` | `email` | `mail`. Nobody has checked that the person gets mail there |
| `groups` | `groups` | The names of the security groups that the person is in, directly or through others, at most 500 |

The ID token also says when the person signed in (`auth_time`) and how (`amr`): `pwd` for a password, `pop` and
`user` for a passkey.

An application can send `prompt=login` or `max_age` to have the person sign in anew, and `prompt=none` to ask
without showing anything.

## How long it lasts

| What | How long |
|---|---|
| The sign-in at the account site, which the next application can use without asking | 10 minutes |
| The code that the browser carries back | 1 minute, and once |
| The ID token | 5 minutes |
| The access token for the userinfo address | 10 minutes |

Codes and access tokens stop working when the account is switched off, its password changes, it leaves the
application's group, the application is deleted, the passkey that was used is removed, or the person signs out at
the account site in the same browser. A change that was made at another server counts once it has been replicated. A
[lockout](passwords.md) ends nothing that is there already.

**The application's own session goes on** until the application ends it. Bloodwood does not tell applications that somebody has
signed out or left.

## How it is kept safe

- A browser is only ever sent back to an address that you registered. Any other request ends at the account site
  with a message.
- A code is only good for the application and the address that asked for it, and only with the secret half of
  its PKCE challenge. When one comes twice, the server takes back the access token that it gave for it and logs `CAME TWICE`.
- Tokens are signed with a key made for this alone, `openid.key` in the server's home. Whoever has it can
  pretend to be anybody to every application, so guard it like the rest of that folder. To replace it, stop the
  server, delete the file and start again. An application that remembers keys for a while refuses sign-ins until it asks
  for them again.
- An application's entry that somebody has damaged lets nobody in.
- The old ways that hand out tokens through the browser or take the password in the application are not there.

**Whoever may write to the applications in the directory** (`CN=OpenID Connect,CN=Services` in the configuration)
can send people's sign-ins to an address of their own. By default those are Domain Admins, Enterprise Admins and
the server itself.

## Limits

- Tested with Apache's `mod_auth_openidc` from Debian 13, in Chromium and Firefox. Other applications have not been
  tried.
- An application needs a server part. A page that does everything in the browser cannot use this, because browsers
  only let the account site's own page read the answers.
- With several `passkey_addresses` the first one is the issuer, and the only one that applications can use.
- An application talks to one server. Each has its own address, key, codes and sign-ins, so if that server is down,
  nobody can sign in to the application.
- No refresh tokens, so an application that needs a new access token sends the person's browser again. During the
  ten minutes at the account site that happens without a question.
- No sign-out for all applications at once, no tokens for calling other services, and no RS256.
- There is no page in the console for this yet.

## When it goes wrong

| What you see | Do this |
|---|---|
| `There is no application with this client ID` | The client ID has a typing error, or capitals, or was not added at this forest |
| `… is not registered for the address that it wants you to go back to` | The address in the application differs from the registered one, perhaps by a `/` at the end. `bloodwood app list` shows it |
| `The request cannot be read` | The link is damaged, or has a field twice |
| The application says `PKCE is needed` or `invalid_request` | Switch PKCE on in the application, with `S256` |
| The application says `invalid_client` | The secret or the client ID is wrong, or an application added with `--public` sends a secret. `bloodwood app secret` makes a new one |
| `Sign in again` | The application wants a new sign-in, or the ten minutes are over |
| `Too many people are signing in` | The server holds 20,000 sign-ins to applications at a time. Try again in a minute |
| `bloodwood app list` says `DAMAGED` | Somebody changed the entry. Delete it and add it again |
| The application says `access_denied` | The person is not in the application's group. `mod_auth_openidc` shows a message about `target_link_uri` instead. The server's output has the reason |
| The application does not accept the token | It has to accept ES256, its clock has to be right, and its issuer has to be exactly the address in the discovery document |
| `That took too long` | The page was open for more than five minutes. Start again at the application |
| The server does not start: `openid = true needs passkeys = true` | Turn both on |

## What changes on upgrade

Nothing, until you turn it on. The server then makes `openid.key`, and the first `bloodwood app add` makes the
container for applications. The schema does not change. Turning the setting off keeps the applications.

**Roadmap:** [modern additions](../roadmap/modern.md), NEW-010 to NEW-020.
