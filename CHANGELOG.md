# Changes

What is new, what was wrong, and **what you have to do** when you put a newer version in place. There are no releases yet, so
the dates are those of `main`. [How to upgrade](docs/guide/setup.md#upgrade) says how, and to make a backup first.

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
- [A film](docs/film/README.md).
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
