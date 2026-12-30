# The Bloodwood guide

For somebody who runs a lab domain. Each page says what a feature does, who may use it, the steps,
every setting with its default, its limits, and what to do when it goes wrong.

| Page | What is in it |
|---|---|
| [Set up a server](setup.md) | Create a forest, every setting, the files on disk, backup, restore, upgrade |
| [Accounts and groups](accounts.md) | Users, groups, computers, units, service names, the recycle bin |
| [Password policies](passwords.md) | The domain's policy, fine-grained ones, which one applies to whom and why |
| [Permissions and delegation](permissions.md) | Who may do what, with a worked example: handing password resets to a service desk |
| [Group Policy](group-policy.md) | Policies, where they are linked, and the order they win in |
| [Signing in](sign-in.md) | Kerberos, SPAKE, armoring, Kerberos over HTTPS, delegation, tickets |
| [Passkeys](passkeys.md) | The account site, where people add passkeys and sign in with them |
| [Web applications](web-applications.md) | OpenID Connect: let web applications sign people in with their account |
| [Grafana](app-grafana.md), [Gitea](app-gitea.md), [Nextcloud](app-nextcloud.md) | Every step and value for these three, what works, and what to do by hand when somebody leaves |
| [Keep web applications going when a server is lost](sign-in-address.md) | One address for all of them, which another server can take over |
| [Sign-in with certificates](../certificates.md) | Smart cards and other certificates |
| [DNS and sites](dns.md) | Zones, records, forwarding, sites and subnets |
| [Several servers](servers.md) | Add a server, replication, operations master roles, a server that is gone, was away or went back in time |
| [Trusts](trusts.md) | Let two forests use each other's services |
| [Clients and members](clients.md) | Linux, Samba and Windows members, LDAP programs, web services, following changes |
| [The console](../console.md) | The desktop program, for people who know Active Directory Users and Computers |

## If you know Active Directory

| Microsoft's tool | Here |
|---|---|
| Server Manager, "Promote this server" | `bloodwood init`, or `bloodwood join` for another server |
| Active Directory Users and Computers | [The console](../console.md), or `bloodwood user`, `group`, `computer`, `ou` |
| Active Directory Administrative Center, password settings | The console's [Password policies](passwords.md#in-the-console), or `bloodwood pso` |
| Active Directory Sites and Services | `bloodwood site`, `subnet` and `repl` |
| Active Directory Domains and Trusts | `bloodwood trust` |
| Group Policy Management | The console's [Group Policy page](group-policy.md#links-in-the-console) or `bloodwood gpo` for links. Microsoft's console or `samba-tool gpo` for what is in a policy |
| DNS Manager | `bloodwood dns` |
| AD FS | [`openid = true`](web-applications.md) and `bloodwood app` |
| ADSI Edit | The console's Attributes page, or `bloodwood set` and `search` |
| `ntdsutil`, `netdom query fsmo` | `bloodwood roles` |
| `repadmin /showrepl` | `bloodwood repl` |
| `setspn`, `ktpass` | `bloodwood spn`, `bloodwood keytab` |
| `dsacls`, Delegation of Control wizard | The console's [Access page](permissions.md) |

## How to read the steps

Commands start with `bloodwood`, the program built in [Set up a server](setup.md). They talk to the
server through a socket in its folder, so run them on the same machine, as the user that runs the
server. They act as the server's administrator. `--home DIR` or the variable `BLOODWOOD_HOME` says
which server.

A new password always comes from standard input. It never goes on the command line, where other users
of the machine could see it. The examples pipe it in with `echo` because they are for a lab. By hand,
run the command alone and type the password.

`tests/docs/run.py` runs the steps on these pages against a fresh server, so they are known to work.
Steps that need another machine or program are marked "not run by the test" on the page.
