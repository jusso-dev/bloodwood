# Sign in to web applications

A web application can let Bloodwood find out who somebody is, with **OpenID Connect**. The person is sent to
the [account site](passkeys.md), signs in there with a passkey or a password, and comes back. The application
learns their name and groups. It never sees the password.

This takes the place of AD FS and similar services. It is off by default.

**Who may:** whoever runs the server turns it on. Domain Admins and Enterprise Admins add applications and look after them. Others see
in the console which ones there are, without their sessions. After that everybody with a
user account that may sign in can use them, unless an application is for one group only. Computer accounts
cannot.

Has somebody left? See [Somebody leaves](accounts.md#somebody-leaves).

**Pages for single applications**, with every step and value, what works, and what you have to do by hand when somebody leaves: [Grafana](app-grafana.md),
[Gitea](app-gitea.md), [Nextcloud](app-nextcloud.md). Others work the same way when they know OpenID Connect. Before you rely on one, try the [list below](#try-an-application).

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

**With more than one server, or if you may have one some day:** first give your applications [an address that belongs to no single
server](sign-in-address.md). Otherwise each application depends on the server that you set it up with, and stops when that is lost.

## Add an application

You need the address that the application takes people back at. Its own documentation calls that the **redirect URI** or
**callback URL**. Look there, because it has to be right letter for letter.

**In the [console](../console.md):** press **Web applications** at the foot of the tree, then **Add application**.

![The form for a new web application: the name that people see, the client ID, where it takes people back, where it hears of sign-outs, whether it can keep a secret, and who may use it](../assets/console/new-application.png)

1. Type the name that people see. The **client ID** is made from it, and you can change it now but not later.
2. Type the address that it takes people back at, and the one for [sign-outs](#signing-out) if it can hear of them.
3. Leave **It runs on a server and can keep a secret** ticked, except for a program that runs on people's own computers.
4. If not everybody may use it, type the beginning of a group's name and **click the group in the list**. It then stands under
   **Chosen**. Press **Add**.

The next page shows the secret, **once**. Copy it into the application's settings together with the two other values, and
press **Done**. The directory only keeps a hash of it, so nobody can show it again. If you lose it, [make a new
one](#replace-a-secret-while-people-work).

![The secret of the new application with a button to copy it, and the issuer and client ID that the application needs as well](../assets/console/application-secret.png)

**On the command line:**

```sh
bloodwood app add wiki https://wiki.example.test/oauth2/callback --title 'Team Wiki'
bloodwood app list
```

The first command prints the secret, once.

| In the console | On the command line | What it is |
|---|---|---|
| Client ID | `wiki` | What the application calls itself: small letters, digits, `-` and `.`, at most 64 |
| Takes people back at | The addresses | One or more. They start with `https://`, or with `http://127.0.0.1`, `http://[::1]` or `http://localhost` for a program on the person's own computer. The application has to use one of them exactly, letter for letter. Only with `127.0.0.1` and `[::1]` may the port differ, because such programs get another one each time |
| Name that people see | `--title` | What the sign-in page says. Without it people see the client ID |
| Who may use it | `--group staff` | Only members of this group, directly or through other groups. Without it everybody with an account that may sign in |
| Hears of sign-outs at | `--sign-out` | Where the application wants to hear that a session is over. See [Signing out](#signing-out) |
| After signing out people may go to | `--after-sign-out` | One address, letter for letter |
| It runs on a server and can keep a secret, not ticked | `--public` | For a program on a person's computer. It gets no secret |
| **PKCE** on the application's page, after it was added | `--pkce optional`. `--pkce needed` is the default | Lets an application with a secret sign people in although it does not know PKCE. See [below](#an-application-that-does-not-know-pkce) |

## Look after an application

**In the console** press **Web applications** and then the application. Everything about it is on one page.

![The list of web applications beside the page of one: whether it is switched on, what it has to know, its secret, who may use it and its addresses](../assets/console/applications.png)

| Job | In the console | On the command line |
|---|---|---|
| Correct an address, or add one | **Change…** beside **Takes people back at** | `bloodwood app set wiki https://wiki.example.test/new/callback`. The addresses that you give replace the ones from before |
| Another name | **Name that people see**, then **Save** | `bloodwood app set wiki --title 'Our wiki'` |
| Limit it to a group | **Only a group…** | `bloodwood app set wiki --group staff` |
| Open it to everybody again | **Let everybody…** | `bloodwood app set wiki --group everybody` |
| Addresses for signing out | The two boxes at the end, then **Save** | `bloodwood app set wiki --sign-out … --after-sign-out …`, or `none` in place of an address |
| Write down who looks after it, and what it is for. Everybody with an account can read that | **Notes**, then **Save** | `bloodwood set "CN=wiki,CN=OpenID Connect,CN=Services,CN=Configuration,DC=corp,DC=example,DC=test" "description=Asha looks after it"` |
| Switch it off for a while | **Switch off…**, beside **Delete** | `bloodwood app disable wiki`, and `enable` |
| A new secret | **New secret…** | `bloodwood app secret wiki`, see below |
| Let it do without PKCE | **Let it do without…**, and **Have it use PKCE** to go back | `bloodwood app set wiki --pkce optional`, and `needed` to go back |
| Remove it | **Delete** | `bloodwood app delete wiki` |

Changes count at once at this server, and at others when they have been replicated. Somebody who is signed in to the application
and may not use it any more is [signed out](#signing-out), if the application can hear of that.

The client ID cannot be changed. If it has to be another one, add the application again under that, and delete the old one.

### Replace a secret while people work

Do this when somebody has seen the secret, when it was sent by e-mail, or when an administrator who knew it leaves.

1. Press **New secret…** and leave **The old one goes on working until I stop it** ticked. Copy the new one.
2. Put it into the application, and start that again if its documentation says so. People can sign in all the time, with the old secret or
   the new one.
3. **Sign in to the application once, and look at its page in the console** (or `bloodwood app list`). It says which secret the application used, and when. That a sign-in works
   is no proof, because it works with the old secret too. Many applications go on with the old one until they are started again.
4. When it used the newest one, press **Stop the old secret…**. Do not forget this: until then whoever has the old one can use
   it. The list shows **Old secret works** as a reminder.

You lost the new one before the application had it? Do step 1 again. Every secret from before goes on working until
step 4, which stops all of them but the newest.

![The page of an application whose old secret still works, with the button that stops it](../assets/console/old-secret.png)

```sh
bloodwood app secret wiki --keep-old
```

```sh skip
# After somebody has signed in there with the new one:
bloodwood app list
bloodwood app secret wiki --stop-old
```

`--stop-old` refuses while an old secret is in use, or when this server does not know, because nobody has signed in there since it started. An old one counts as in use when it was the last that somebody signed in with, and for a day when the
application used it after the newest: then it runs in several places, and one of them does not have the newest yet. `--anyway` stops the old one all the same. Do that if somebody misuses it. Each server only knows of the sign-ins that it has seen
itself, so ask the one that looks after the [shared address](sign-in-address.md).

Without `--keep-old`, or without the tick, the old secret stops at once, and nobody can sign in until the application has the new
one. Whoever is signed in there stays signed in. A secret alone opens nothing: somebody would also need a code
from a person's browser. So there is time for the first way, but not for weeks.

### You take over from somebody who left no notes

1. **Which applications are there?** The list has all of them, with who may use each.
2. **Which are in use, and by whom?** The page names who is signed in, and since when, as far as this server knows: sessions that began here in the
   last seven days, and that nobody has ended here. It shows the newest eight. `bloodwood app sessions wiki` lists up to 500.
   Nobody can also mean that people sign in to it at another server, so look at each.
3. **Whose is it?** The addresses say where it runs, and **Notes** says more if somebody has written it down. Do so yourself for the next one.
4. **What does it need?** The issuer and the client ID are on the page. The secret is not kept anywhere here. If you do not find it in the
   application's own settings, [make a new one](#replace-a-secret-while-people-work).
5. **Not sure whether anybody needs it?** Switch it off instead of deleting it, and wait. Switching it on again brings everything back.

### It was removed by mistake

With the [recycle bin](accounts.md#the-recycle-bin) on, it comes back with its secret, its group and its addresses, and works at once:
press **Recycle bin**, tick it, and press **Restore**. Whoever may add applications may do this.

```sh
bloodwood app delete wiki
bloodwood trash restore "$(bloodwood trash list | awk -F '\t' '$2 == "wiki" {print $1}')"
bloodwood app list
```

**Without the recycle bin it is gone**, and the question before deleting says so. Add it again with the same client ID, and give
the application its new secret. If you are not sure, [switch it off](#look-after-an-application) instead.

## Set up the application

Most applications need three things and find out the rest by themselves:

| They ask for | Give them |
|---|---|
| Issuer, provider or discovery address | `https://dc1.corp.example.test:10443`, the address of the account site without `/account`. Some want `/.well-known/openid-configuration` after it |
| Client ID | `wiki` |
| Client secret | What the console or the command showed, once |

The console shows the first two on the application's page, with a button to copy each. They also have to:

- use the **authorization code flow with PKCE** (method `S256`). Some have a switch for it. For one that does not know it, see [below](#an-application-that-does-not-know-pkce).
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

### Let it remember people by `sub`

Many applications can be told which claim says who somebody is. Take `sub`. It never changes and is never given to anybody else. With `preferred_username` or `email`, somebody who gets a new name is a
stranger to the application, and **somebody new who gets an old name gets what the person before had there**. An application that shows `sub` where you expect a name usually has another setting for the name.

### An application that does not know PKCE

PKCE ties a sign-in to the browser that began it. Look for it in the application's settings first, because many have it switched off. If it is not there, and the application has a secret, press
**Let it do without…** on its page in the console, or:

```sh
bloodwood app set wiki --pkce optional
bloodwood app list
bloodwood app set wiki --pkce needed
```

![The page of an application that may do without PKCE, with the button that has it use PKCE again](../assets/console/without-pkce.png)

The standards recommend PKCE for such an application and do not require it ([RFC 9700, section 2.1.1](https://www.rfc-editor.org/rfc/rfc9700.html#section-2.1.1)). What you lose: somebody who gets hold of the address that a person is sent back to could use that one
sign-in, within a minute and before the application does. If the application does send PKCE, it counts as always, so nothing has to be changed when it learns it. A program without a secret always needs PKCE.

### Try an application

Before people rely on an application that has no page here, try these with two test accounts. It takes a quarter of an hour:

| Try this | Then you know |
|---|---|
| Sign in. Sign out in the application, and open Bloodwood's account site | Whether signing out there ends the sign-in here |
| Sign in again. Sign out at the account site, and go back to the application | Whether it hears of sign-outs |
| Sign in, and disable the account here | How long somebody who has left can go on. Look for access tokens, app passwords, keys and programs on telephones as well: these belong to the application, and it does not ask Bloodwood about them |
| Take the account out of the group that gives it a role, and sign in again | When a role ends |
| Change the account's name, mail address and account name (`bloodwood user set ann sAMAccountName=anna`), and sign in again | Whether it is still the same person there |
| With a second server, [move the address](sign-in-address.md#move-it-on-purpose) and sign in | Whether it takes the other server's certificate and key |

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
hear that a session is over, and it says so, usually within
seconds. With tens of thousands of sessions it takes up to half a minute to notice that one has to end, and one application gets at most
sixteen such notices a second, or fewer if it answers slowly:

```sh
bloodwood app set wiki --sign-out 'https://wiki.example.test/oauth2/callback?logout=backchannel' --after-sign-out https://wiki.example.test/bye
bloodwood app list
```

**An application without such an address** hears nothing. The console's list says **Hears no sign-outs**. When somebody signs out or
leaves, they may go on working there until the application ends that by itself. The server keeps in mind who that is for seven days, up to
1000 sign-outs for one application and 20 for one person there. The application's page names the newest eight, and `bloodwood app sessions` up to 500. If you give it an address in that time, it is told of them.
When people sign out in the application itself, and it [sends them here for that](#sign-out-from-the-application) with the ID token of that session (`id_token_hint`),
nothing is kept for it, because it knows. Without the token the server cannot tell, and keeps the sign-out like any other.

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

**In the console** the page of an application names who is signed in there, and whose sign-out it has not heard of. The end of a person's **Account** page
says the same for the person. Both look again every five seconds for a minute, so you can watch a sign-out get through.

![The page of an application without an address for sign-outs: who is signed in, and one person whose sign-out it has not heard of](../assets/console/application-sessions.png)

```sh
bloodwood app list
bloodwood app sessions wiki
bloodwood app sessions --user administrator
```

Under each application the list says how many of its sessions this server knows, and what has not reached it:

```text
wiki  Team Wiki
    sessions that this server knows  12
    HAS NOT HEARD of 2 sign-out(s) yet: wiki.example.test port 443 does not answer
    back to  https://wiki.example.test/oauth2/callback
    hears of sign-outs at  https://wiki.example.test/oauth2/callback?logout=backchannel
```

`app sessions` has a line for each session: the application, the account, and since when the person is signed in. For one that has ended here while the application does not know, it says when it ended instead:
`ENDED … BUT THE APPLICATION HAS NOT HEARD OF IT`, and why. Those come first.

Any administrator may see it. A session counts from the sign-in, or from the last time that the person came back from the same
browser, for seven days. The server cannot know when an application has ended one by itself.

### When the server stops, or is gone

| What happens | Who is still signed out in time |
|---|---|
| The server stops, is killed, or its computer restarts | Everybody. It keeps the sessions and the waiting sign-outs in `db/`, and goes on after the start. An account that was switched off at another server meanwhile is noticed then |
| The server is upgraded from commit `46b87a5` of 30 December 2026, or an older one | Whoever signs in to an application after the upgrade. The older version forgot sessions when it stopped |
| A backup or a snapshot is put back | Whoever was signed in when it was made. The server does not know who came after that, and says so when it notices. End those sessions in the applications, or wait until they end |
| `openid` is set to `false` for a while | Nobody meanwhile. The server looks at the sessions again when it is `true` |
| The application is removed by mistake, and [restored](accounts.md#the-recycle-bin) | Everybody, up to seven days after their sign-in |
| **The server is gone for good**, and there are others | With a [shared address](sign-in-address.md): everybody whom the server that has taken over knows from its last copy. That is usually a second or two old, and it says how old. What happened after it, sign-ins and sign-outs, is not known there. **Without one: nobody.** Then the others do not know these sessions, and applications take no notice of them. End the sessions in the applications |

### Sign out from the application

Applications find the address for this by themselves (`end_session_endpoint` in the discovery document). The browser goes to
Bloodwood, is signed out of everything it signed in to from there, and comes back to `--after-sign-out`.

With `mod_auth_openidc`, link to the redirect URI with `?logout=` and that address, encoded:
`https://wiki.example.test/oauth2/callback?logout=https%3A%2F%2Fwiki.example.test%2Fbye`.

When the application does not say which session it means, Bloodwood asks the person first, because any page on the web can hold
such a link:

![The question that somebody sees who follows a link to sign out: Sign out? This signs you out of Code and here, and other applications are told](../assets/site/sign-out.png)

## How it is kept safe

- A browser is only ever sent back to an address that you registered. Any other request ends at the account site
  with a message.
- A code is only good for the application and the address that asked for it, and only with the secret half of
  its PKCE challenge. (An application that may do [without PKCE](#an-application-that-does-not-know-pkce) needs its secret alone.) When one comes twice, the server takes back the access token that it gave for it and logs `CAME TWICE`.
- Tokens are signed with a key made for this alone, `openid.key` in the server's home. Whoever has it can
  pretend to be anybody to every application, so guard it like the rest of that folder. To replace it, stop the
  server, delete the file and start again. An application that remembers keys for a while refuses sign-ins until it asks
  for them again. With a shared address and a second server, avoid that: move the address to the other server, replace the key, start the applications again, and move the address back. ([Nextcloud](app-nextcloud.md#when-another-server-takes-over) needs an hour, or a command.)
- Behind the shared address, applications also learn the public keys of the servers that could take over, [before they are used](sign-in-address.md#why-it-works-like-this).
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

- Tested with Apache's `mod_auth_openidc` from Debian 13, in Chromium and Firefox, and by hand with [Grafana](app-grafana.md), [Gitea](app-gitea.md) and [Nextcloud](app-nextcloud.md) in Chromium.
  Other applications have not been tried.
- **Groups and names reach an application when somebody signs in**, and not while a session lasts. Whoever loses a group keeps the role that it gave in the application until then. Only the group of
  **Who may use it** ends sessions at once, if the application hears of sign-outs.
- An application needs a server part. A page that does everything in the browser cannot use this, because browsers
  only let the account site's own page read the answers.
- With several `passkey_addresses` the first one is the issuer, and the only one that applications can use.
- An application that is set up with a server's own address depends on that server. Use [an address for all servers](sign-in-address.md) instead.
- No refresh tokens, so an application that needs a new access token sends the person's browser again. During the
  ten minutes at the account site that happens without a question.
- **The server remembers a session for seven days** after the last sign-in from that browser. An application that keeps people
  signed in for longer is not told after that. So let applications end theirs within a week.
- One account can have 200 such sessions at a server. With one more the oldest ends. A server holds 50,000. When there is no
  room for another one it says so, and that one does not end by itself.
- An application that is set up with a server's own address only hears from that server, [and from no other](#when-the-server-stops-or-is-gone). With a [shared address](sign-in-address.md) it hears from the one in charge.
- Applications that only know front-channel logout, with frames in the browser, hear nothing. Browsers block most of that by now.
- For somebody in hundreds of groups the application's link for signing out may get too long. The account site's own button works.
- No tokens for calling other services, and no RS256.

## When it goes wrong

| What you see | Do this |
|---|---|
| `There is no application with this client ID` | The client ID has a typing error, or capitals, or was not added at this forest |
| `… is not registered for the address that it wants you to go back to` | The address in the application differs from the registered one, perhaps by a `/` at the end. The server's output says which one the application asked for: `an application could not start a sign-in: … redirect_uri '…'`, at most once in ten seconds for each application. Compare it with **Takes people back at** on the application's page, letter for letter. **Change…** there corrects it |
| `The request cannot be read` | The link is damaged, or has a field twice |
| The application says `PKCE is needed` or `invalid_request`. The server's output says `it sends no PKCE` | Switch PKCE on in the application, with `S256`. If it does not know it, see [above](#an-application-that-does-not-know-pkce) |
| The application cannot read `ca.pem`, or says that the certificate cannot be parsed | A copy of the file keeps its rights, and on servers from before 31 December 2026 only the owner could read it. `chmod 644` on the copy. It holds no secret |
| `'wiki' still used an old secret at …`, or `does not know which secret 'wiki' uses` | The application does not have the new one yet, or has to be started again, or nobody has signed in there since. See [Replace a secret](#replace-a-secret-while-people-work) |
| After a takeover, or after a new server signs people in for the first time, an application says that a key is unknown | It keeps keys for a while. See [here](sign-in-address.md#when-it-goes-wrong) |
| The application says `invalid_client`, or only that something went wrong after the sign-in, such as `Error in handling response type`. The server's output says `the application 'wiki' sent a wrong secret` | The secret or the client ID is wrong, or an application that was added as one without a secret sends one. **New secret…** on its page, or `bloodwood app secret`, makes a new one |
| `Sign in again` | The application wants a new sign-in, or the ten minutes are over |
| `Too many people are signing in` | The server holds 20,000 sign-ins to applications at a time. Try again in a minute |
| `… is switched off at the moment. Ask an administrator.` | It was switched off on purpose. **Switch on** in the console, or `bloodwood app enable` |
| The list says **Damaged**, or `DAMAGED` | Its entry has neither a secret nor the mark that it needs none. Somebody changed it by hand, or restored it from a time without the recycle bin. Give it a new secret, with **New secret…** or `bloodwood app secret`. Then look whether its addresses and **Who may use it** are still right, because they may be gone as well |
| **Old secret works** in the console's list | Somebody has replaced its secret and not yet [stopped the old one](#replace-a-secret-while-people-work) |
| **Cannot be told** in the console's list | It has not heard of a sign-out. Its page says why |
| The console says that nobody can sign in at this server yet | The two settings at the [top of this page](#turn-it-on) are off there |
| `You may not use …` | The person is not in the group that may use the application. If they should be, add them to it. The server's output says who it was |
| The application says `access_denied` | The same, for an application that asked without showing anything (`prompt=none`) |
| "You typed a group but did not choose one." | Click the group in the list below the box, so that it stands under **Chosen**. Or empty the box, and everybody may use the application |
| **Hears no sign-outs** in the console's list. One that is switched off, or has an old secret, shows that instead | It has no address for [signing out](#signing-out). It works, but whoever leaves may stay signed in there |
| The application does not accept the token | It has to accept ES256, its clock has to be right, and its issuer has to be exactly the address in the discovery document |
| `That took too long` | The page was open for more than five minutes. Start again at the application |
| `cannot be told of a sign-out yet: … an authority that is not trusted here` | See [Signing out](#signing-out) for `tls/applications.pem` |
| `… is for another name` | The application's certificate has to have the name in `--sign-out` |
| `… do not agree on TLS` | The application's web server has to offer TLS 1.3 |
| `cannot be told of a sign-out yet: the name … is not known here` or `does not answer` | The server's computer cannot find or reach the application. Try `curl` with the address from there |
| `bloodwood app list` says `HAS NOT HEARD of …` | The line says why. The server goes on trying for seven days. Do not wait for it with somebody who must not get in: end their session in the application |
| `NOTHING CAN BE SAVED about who is signed in to web applications` | The disk is full. Sign-ins go on. Make room before the server stops. Otherwise it forgets the newest sessions, and that people signed out meanwhile |
| `… could not be read and are forgotten` when the server starts | Some records of sessions were damaged. Those people sign in again as usual, but their sessions from before do not end by themselves |
| `cannot be told of a sign-out yet: … answers with 404` or another number | Something answers, but not the application's own page for this. Compare the address for sign-outs on its page with its documentation. While an application is being replaced this is normal, and it hears of it afterwards |
| `THE SESSIONS OF WEB APPLICATIONS CANNOT BE READ` when the server starts | The disk may be failing. Look at it, and end the sessions of people who left in the applications |
| `cannot be told … before some of the 5000 notices that wait for it are gone` | The application has not heard of sign-outs for a long time. Put its address right. Then this one goes as well |
| `did not take the news of a sign-out: … answers with 400`, and the application's page says that it has not taken any | The address for sign-outs is wrong, perhaps by one letter, or the application does not accept what comes there: its clock and its issuer have to be right, and it has to accept ES256. The person is still signed in there. End the session in the application, and correct what is wrong. A new address is tried at once. When you correct something in the application, Bloodwood tells it again within a quarter of an hour. Right after the change of an application to the [shared address](sign-in-address.md), it can also be about a session from before |
| The same line, and nothing on the application's page | It has taken others at that address, so it only does not know this session any more. That is normal after it was started again, or when its own session had ended before |
| `… is not registered for the address that it wants you to go to after signing out` | Write it into **After signing out people may go to** on its page, letter for letter, or use `bloodwood app set wiki --after-sign-out` |
| The server does not start: `openid = true needs passkeys = true` | Turn both on |

## What changes on upgrade

Nothing, until you turn it on. The server then makes `openid.key`, and the first `bloodwood app add` makes the
container for applications. The schema does not change. Turning the setting off keeps the applications.

Applications from before 30 December 2026 work as they did. Give them their addresses for signing out with `bloodwood app set`.

After commit `46b87a5` the server remembers sessions when it stops, see
[above](#when-the-server-stops-or-is-gone). Nothing has to be done for it. An older version that is started with the same folder
leaves the records alone.

An application can be switched off, and can have an old secret beside the new one, from the version after commit `268421f` on. **Upgrade every
server before you use the two.** An older one does not know them: it goes on signing people in to an application that is switched off, and refuses the
old secret.

From the version after commit `1385fe2` on, somebody who may not use an application is told so by Bloodwood and does not go back to the application. The console and
`bloodwood app sessions` say who is signed in where, if the server has that version as well. Sign-outs that an application without an address could not hear of are kept from then on, not those from before.

An application can do without PKCE from the version after commit `5cdf093` on. An older server does not know the mark and goes on refusing it, so upgrade every server first. The same goes for the keys of servers that
could take over: each server writes its own into the directory when it starts with the new version.

**Roadmap:** [modern additions](../roadmap/modern.md), NEW-010 to NEW-020, NEW-039 and NEW-040.
