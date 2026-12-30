# Grafana

People sign in to [Grafana](https://grafana.com/docs/grafana/latest/) with their Bloodwood account, and their groups decide what they may do there. Tried with Grafana 13.0.2,
the open-source edition, on 30 December 2026.

Read [Web applications](web-applications.md) first. This page only has what is special about Grafana.

| | Works? |
|---|---|
| Signing in, with a passkey or a password | Yes |
| Groups decide the role: viewer, editor, administrator | Yes, at each sign-in |
| Signing out in Grafana signs out here, and tells the other applications | Yes. In the first minutes without a question, later Bloodwood asks once, because Grafana does not say any more whose session it is |
| **Signing out here, or in another application, signs out in Grafana** | **No.** Grafana has no address for that |
| **Somebody who is disabled is signed out of Grafana** | **No.** [Do it by hand](#when-somebody-leaves) |
| A changed name, mail address or account name | Yes, at the next sign-in. It stays the same person |
| A new secret while people work | Yes |
| Another server takes over | Yes |

## Connect it

You need: a [shared address](sign-in-address.md) if you have or want a second server, the server's `tls/ca.pem` (of every server that could take over), a mail address for everybody who
should get in, and access to Grafana's settings file, `grafana.ini`. The addresses here are examples: Grafana is at `https://charts.example.test`, and Bloodwood at `https://id.corp.example.test:10443`.

1. **In the console**, press **Web applications** and **Add application**:

   | Box | Value |
   |---|---|
   | Name that people see | `Charts` |
   | Client ID | `charts` |
   | Takes people back at | `https://charts.example.test/login/generic_oauth` |
   | Hears of sign-outs at | Leave it empty. Grafana cannot |
   | Who may use it | Everybody, or [a group](#only-some-people) |

   Copy the secret. Then, on the application's page, write `https://charts.example.test/login` into **After signing out people may go to**, and save.

   On the command line:

   ```sh
   bloodwood app add charts https://charts.example.test/login/generic_oauth --title Charts --after-sign-out https://charts.example.test/login
   ```

2. **Give Grafana the certificates.** Put the `ca.pem` of all your servers into one file that Grafana can read, such as `/etc/grafana/bloodwood-ca.pem`, one after the other.

3. **In `grafana.ini`**, or in the variables `GF_AUTH_GENERIC_OAUTH_…` of a container:

   ```text
   [server]
   root_url = https://charts.example.test/

   [auth.generic_oauth]
   enabled = true
   name = Bloodwood
   client_id = charts
   client_secret = (the secret)
   scopes = openid profile email groups
   auth_url = https://id.corp.example.test:10443/openid/authorize
   token_url = https://id.corp.example.test:10443/openid/token
   api_url = https://id.corp.example.test:10443/openid/userinfo
   use_pkce = true
   tls_client_ca = /etc/grafana/bloodwood-ca.pem
   login_attribute_path = preferred_username
   name_attribute_path = name
   groups_attribute_path = groups
   role_attribute_path = contains(groups[*], 'Platform team') && 'Admin' || contains(groups[*], 'Engineering') && 'Editor' || 'Viewer'
   signout_redirect_url = https://id.corp.example.test:10443/openid/logout?client_id=charts&post_logout_redirect_uri=https%3A%2F%2Fcharts.example.test%2Flogin

   [auth]
   login_maximum_lifetime_duration = 10h
   ```

   | Setting | Without it |
   |---|---|
   | `root_url` | Bloodwood refuses the address that Grafana wants people back at |
   | `use_pkce = true` | `PKCE is needed`. It is off by default in Grafana |
   | `tls_client_ca` | Grafana does not trust Bloodwood's certificate |
   | `role_attribute_path` | Everybody gets Grafana's default role. Put your own groups in. The first one that fits counts |
   | `signout_redirect_url` | Signing out in Grafana ends nothing here. **Do not leave out `client_id`**, which Grafana's own examples do: without it signing out only works in the first minutes. The address after the last `=` is written with `%3A` for `:` and `%2F` for `/`, and has to be the one from step 1 |
   | `login_maximum_lifetime_duration` | People stay signed in for up to 30 days, also those who have left. Choose a working day |

4. **Start Grafana again**, and press **Sign in with Bloodwood**. Try it with somebody from each group. **Administration**, **Users and access** in Grafana shows the role that each one got.

Keep Grafana's own `admin` account with a good password. It is the way in when Bloodwood is not to be reached.

**`Admin` in Grafana is not everything.** It is the administrator of dashboards and people in one organisation. To end somebody's session you need Grafana's server administrator, which is `admin` at first. To give that to a group as well, add
`allow_assign_grafana_admin = true` and write `'GrafanaAdmin'` in place of `'Admin'` in `role_attribute_path`.

### Only some people

In the console press **Only a group…** on the application's page, or `bloodwood app set charts --group Engineering`. Whoever is not in it is told so by Bloodwood. When somebody leaves
the group they cannot sign in again, but a session that is open in Grafana goes on, as below.

## When somebody leaves

[Disable the account](accounts.md#somebody-leaves). From then on the person cannot sign in to Grafana again. **A session that is open there goes on**, for as long as `login_maximum_lifetime_duration` says.
The application's page in the console names the person under **It has not heard of**. So, at once:

1. In Grafana, as `admin` or [another server administrator](#connect-it): **Administration**, **Users and access**, **Users**, and choose the person.
2. Under **Sessions** press **Force logout from all devices**.

Grafana's **Disable user** does not work for people from outside. It says `Could not disable external user`. It is not needed, because Bloodwood lets nobody in who is disabled.

Service accounts and their tokens belong to Grafana and not to a person. If the person knew such a token, replace it.

**A group was taken away from somebody?** They keep the role until they sign in again. Force the logout in the same way if it cannot wait.

## Replace the secret

As in [Replace a secret while people work](web-applications.md#replace-a-secret-while-people-work). Grafana reads `grafana.ini` when it starts, so start it again after step 2 there. People stay signed in.

## When another server takes over

Nothing has to be done. Grafana needs the `ca.pem` of that server in its file, see step 2 above, and [people's browsers](sign-in-address.md#prepare-it-on-a-quiet-day) need it as well.

**With `validate_id_token = true`** Grafana also checks the signature of each token. That is not needed here, because it fetches the token from Bloodwood itself over TLS. If your rules ask for it:

- Add `jwk_set_url = https://id.corp.example.test:10443/openid/keys`.
- Grafana does not use `tls_client_ca` for that address. The computer or the container has to trust the certificates: put the `ca.pem` files into a folder that Grafana can read, and set the environment variable
  `SSL_CERT_DIR=/etc/grafana/ca:/etc/ssl/certs` for it.
- Grafana keeps the keys for a while. When you [add a server](servers.md#add-a-server), start Grafana again afterwards, so that it knows the new one's key before that has to take over.

## When it goes wrong

Grafana says `Login failed` with a few words, such as `InternalError` or `Failed to get token from provider`. Its log has the reason, in the lines with `generic_oauth`. Bloodwood's output has the other half.

| Grafana's log | Do this |
|---|---|
| `certificate signed by unknown authority` | `tls_client_ca` is missing, or lacks the server that answers now. For `Error retrieving JWKS` see [above](#when-another-server-takes-over) |
| `permission denied` for the file with the certificates | Grafana runs as an account of its own, which has to be able to read it. Copies of `ca.pem` from servers that were made before 31 December 2026 can only be read by their owner: `chmod 644` |
| `Error getting email address` | The person has no mail address in the directory. Grafana needs one: `bloodwood user set NAME mail=…` |
| `signing key not found` | `validate_id_token` is on, and Grafana has old keys. Start it again |
| After signing out: `The application did not say which one it is` | `client_id=charts` is missing in `signout_redirect_url` |
| Nothing, and Bloodwood says `is not registered for the address that it wants you to go back to` | `root_url` differs from the registered address |
| Nothing, and Bloodwood says `sent a wrong secret` | The secret in `grafana.ini` is another one |

Bloodwood is not affiliated with Grafana Labs. Grafana is a trademark of Grafana Labs.
