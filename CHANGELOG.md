# Changes

What is new, what was wrong, and **what you have to do** when you put a newer version in place. There are no releases yet, so
the dates are those of `main`. [How to upgrade](docs/guide/setup.md#upgrade) says how, and to make a backup first.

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
