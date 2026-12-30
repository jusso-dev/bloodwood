# Gitea

People sign in to [Gitea](https://docs.gitea.com/) with their Bloodwood account, and a group decides who administers it. Tried with Gitea 29.0.0 on 30 December 2026.

Read [Web applications](web-applications.md) first. This page only has what is special about Gitea.

| | Works? |
|---|---|
| Signing in, with a passkey or a password | Yes, but [without PKCE](#why-without-pkce) |
| A group decides who is an administrator | Yes, at each sign-in |
| Signing out in Gitea signs out here, and tells the other applications | Yes. Bloodwood asks first, because Gitea does not say whose session it is |
| **Signing out here, or in another application, signs out in Gitea** | **No.** Gitea has no address for that |
| **Somebody who is disabled is signed out of Gitea** | **No.** [Do it by hand](#when-somebody-leaves) |
| A changed name | Yes, at the next sign-in, with the claim name in step 3 |
| A changed mail address or account name | **No.** It stays the same person, with the old user name and address. An administrator can change them in Gitea |
| A new secret while people work | Yes |
| Another server takes over | Yes |

## Connect it

You need: a [shared address](sign-in-address.md) if you have or want a second server, the server's `tls/ca.pem` (of every server that could take over), a mail address for everybody who
should get in, and an administrator in Gitea itself. The addresses here are examples: Gitea is at `https://git.example.test`, and Bloodwood at `https://id.corp.example.test:10443`.

1. **In the console**, press **Web applications** and **Add application**:

   | Box | Value |
   |---|---|
   | Name that people see | `Code` |
   | Client ID | `git` |
   | Takes people back at | `https://git.example.test/user/oauth2/bloodwood/callback`. `bloodwood` in it is the name from step 3 |
   | Hears of sign-outs at | Leave it empty. Gitea cannot |
   | Who may use it | Everybody, or a group |

   Copy the secret. Then, on the application's page:

   - Under **PKCE** press **Let it do without…**, and read [why](#why-without-pkce).
   - Write `https://git.example.test/` into **After signing out people may go to**, and save.

   On the command line:

   ```sh
   bloodwood app add git https://git.example.test/user/oauth2/bloodwood/callback --title Code --after-sign-out https://git.example.test/ --pkce optional
   ```

2. **Prepare Gitea.** Its server has to trust Bloodwood's certificates. Put the `ca.pem` of all your servers into a folder that Gitea can read, such as `/data/ca`, and set the environment variable
   `SSL_CERT_DIR=/data/ca:/etc/ssl/certs` for it. On a computer of its own you can add them to the system's authorities instead. In `app.ini`, then start it again:

   ```text
   [server]
   ROOT_URL = https://git.example.test/

   [oauth2_client]
   ENABLE_AUTO_REGISTRATION = true
   USERNAME = preferred_username

   [service]
   DISABLE_REGISTRATION = true

   [security]
   LOGIN_REMEMBER_DAYS = 0
   ```

   | Setting | Without it |
   |---|---|
   | `ROOT_URL` | Bloodwood refuses the address that Gitea wants people back at |
   | `ENABLE_AUTO_REGISTRATION` | Whoever comes for the first time has to fill in a form |
   | `USERNAME` | Gitea looks for a nickname, which Bloodwood does not have |
   | `DISABLE_REGISTRATION = true` | **Anybody can make an account of Gitea's own**, also somebody whom you have just shut out. The container's settings leave that open. People who come from Bloodwood for the first time get in all the same |
   | `LOGIN_REMEMBER_DAYS = 0` | **A sign-in through Bloodwood is remembered for 31 days**, also for those who have left, and Gitea lets them in again without asking Bloodwood. With `0` it ends with the session, `SESSION_LIFE_TIME` in `[session]`, a day after the last visit |

3. **In Gitea**, as an administrator: **Site Administration**, **Identity & Access**, **Authentication Sources**, **Add Authentication Source**.

   | Box | Value |
   |---|---|
   | Authentication Type | `OAuth2` |
   | Authentication Name | `bloodwood`. It is part of the address in step 1 |
   | OAuth2 Provider | `OpenID Connect` |
   | Client ID (Key) | `git` |
   | Client Secret | The secret |
   | OpenID Connect Auto Discovery URL | `https://id.corp.example.test:10443/.well-known/openid-configuration` |
   | Additional Scopes | `profile email groups` |
   | Full Name Claim Name | `name` |
   | Claim name providing group names for this source | `groups` |
   | Group Claim value for administrator users | A group of yours, such as `Platform team` |

   The other boxes stay as they are. **Map claimed groups to Organization teams** puts people into teams by their groups. That has not been tried here.

4. **Sign in** with **Sign in with bloodwood**. Try it with somebody from the group of administrators and with somebody else.

Keep the administrator that Gitea has of its own. It is the way in when Bloodwood is not to be reached.

### Why without PKCE

PKCE ties a sign-in to the browser that began it. Bloodwood asks every application for it. Gitea 29.0.0 does not send it, and sends no `nonce` either, which would do a similar job. The standards allow that
for an application with a secret ([RFC 9700, section 2.1.1](https://www.rfc-editor.org/rfc/rfc9700.html#section-2.1.1) recommends PKCE for them and requires it for those without a secret), so you can let it do without. What you lose: somebody who gets
hold of the address that a person is sent back to could use that one sign-in, within a minute and before Gitea does. For that they would have to be in the person's browser, or in the logs of a proxy in between.

Gitea's developers are working on it. After an upgrade press **Have it use PKCE** and try to sign in. If that works, leave it so.

## When somebody leaves

[Disable the account](accounts.md#somebody-leaves). From then on the person cannot sign in to Gitea with Bloodwood again. **What is open goes on:** the session in the browser, and access tokens, which programs and
`git` use for months. So, at once:

1. In Gitea: **Site Administration**, **Identity & Access**, **User Accounts**, and the pencil beside the person.
2. Tick **Disable Sign-In**, and press **Update User Account**.

That ends the browser's session, access tokens, and `git` over HTTPS. SSH keys have not been tried: look at the person's keys, and delete them. Do not delete the user, or what they made goes too.

If the person comes back, enable the account here **and** take the tick away in Gitea.

**The person was in the group of administrators, and is not any more?** They stay one until they sign in again. **Is Administrator** on the same page ends it at once.

## Replace the secret

As in [Replace a secret while people work](web-applications.md#replace-a-secret-while-people-work), with the box **Client Secret** in step 3. If you change it on Gitea's command line
(`gitea admin auth update-oauth --id 1 --secret …`), start Gitea again: until then it goes on with the old one.

## When another server takes over

Nothing has to be done, if the folder from step 2 has that server's `ca.pem`.

## When it goes wrong

Gitea shows the reason on its sign-in page, and Bloodwood's output has the other half.

| What you see | Do this |
|---|---|
| `PKCE is needed: send code_challenge …`, and Bloodwood says `it sends no PKCE` | [Let it do without](#why-without-pkce) |
| `certificate signed by unknown authority`, or `500 Internal Server Error` with the reason only in Gitea's log | Step 2. The files have to be readable for Gitea. Copies of `ca.pem` from servers that were made before 31 December 2026 can only be read by their owner: `chmod 644` |
| A form **Link to an existing account** instead of the first page | Gitea has a user with the same name or mail address already, or the person has no mail address in the directory. For your own old accounts, sign in on that form once to connect the two. When it is another person of the same name, change the old user's name **and** mail address in Gitea first |
| `invalid_client` | The secret is wrong, or Gitea still has the old one. See [above](#replace-the-secret) |
| Bloodwood says `is not registered for the address that it wants you to go back to` | `ROOT_URL`, or the name of the source, differs from the registered address |
| **Sign-In Prohibited** | **Disable Sign-In** is ticked for that person in Gitea |

Bloodwood is not affiliated with the Gitea project.
