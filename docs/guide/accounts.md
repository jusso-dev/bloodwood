# Accounts and groups

People, computers and services sign in with accounts. Groups give several of them the same access.
Units (OUs) are folders that policies and [permissions](permissions.md) can be set on.

[The console](../console.md) does most of this in a window. Computers, service names, key files and turning
the recycle bin on are for the commands below, which do the rest as well.

**Who may:** the commands act as the administrator. In the console it depends on the account: by
default Domain Admins, Administrators and Account Operators, and whoever a job was handed to.

## Users

```sh
B=DC=corp,DC=example,DC=test
bloodwood ou add People
echo 'New-Gum-Leaf-99' | bloodwood user add ann --name 'Ann Lee' --ou "OU=People,$B" --mail ann@corp.example.test
bloodwood user show ann
bloodwood user set ann title='Fleet planner' department=Operations
echo 'Tall-Tree-Moss-42' | bloodwood user password ann
bloodwood user must-change ann
bloodwood user disable ann
bloodwood user enable ann
bloodwood user unlock ann
```

| `user add` option | Default |
|---|---|
| `--name` | the account name |
| `--ou` | `CN=Users` in the domain |
| `--upn` | `NAME@` and the domain |
| `--mail`, `--description` | none |
| `--disabled` | the account is enabled |

`user set` replaces an attribute, and `attribute=` clears it. An account name can be given as `ann`,
`ann@corp.example.test` or a distinguished name.

`user flag NAME FLAG on|off` sets one option:

| Flag | What it means |
|---|---|
| `password-never-expires` | The policy's maximum age does not count |
| `password-not-required` | An administrator can set a password shorter than the policy |
| `smartcard-required` | Only a [certificate](../certificates.md) signs in. The password becomes random |
| `sensitive-not-delegated` | No service may act for this user towards another |
| `no-preauth` | Kerberos asks for no proof first, so anyone can try passwords offline. Leave it off |
| `trusted-for-delegation` | The service may act for its users towards **every** service. Prefer the narrower forms |
| `trusted-to-auth-for-delegation` | A ticket that the service made for itself in a user's name can be used towards the services that it [may go to](sign-in.md#let-a-service-act-for-its-users) |
| `no-auth-data` | Its tickets carry no group list |

All start off.

## Groups

```sh
bloodwood group add Staff --description 'Everybody who works here'
bloodwood group add Planners --scope global
bloodwood group add-member Planners ann
bloodwood group add-member Staff Planners
bloodwood group show Staff
```

| Scope | Who can be in it | Where it counts |
|---|---|---|
| `global` (default) | Users, computers and global groups of this domain | Everywhere |
| `universal` | The same, and other universal groups | Everywhere |
| `local` | Anyone, also from [trusted forests](trusts.md) | In this domain |

`--distribution` makes a group for mailing lists. It gives no access to anything.

Members of a group in a group count as members. Changes to groups count from a user's next sign-in,
because the ticket carries the list.

**Protected Users** is a group for administrators. Its members get tickets for four hours only, and no
service can act for them.

## Computers

A machine makes its own account when it [joins](clients.md). To make one ahead:

```sh
bloodwood computer add desk7
bloodwood computer list
```

Ordinary users may not add computers. `bloodwood policy set machine-quota=10` would let each of them
add ten.

## Somebody leaves

1. **Disable** the account, rather than delete it: `bloodwood user disable ann`. From then on nobody can sign in with it, and it gets no new
   Kerberos tickets. Its groups, its mail address and what it owns stay as they are, for whoever takes over.
