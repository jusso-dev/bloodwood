# Nextcloud

People sign in to [Nextcloud](https://docs.nextcloud.com/) with their Bloodwood account, get its groups there, and are signed out when they leave. Tried with Nextcloud 35.0.4 and its app
OpenID Connect user backend (`user_oidc`) 8.13.0 on 30 December 2026.

Read [Web applications](web-applications.md) first. This page only has what is special about Nextcloud.

| | Works? |
|---|---|
| Signing in, with a passkey or a password | Yes |
| Groups come along | Yes, at each sign-in. **Say which ones**, see step 4 |
| Signing out in Nextcloud signs out here, and tells the other applications | Yes, without a question |
| Signing out here, or in another application, signs out in Nextcloud | Yes, within seconds |
| Somebody who is disabled is signed out of Nextcloud in the browser | Yes, within seconds |
| **The programs on their computers and telephones stop as well** | **No.** [Do it by hand](#when-somebody-leaves) |
| A changed name, mail address or account name | Yes, at the next sign-in. It stays the same person, with the setting in step 4 |
| A new secret while people work | Yes |
| Another server takes over | Yes, but read about [a new server](#when-another-server-takes-over) |

## Connect it

You need: a [shared address](sign-in-address.md) if you have or want a second server, the server's `tls/ca.pem` (of every server that could take over), and the command `occ` of Nextcloud. The addresses here are
examples: Nextcloud is at `https://cloud.example.test`, and Bloodwood at `https://id.corp.example.test:10443`.

1. **In the console**, press **Web applications** and **Add application**:

   | Box | Value |
   |---|---|
   | Name that people see | `Files` |
   | Client ID | `cloud` |
   | Takes people back at | `https://cloud.example.test/apps/user_oidc/code` |
   | Hears of sign-outs at | `https://cloud.example.test/apps/user_oidc/backchannel-logout/bloodwood`. `bloodwood` at its end is the name from step 4 |
   | Who may use it | Everybody, or a group |

   If the addresses of your Nextcloud have `/index.php/` in them, put it before `apps` in both.

   Copy the secret. Then, on the application's page, write `https://cloud.example.test/` into **After signing out people may go to**, and save.

   On the command line:

   ```sh
   bloodwood app add cloud https://cloud.example.test/apps/user_oidc/code --title Files \
       --sign-out https://cloud.example.test/apps/user_oidc/backchannel-logout/bloodwood --after-sign-out https://cloud.example.test/
   ```

   Bloodwood has to reach Nextcloud at the second address, and trust its certificate. See [Signing out](web-applications.md#signing-out) for `tls/applications.pem`.

2. **Install the app** in Nextcloud, under **Apps**, or:

   ```text
   occ app:install user_oidc
   ```

3. **Let Nextcloud reach Bloodwood.** It has to find the name by **DNS**, because it takes no notice of a hosts file, and to trust the certificates of all your servers:

   ```text
   occ security:certificates:import /path/to/ca-of-dc1.pem
   occ security:certificates:import /path/to/ca-of-dc2.pem
   occ config:system:set allow_local_remote_servers --value=true --type=boolean
   ```

   The last line is needed when Bloodwood has a private address, such as `10.…` or `192.168.…`. Nextcloud does not go to those otherwise. It counts for everything that Nextcloud fetches, so whoever can have it fetch an address of
   their choice could then reach machines inside your network.

4. **Tell it about Bloodwood:**

   ```text
   occ user_oidc:provider bloodwood --clientid=cloud --clientsecret='(the secret)' \
       --discoveryuri=https://id.corp.example.test:10443/.well-known/openid-configuration \
       --scope='openid profile email groups' --unique-uid=0 --mapping-uid=sub \
       --mapping-display-name=name --mapping-email=email --mapping-groups=groups \
       --group-provisioning=1 --group-whitelist-regex='/^(Engineering|Finance|Operations|Sales)$/' --send-id-token-hint=1
   ```

   | Option | Why |
   |---|---|
   | `--mapping-uid=sub --unique-uid=0` | **Who somebody is goes by the identifier that never changes.** With `preferred_username`, which many instructions suggest, it goes by the account name. Then somebody who is renamed starts with nothing, and **somebody new who gets an old name gets the files of the person before**. The price: Nextcloud's administrators see a long identifier beside each name. Decide before people have files, because a change later makes everybody somebody new |
   | `--group-provisioning=1 --mapping-groups=groups` | Groups come along. Leave both out if you do not want that |
   | `--group-whitelist-regex` | **Only these groups. Do not leave it out.** Nextcloud's administrators are the group `admin`. Without a list, whoever may make a group called `admin` in the directory, or add people to one, makes administrators of Nextcloud. Set it before the first sign-in: groups that somebody has already stay |
   | `--group-restrict-login-to-whitelist=1` | If you add it, only members of those groups can sign in. **Only a group…** in Bloodwood's console does the same for one group |
   | `--send-id-token-hint=1` | Signing out needs no question, because Nextcloud says whose session it is |

5. **Sign in** with **Login with bloodwood**. Then sign out at Bloodwood's [account site](passkeys.md) with the same browser: Nextcloud has to ask for a sign-in at the next click. **Do not leave this out.** One wrong letter in the address for
   sign-outs, and whoever leaves goes on. The application's page in the console then says `It has not heard of 1 sign-out`, and why.

To make somebody an administrator of Nextcloud, do it there, under **Accounts**. Keep the administrator that Nextcloud has of its own. It is the way in when Bloodwood is not to be reached.

## When somebody leaves

[Disable the account](accounts.md#somebody-leaves). The browser's session in Nextcloud ends within seconds. **The programs do not stop:** Nextcloud's client on a computer or a telephone, and calendars and other programs with an app password, go on
as before, because Nextcloud checks those by itself. So, at once:

1. Look up who it is for Nextcloud. That is `identifier` here:

   ```sh
   bloodwood user show administrator | grep identifier
   ```

2. In Nextcloud, disable the person under **Accounts**, or:

   ```text
   occ user:disable 70805f08-2a95-40be-89a8-79f8d66420fc
   ```

The files stay, and an administrator can hand them to somebody else with `occ files:transfer-ownership`.

If the person comes back, enable the account here **and** in Nextcloud (`occ user:enable`). Until then they see an error after the sign-in.

**A group was taken away from somebody?** They keep it in Nextcloud until they sign in again.

## Replace the secret

As in [Replace a secret while people work](web-applications.md#replace-a-secret-while-people-work). In Nextcloud:

```text
occ user_oidc:provider bloodwood --clientsecret='(the new secret)'
```

It counts at once, and nothing else changes.

## When another server takes over

Nothing has to be done, if you imported that server's `ca.pem` in step 3.

**After you [add a server](servers.md#add-a-server), wait an hour** before you rely on it, or move the address to it. Nextcloud keeps the keys that sign Bloodwood's tokens for an hour, and does not ask again when it meets a new one. Bloodwood publishes the key of a new
server at once, before it is used, so after an hour every Nextcloud has it. If you cannot wait:

```text
occ config:app:delete user_oidc provider-1-jwksCacheTimestamp
```

`1` is the number that `occ user_oidc:provider` shows for `bloodwood`.

## When it goes wrong

`data/nextcloud.log` has the reason, in the lines with `user_oidc`. Bloodwood's output has the other half.

| What you see | Do this |
|---|---|
| `Could not reach the OpenID Connect provider` | Step 3. The log says `No DNS record found` when the name is not in DNS, and `violates local access rules` when the address is a private one |
| `Certificate could not get parsed` | Nextcloud cannot read the file. Copies of `ca.pem` from servers that were made before 31 December 2026 can only be read by their owner: `chmod 644` |
| `Failed to contact the OIDC provider token endpoint`, and nothing in the log | `allow_local_remote_servers` is not `true` any more. See step 3 |
| The same, and Bloodwood says `sent a wrong secret` | Step 4 with the right secret |
| `Error` after the sign-in, for one person | They are disabled in Nextcloud: `occ user:enable` |
| `You do not have permission to log in to this instance` | `--group-restrict-login-to-whitelist=1` is on, and the person is in none of the groups |
| `No matching key found in JWKS` in the log, `Internal Server Error`, and Bloodwood says `answers with 500` | It has old keys. See [above](#when-another-server-takes-over). Bloodwood tells it of the sign-outs again by itself |
| Bloodwood says `answers with 400 and has not taken any` | The name at the end of the address for sign-outs is not that of the provider in step 4. Correct it in the console, and Bloodwood tells Nextcloud again at once. If you correct it in Nextcloud, that takes up to a quarter of an hour |
| Bloodwood says `HAS NOT HEARD of … sign-out(s)` for another reason | See the table in [Web applications](web-applications.md#when-it-goes-wrong). With a port other than 443, Nextcloud's `trusted_domains` needs the name with it |

Bloodwood is not affiliated with Nextcloud GmbH. Nextcloud is a registered trademark of Nextcloud GmbH.
