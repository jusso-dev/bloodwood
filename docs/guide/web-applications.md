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
| `--sign-out` | Where the application wants to hear that a session is over. See [Signing out](#signing-out) |
| `--after-sign-out` | Where people may go when they have signed out. One address, letter for letter |
| `--public` | For a program on a person's computer, which cannot keep a secret. It gets none |

`bloodwood app secret wiki` makes a new secret, and the old one stops working. `bloodwood app delete wiki`
removes the application. To change the addresses that it takes people back at, delete it and add it again.
Its sessions from before then no longer hear of sign-outs. The two addresses for signing out change with `bloodwood app set`. While `openid` is off, `app add` works and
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

**The application's own session goes on** until the application ends it. Give it an address for [signing out](#signing-out), so
that it hears when somebody has signed out or left.

## Signing out

An application keeps a session of its own after a sign-in, often for hours. Tell Bloodwood where the application wants to
hear that a session is over, and it says so within seconds, or half a minute with tens of
thousands of sessions:

```sh
bloodwood app set wiki --sign-out 'https://wiki.example.test/oauth2/callback?logout=backchannel' --after-sign-out https://wiki.example.test/bye
bloodwood app list
```

The application's documentation calls the first address the **back-channel logout** URL. The one above is that of
`mod_auth_openidc`: its redirect URI with `?logout=backchannel` after it. `none` instead of an address takes it away.

| What happens | What applications hear |
|---|---|
| Somebody presses **Sign out** at the account site, or an application sends them there to sign out | Every application that they signed in to since they opened that browser, and in the last seven days. Other browsers and devices go on |
| Somebody else signs in with the same browser | The same, for the one before |
| An administrator switches the account off, deletes it, or has it change its password at the next sign-in. Or it expires, its hours for signing in end, or its password changes | Every application the person signed in to at this server, from any browser. This includes a password that people change themselves. A lockout ends nothing |
| The passkey that somebody signed in with is removed | The sessions that it began |
| The person leaves the application's group | That application |

A change that was made at another server counts once it has been replicated.

**The server has to reach the application** at that address, by name and with TLS 1.3. The certificate has to come from an
authority that the server's computer trusts. When applications have an authority of their own, put its certificate in
`tls/applications.pem` in the server's home, as PEM. Then only the authorities in that file count for this. The server reads it
each time, so it need not start again.

The server's output has a line for each: `was told that a session is over`, or why not. When an application cannot be reached, or answers
anything but `200`, `204` or `400`, the server tries again after 5 seconds, 15 seconds, one minute, five minutes, and then every quarter of an hour **for seven
days**. A new address in `--sign-out` counts from the next try. After seven days it says `was NOT told`, and the application's session
goes on until the application ends it.

### Who is signed in, and what is waiting

```sh
bloodwood app list
```

Under each application the list says how many sessions it has from this server, and what has not reached it:

```text
wiki  Team Wiki
    sessions from this server  12
    HAS NOT HEARD of 2 sign-out(s) yet: wiki.example.test port 443 does not answer
    back to  https://wiki.example.test/oauth2/callback
    hears of sign-outs at  https://wiki.example.test/oauth2/callback?logout=backchannel
```

Any administrator may see it. A session counts from the sign-in, or from the last time that the person came back from the same
browser, for seven days. The server cannot know when an application has ended one by itself.

### When the server stops, or is gone

| What happens | Who is still signed out in time |
|---|---|
| The server stops, is killed, or its computer restarts | Everybody. It keeps the sessions and the waiting sign-outs in `db/`, and goes on after the start. An account that was switched off at another server meanwhile is noticed then |
| The server is upgraded from commit `46b87a5` of 30 December 2026, or an older one | Whoever signs in to an application after the upgrade. The older version forgot sessions when it stopped |
| A backup or a snapshot is put back | Whoever was signed in when it was made. The server does not know who came after that, and says so when it notices. End those sessions in the applications, or wait until they end |
| The application is removed by mistake, and [restored](accounts.md#the-recycle-bin) | Everybody, up to seven days after their sign-in |
| **The server is gone for good**, and there are others | **Nobody.** Each server has its own address and key, and applications take no notice of another one. The others do not know these sessions either. End the sessions in the applications. If you have a backup of the lost server and have **not** [removed it](servers.md#a-server-that-is-gone-for-good) from the domain yet, you can put that back instead. See [Several servers](servers.md#a-server-that-is-gone-for-good) |

### Sign out from the application

Applications find the address for this by themselves (`end_session_endpoint` in the discovery document). The browser goes to
Bloodwood, is signed out of everything it signed in to from there, and comes back to `--after-sign-out`.

With `mod_auth_openidc`, link to the redirect URI with `?logout=` and that address, encoded:
`https://wiki.example.test/oauth2/callback?logout=https%3A%2F%2Fwiki.example.test%2Fbye`.

When the application does not say which session it means, Bloodwood asks the person first, because any page on the web can hold
such a link:

![The question that somebody sees who follows a link to sign out: Sign out? This signs you out of Team Wiki, and of everything else](../assets/site/sign-out.png)

## How it is kept safe

- A browser is only ever sent back to an address that you registered. Any other request ends at the account site
  with a message.
- A code is only good for the application and the address that asked for it, and only with the secret half of
  its PKCE challenge. When one comes twice, the server takes back the access token that it gave for it and logs `CAME TWICE`.
- Tokens are signed with a key made for this alone, `openid.key` in the server's home. Whoever has it can
  pretend to be anybody to every application, so guard it like the rest of that folder. To replace it, stop the
  server, delete the file and start again. An application that remembers keys for a while refuses sign-ins until it asks
  for them again.
- A request to sign out only ends sessions of the browser that it comes from, whatever it says. The browser goes on to a
  registered address, or stays.
- A notice of a sign-out is signed with the same key, is of a kind of its own that cannot pass for a sign-in, and is good for two
  minutes. The server sends it only over TLS, to a certificate for the right name, and follows no redirects.
- An application's entry that somebody has damaged lets nobody in.
- The old ways that hand out tokens through the browser or take the password in the application are not there.

**Whoever may write to the applications in the directory** (`CN=OpenID Connect,CN=Services` in the configuration)
can send people's sign-ins to an address of their own, and have the server connect to an address over TLS. By default those are Domain Admins, Enterprise Admins and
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
- **The server remembers a session for seven days** after the last sign-in from that browser. An application that keeps people
  signed in for longer is not told after that. So let applications end theirs within a week.
- One account can have 200 such sessions at a server. With one more the oldest ends. A server holds 50,000. When there is no
  room for another one it says so, and that one does not end by itself.
- An application only hears from the server that people signed in at, [and from no other](#when-the-server-stops-or-is-gone).
- Applications that only know front-channel logout, with frames in the browser, hear nothing. Browsers block most of that by now.
- For somebody in hundreds of groups the application's link for signing out may get too long. The account site's own button works.
- No tokens for calling other services, and no RS256.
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
| `cannot be told of a sign-out yet: … an authority that is not trusted here` | See [Signing out](#signing-out) for `tls/applications.pem` |
| `… is for another name` | The application's certificate has to have the name in `--sign-out` |
| `… do not agree on TLS` | The application's web server has to offer TLS 1.3 |
| `cannot be told of a sign-out yet: the name … is not known here` or `does not answer` | The server's computer cannot find or reach the application. Try `curl` with the address from there |
| `bloodwood app list` says `HAS NOT HEARD of …` | The line says why. The server goes on trying for seven days. Do not wait for it with somebody who must not get in: end their session in the application |
| `NOTHING CAN BE SAVED about who is signed in to web applications` | The disk is full. Sign-ins go on. Make room before the server stops. Otherwise it forgets the newest sessions, and that people signed out meanwhile |
| `… could not be read and are forgotten` when the server starts | Some records of sessions were damaged. Those people sign in again as usual, but their sessions from before do not end by themselves |
| `cannot be told of a sign-out yet: … answers with 404` or another number | Something answers, but not the application's own page for this. Compare the address in `--sign-out` with its documentation. While an application is being replaced this is normal, and it hears of it afterwards |
| `THE SESSIONS OF WEB APPLICATIONS CANNOT BE READ` when the server starts | The disk may be failing. Look at it, and end the sessions of people who left in the applications |
| `cannot be told … before some of the 5000 notices that wait for it are gone` | The application has not heard of sign-outs for a long time. Put its address right. Then this one goes as well |
| `did not take the news of a sign-out: … answers with 400` | The application does not accept it. Its clock and its issuer have to be right, and it has to accept ES256. An application that has started again since the sign-in may not know the session any more |
| `… is not registered for the address that it wants you to go to after signing out` | Register it with `bloodwood app set wiki --after-sign-out`, letter for letter |
| The server does not start: `openid = true needs passkeys = true` | Turn both on |

## What changes on upgrade

Nothing, until you turn it on. The server then makes `openid.key`, and the first `bloodwood app add` makes the
container for applications. The schema does not change. Turning the setting off keeps the applications.

Applications from before 30 December 2026 work as they did. Give them their addresses for signing out with `bloodwood app set`.

After commit `46b87a5` the server remembers sessions when it stops, see
[above](#when-the-server-stops-or-is-gone). Nothing has to be done for it. An older version that is started with the same folder
leaves the records alone.

**Roadmap:** [modern additions](../roadmap/modern.md), NEW-010 to NEW-020, NEW-039 and NEW-040.