2. **Look where the person is still signed in.** (**Last sign-in** will not tell you: each server only notes the sign-ins that it has seen itself.) At the end of the **Account** page in the console, **Web applications** lists them.
   Those that can [hear of sign-outs](web-applications.md#signing-out) go from the list within a minute, usually in seconds.
   Where it says **It has not heard of that**, the person may still be working. It also says why. Put that right on the application's page, or end the session in the application.

   **Programs and tokens are not in that list.** An app password on a telephone or an access token goes on working, also in an application that heard of the sign-out. End those in the application. For
   [Grafana](app-grafana.md#when-somebody-leaves), [Gitea](app-gitea.md#when-somebody-leaves) and [Nextcloud](app-nextcloud.md#when-somebody-leaves) the steps are written down.

   ![The end of the Account page of somebody whose account was disabled: two web applications have not heard of it, so this person may still be signed in there. App passwords and tokens are not in the list](../assets/console/person-sessions.png)

   ```sh
   bloodwood app sessions --user ann
   ```

   With a [shared address](sign-in-address.md), ask the server that looks after it: it knows all sessions by that address. If that one was lost and another has taken over, the new one
   knows what it had copied by then, usually up to a second or two before. It has said how old its copy was. When that is long ago, or it had none, [end the sessions of whoever has left in the
   applications](sign-in-address.md#the-server-is-lost) as well. Sessions by a server's own address are only known at that server. If applications use such addresses, ask each server: sign in to it with
   the console, or run the command there.
3. **What goes on for a while:** a file server or another service that the person was using does not ask again. A connection that is open stays open,
   and a ticket that the person has already is good until it ends, at most `ticket_hours`, which is 10 hours unless you changed it. If that is too long,
   end the person's sessions at that service, or take away the computer.
4. **What the person knew:** passwords of [services](#service-names-and-key-files), and the [secrets of web applications](web-applications.md#replace-a-secret-while-people-work)
   if they looked after some. Replace those.
5. Delete the account when nobody needs it any more. With the [recycle bin](#the-recycle-bin) on, you have 180 days to change your mind.

## Service names and key files

A service such as a web server needs a service principal name on its account, and a key file (keytab).
The password that you type for the key file must be the account's own.

```sh
echo 'Front-Door-Lamp-71' | bloodwood user add web --name 'Web server'
bloodwood spn add web HTTP/web.corp.example.test
bloodwood spn list web
echo 'Front-Door-Lamp-71' | bloodwood keytab HTTP/web.corp.example.test --account web --out web.keytab
```

Anyone who can read the key file can be that service. A name can be on one account only. After a new
password, write the file again.

## Powerful accounts

The server sets the permissions of administrators and of the groups that give power back to one
template, `CN=AdminSDHolder,CN=System`, every hour. So a job handed over on a folder never reaches an
administrator who is in it, and a permission set on such an account does not last.

Somebody who leaves those groups keeps the template. Open the account's Access page in the console and
press **Inherit again**, so that it follows its folder like everybody else's.

## The recycle bin

It starts off, as in Active Directory, and cannot be turned off again. With it, a deleted object can be
brought back with its attributes and its groups. Without it, it comes back as little more than its name
and SID: no groups, no password, and disabled.

```sh
bloodwood feature enable recycle-bin
bloodwood user delete ann
bloodwood trash list
bloodwood trash restore "$(bloodwood trash list | awk -F '\t' '$2 == "Ann Lee" {print $1}')"
bloodwood user show ann
```

Objects stay in the bin for 180 days (`msDS-DeletedObjectLifetime`, or `tombstoneLifetime` without it,
on `CN=Directory Service,CN=Windows NT,CN=Services` in the configuration).

### A folder that was deleted by mistake

The console and other programs can delete a folder with everything in it (`bloodwood ou delete` refuses unless it is
empty). Bring it all back in one go:

<!-- not run here: tests/lifecycle does these steps -->
```sh skip
bloodwood trash list
bloodwood trash restore GUID-OF-THE-FOLDER --with-contents
```

- `--with-contents` restores what the same request deleted. What was deleted from the folder earlier stays in the bin.
  The server has to be of 30 December 2026 or later to know that.
- Without it, only the folder comes back.
- Something in a folder that is still deleted cannot come back alone. The command says which folder to restore first.
- When one thing cannot come back, because its name is taken by now for example, the rest still does. Only what was
  in it is left out. The command lists what is missing with its GUID, for when the reason is gone.

![The recycle bin with the time and place of each deletion, and the question before a folder comes back with what was in it](../assets/console/restore-folder.png)

**In the console:** open **Recycle bin** at the foot of the tree. The newest deletions are at the top, with the time and
the place that each was in. Tick the folder and press **Restore**. What was deleted together with it comes back too,
unless you tick single things in it yourself. [Web applications](web-applications.md#it-was-removed-by-mistake) are in this bin too. If you tick only a person, the folders that are missing on the way
to them come back as well, and nothing else. The question says all this before anything happens. What could not be
restored stays in the bin, and the message says why.

## When it goes wrong

| It says | Why |
|---|---|
| `The password does not meet the policy: it is too short` | See [password policies](passwords.md). Resets have to follow length and complexity |
| `There is no account called 'x'` | Use the account name, not the display name |
| `'x' matches 2 accounts` | Use the distinguished name |
| An account cannot sign in | `bloodwood user show NAME` says if it is disabled, locked or expired |

**Limits:** no home folders or profile paths are made on file servers. Logon hours count, and
have to be set with Microsoft's tools or an LDAP program. Allowed workstations (`userWorkstations`) are
stored and **not enforced**.

**Roadmap:** [administration](../roadmap/administration.md), [directory](../roadmap/directory.md).
