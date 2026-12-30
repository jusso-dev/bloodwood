# Changes

What is new, what was wrong, and **what you have to do** when you put a newer version in place. There are no releases yet, so
the dates are those of `main`. [How to upgrade](docs/guide/setup.md#upgrade) says how, and to make a backup first.

## After commit `e780a97` of 30 December 2026

**Servers that are far apart.** Two servers were run with a slow, lossy and then a cut line between them, with people at work on both sides. This is what came of it.

- **[Servers](docs/guide/servers.md#how-far-behind-a-server-is) in the console** says when this server last heard from each other one, and whether that one has what was changed here. The foot of the tree says when a server is out of touch. Before you disable somebody, the question says where
  that does not count yet.
- It also says when a server **asks for changes and cannot keep them**, for example because its disk is full. From the other side that looked like a server in step. **In step** now stands there only when both directions work.
- `bloodwood repl` says the same, with the lines `gives to` and `now`. When a server cannot be reached, it says since when. A line `SYSVOL files of` says when files for Group Policy did not all arrive.
- **Changes do not wait for files any more.** While a server copied large files for Group Policy, it heard of nothing else, so whoever was disabled could still sign in there until the last file had arrived. Now files have a connection of their own.
- A sign-in that fails because its password is still on the way is tried again at the server with the `pdc` role also when that is far away: up to 6 seconds instead of 3, if that server is there and only the line is slow.
- **A server can join over a slow line.** Before, `join` gave up after 30 seconds, whatever had arrived. Now it goes on for as long as something comes.
- **A cut line is noticed within a minute.** Before, a server said `in step` for up to five minutes after the line was cut, and did not try again in that time.
- After a cut, everything that was changed meanwhile comes in one piece. After an hour that took a minute here, and until then whoever was disabled could still sign in on the other side.
- The guide says [what to expect](docs/guide/servers.md#servers-that-are-far-apart) of servers in different places, and what to do while the line is cut.

**On upgrade:** nothing to do. A server that has not been upgraded does not say how it is doing, and the console tells you so. Where there are several servers, each one writes how often it asks for changes (`replicate_seconds`) beside its address in the directory. An old server ignores that.

## After commit `5cdf093` of 30 December 2026

**Grafana, Gitea and Nextcloud sign people in with Bloodwood.** Each has a page in the guide with every step, what works, and what to do by hand when somebody leaves:
[Grafana](docs/guide/app-grafana.md), [Gitea](docs/guide/app-gitea.md), [Nextcloud](docs/guide/app-nextcloud.md). This is what came of trying them.

- **After a takeover applications go on at once.** Many keep the keys that sign tokens for an hour and turned people away until then, Grafana and Nextcloud among them. The keys of the servers that could take over are published
  [ahead of time](docs/guide/sign-in-address.md#why-it-works-like-this) now, and that of a lost server is not.
- **An application with a secret can do [without PKCE](docs/guide/web-applications.md#an-application-that-does-not-know-pkce)**, when an administrator allows it: `bloodwood app set git --pkce optional`, or **Let it do without…** in the console. Gitea needs that.
  It stays the exception. The server's output says when an application is refused for this.
- **Which secret an application used last** stands on its page and in `bloodwood app list`. `--stop-old` refuses while that was an old one, unless you add `--anyway`. Before, nothing told you that an application had not taken the new one.
- **A sign-out that an application refuses is not forgotten any more.** When the address for sign-outs was wrong by one letter, an application such as Nextcloud answered `400`, the server gave up, and nothing showed that the person was still signed in. Now the
  application's page and the person's page say so, and the application is told when the address is right. Only when it has taken others at that address does a refusal mean that it does not know the session any more.
- The page of somebody who is disabled reminds you that app passwords, tokens and programs on telephones belong to the applications. The question on the sign-out page no longer promises more than applications can do.
- `tls/ca.pem` of a new server can be read by every program that gets a copy. Before, only the owner could read it, and a copy keeps that.
- The guide has a [list to try](docs/guide/web-applications.md#try-an-application) for any other application, and says to have applications remember people by `sub`. Otherwise somebody new who gets an old account name can get the files of the person before.

**On upgrade:** upgrade every server. Each writes its public key into the directory when it starts. Then start your applications again before you move the shared address, so that they have the keys of all servers. Nextcloud needs an hour, or [a command](docs/guide/app-nextcloud.md#when-another-server-takes-over). The rights of a `ca.pem` that is there already do not change: `chmod 644`
the copies that you hand out.

## After commit `48b266a` of 30 December 2026

**Web applications survive the loss of a server.**

- A domain can have [one address for all its web applications](docs/guide/sign-in-address.md), which belongs to no single server:
  `bloodwood app address https://id.corp.example.test`. One server at a time looks after it.
- When that server is lost, `bloodwood roles take web --seize` on another one takes over, and so does `roles take all --seize`. The applications need no change. Whoever is signed in stays
  signed in, sign-outs that were still to be delivered are delivered, and whoever is disabled during the outage is out. The exception is whatever happened
  [in the last second or two](docs/guide/sign-in-address.md#the-server-is-lost) before the loss: the new server does not know that until the lost one comes back.
- `bloodwood roles take web` moves the address on purpose, and passes on every session first.
- A server that comes back by mistake answers nobody at the address before it has heard from another one, and then gives way.
- `bloodwood app address` on any server says who is in charge, and whether this server could take over.
  It also says when `tls/applications.pem` is missing there. `bloodwood app list` names each application whose last sign-in came by the server's own address, because that one would stop with it.
- The address is not changed or given up while applications have sessions by it, unless you add `--anyway`. Nobody could end those afterwards.
- In the console, **Web applications** says who looks after the address. **Shared address…** sets it, moves it to the server that you are signed in to, and takes it over from a lost one after asking whether that is really off.
- After a restore, the guide lists [what the backup does not know](docs/guide/setup.md#what-changed-after-the-backup), beginning with whoever left since then, because they are enabled again.
- `bloodwood user show` has the identifier by which web applications know somebody. `bloodwood join` says when the new server has to be prepared for web applications.
- The console and `bloodwood app address` say when the server in charge does not answer.
- A server that others do not know any more says so, and what to do: [switch it off, or keep it](docs/guide/servers.md#a-server-says-that-it-has-no-account-of-another). Before, `repl` and the log only had `data 525`.
- A server that has not heard from another one since its start refuses to change or give up the shared address, because another may look after it by now.
- `bloodwood new-certificate NAME` replaces a server's own certificate, for example to add the name of the address. New servers name `id` in their domain by themselves.

**On upgrade:** nothing changes until you set an address. Upgrade every server before you do. Applications that were set up with a server's own address go on as before.

## After commit `1385fe2` of 30 December 2026

**Who is signed in where.** Somebody who had only the guide spent a trial week with the console and three web applications. This is what came of it.

- A person's **Account** page in the console lists the web applications they are signed in to, and the page of an application names who is there.
  `bloodwood app sessions` does the same. The guide has steps for when [somebody leaves](docs/guide/accounts.md#somebody-leaves).
- When somebody signs out or is disabled, and an application has no address to hear of it, the server no longer forgets that. The console says that the
  person may still be signed in there, and the application is told if it gets an address within seven days. Before, the console said that nobody was signed in.
- **A group that is typed but not chosen is refused** in the form for a new application. Before, the application was open to everybody. The form for a password policy does the same.
- Somebody who may not use an application reads that at Bloodwood, and is not sent back to an error of the application.
- The server writes down the address that an application asked for when it is not a registered one.
- An application can have notes, such as who looks after it. The list shows **Hears no sign-outs** for an application that is in use without an address for them.
- Whoever leaves while an application is deleted is no longer shown as signed in there. The application is told when it is restored.
- The questions before you disable, delete or limit something say what happens to people who are signed in.

**On upgrade:** nothing to do.

## After commit `268421f` of 30 December 2026

**The console looks after web applications.**

- [**Web applications**](docs/guide/web-applications.md#add-an-application) at the foot of the tree: add one, see its secret once, replace the
  secret, correct its addresses, say who may use it, switch it off, remove it and bring it back.
- An application can be switched off without being deleted, and can have two secrets for a while, so that a secret is replaced while people work:
  `bloodwood app disable`, `bloodwood app secret NAME --keep-old`.
- `bloodwood app set` also changes the addresses to go back to, the title and the group. That took deleting it before.
- A deleted application can be restored, in the console and with `bloodwood trash`.
- In the console, another object or page opens at its top and not where the last one was scrolled to. The first click after a form has closed goes
  where it is meant to.
- `bloodwood app list` says so when it cannot find out about sessions. Sign-outs that wait behind slow ones are passed on sooner.

**On upgrade:** upgrade every server before you switch an application off or keep an old secret. An older server knows neither.

## After commit `46b87a5` of 30 December 2026

**Web applications hear of sign-outs, whatever happens to the server in between.**

- The server keeps who is signed in to which application on its disk. A restart, a crash or an upgrade no longer loses it.
- An application that cannot be reached is told later, for seven days instead of a minute and a half.
- `bloodwood app list` says how many sessions each application has, and what has not reached it yet and why.
- One account can have 200 sessions instead of 50, and they are remembered for seven days instead of one.
- The sessions of an application that was removed by mistake are there again when it is restored.

**On upgrade:** nothing to do. Sessions from before the upgrade are not known, because the older version forgot them when it
stopped. If somebody has just left, end their sessions in the applications once.

## 30 December 2026, up to commit `46b87a5`

- Web applications hear when somebody signs out or may not go on, and can send people here to sign out:
  `bloodwood app set NAME --sign-out URL --after-sign-out URL`. **On upgrade:** give each application its address.
- [A film](https://films.middler.io/bloodwood), and [what is real in it](docs/film/README.md).
- The console: a new name reaches every field, what one action deleted can be restored together, wrong forms say why, and many
  smaller faults are gone.
- Upgrades, backups, restores and lost servers are tested, and [the guide](docs/guide/setup.md#back-up) says how. A server
  that was put back from a copy notices it. **On upgrade:** the first start leaves out 100,000 numbers for new accounts, in case
  the folder is an old backup.
- Web applications can sign people in with OpenID Connect (`openid = true`), and people can use passkeys
  (`passkeys = true`). Both are off by default.
- The console signs in with a Kerberos ticket, and shows permissions, password policies and which Group Policy counts where.

## 29 December 2026

- [The console](docs/console.md), a desktop program for administrators.
- [The guide](docs/guide/README.md), whose steps a test runs.
- Sign-in with certificates, with SPAKE, and over HTTPS from outside the network.
- **Gone for good:** RC4, unsigned LDAP, LDAP version 2 and SMB before version 3. The server does not start with a setting that asks
  for one of them.
- Several servers can share a domain, with roles that move between them.
