# What has been tested

This page is for somebody who has to decide whether to trust Bloodwood with a domain. It says what was tried, how,
and what nobody has tried yet.

**Bloodwood is for labs.** The list of what has not been tested is the reason.

Unless a row says otherwise, everything here passed on the commit that last changed this page
(`git log -1 docs/evidence.md`), from a clean checkout. Nothing lands on `main` before that. All of it ran on macOS. In
Ubuntu 24.04 the unit tests, the life of a domain without the console, a part of the clients and the guide's steps ran as
well, and [GitHub runs those](https://github.com/jusso-dev/bloodwood/actions) for every commit. Every script is in the
repository, so you can run it yourself.

## Life of a domain

`tests/lifecycle/run.py`, with real servers, all on one machine. Around 470 checks in 17 parts. The domain has nested groups, access rights, policies
with files, password policies, DNS records, deleted objects and 110 accounts.

| What happens | What was checked |
|---|---|
| One server goes from the version of 29 December 2026 to this one | All 2,055 objects are the same, with every value and access right, but for the numbers that are left out for new accounts. Passwords, key files and tickets from before work. The console opens the domain (macOS). A deleted person comes back from the recycle bin with groups and password |
| The way back | The old version runs with the copy from before |
| Two servers are upgraded, one after the other | They work together while one is old, in both directions. Nothing is lost |
| A backup of the only server goes into an empty folder at another place, with another address. The original is destroyed | Everything is there as it was. DNS has the new address. No new account gets the identifier of a lost one |
| A backup that the older version made is put back with this one | No new account gets the identifier of a lost one |
| A backup of one of two servers is put back | It takes a new identity, and gets back what happened since. No identifier is used twice |
| A snapshot is put back, and somebody works on it before the other server is heard from | The same. Accounts made meanwhile that share an identifier are named until somebody deals with them |
| The same with three servers: the one that was put back talks to the third and starts again before the one that knows better is there | It is found out, all three end up the same, and nothing is sent again and again |
| The server with all the roles is put back, from a backup and as a disk | Newer policy files on the other server survive and come back. What was edited on the old state is kept aside. It is the master again |
| The same while only a server with older files is there, and the one with the newest comes later | The older files are not taken, and the newest win |
| All three servers are stopped, copied, and started from the copies | They do not wait for each other, and work as before |
| A server is removed | Its account and its DNS records go, and nobody else's do. A removal that was cut off can be finished. A replacement at the same address stays |
| Both servers are lost, and one backup is left | It takes the roles, the lost server is removed, a new one joins |
| One of two servers is away while both sides change things | Both hold the same afterwards, also where they changed the same thing |
| A server was away for longer than deletions are remembered | It is kept out, and gets neither changes nor a role. Both sides say why |
| The server is killed in the middle of work, twelve times | It starts each time, and every change that it had confirmed is there |
| The server stops, is killed or is upgraded while people are signed in to a web application, or the application is away | It still tells the application when somebody signs out or an account is switched off. After an upgrade from the version of 30 December 2026, which forgot, and after a backup, it does so for those it can know of. With two servers, an account that is switched off at the second is passed on when the first is back. The application here is a small one made for the test |
| The server that looks after the shared address of two web applications is moved on purpose, and later killed while people work | Another takes over by one command. Whoever is signed in stays signed in. A sign-out that still waited is delivered, and somebody who is disabled during the outage is out of both and does not get back in. The lost server is then started by mistake, alone at first: it answers nobody, and gives way when it hears from the other. The session from its last second is ended too. At no time do both answer. The applications here are small ones made for the test |
| One of two servers is put back from a backup that is older than the other server | The other one says that it is not known there, and to leave it on. It keeps everything, takes the roles, and a new server joins under the old name. When the disk of the old one is started as well, that one says that a new server has its name, and nobody is disturbed |
| Two servers with a long and bad line between them, and people at work on both sides | `tests/distance/run.py`, on Linux, with real delay, loss and cuts between two networks. New passwords and disabled accounts are on the other side within seconds. When the line is cut, both sides go on, and say within a minute that they do not hear from each other. When it is back, whoever was disabled meanwhile is out on the other side within seconds, and both hold the same objects with the same values. Somebody who is disabled while a large file for Group Policy is copied over the same line is out long before the file has arrived. When the disk of one server is full, the other one says that it asks and keeps nothing, and it catches up when there is room. The test in CI cuts the line for 75 seconds. Once, on 30 December 2026 and before the last fixes, it was cut for a whole hour, with some 6,000 changes on both sides meanwhile. Everybody could sign in on both sides. The second server used up its numbers for new accounts and said so. Whoever had been disabled was out on the other side 63 seconds after the line was back, and both sides then held the same 1,701 objects |
| The disk is full | Changes are refused with a reason, sign-in goes on, and it saves again when there is room. Skipped where a small disk cannot be mounted, which it says |

## Clients that others wrote

`tests/interop/all.sh`, 23 suites. [The table in the README](../README.md#what-works-and-with-which-clients) says which
client did what.

| Area | With |
|---|---|
| LDAP | OpenLDAP, ldap3, Impacket |
| Kerberos | MIT Kerberos, macOS Heimdal |
| Linux members | SSSD, adcli, Samba winbind, `samba-gpupdate` |
| Files and remote calls | Samba `smbclient`, `rpcclient`, `net` and `samba-tool`, Impacket |
| Web services | Microsoft's WCF client for .NET |
| Passkeys and the account site | Chromium and Firefox, with simulated authenticators |
| Web applications, with signing out of them | Apache with `mod_auth_openidc`, in both browsers |
| Web applications, when the server that signs people in is killed and another takes over | The same, in Chromium. The module fetches the new server's key by itself. For those that do not, it is published ahead of time, which `tests/lifecycle` checks |

## Everything else

| What | How |
|---|---|
| The rules inside each package | `blood test`: over 280 tests, some with random input. One puts three servers back to old states at random and checks that nothing is lost |
| The console | `tests/console/e2e.sh`: a day of a service desk by clicks and keys, and a web application from adding it to getting it back, drawn off screen, on macOS |
| A week as a new administrator | By hand, once, on 30 December 2026: an AI agent that knew Microsoft's tools and had only the guide and the console. It connected two applications, corrected a wrong address, replaced a leaked secret while people worked, took over an application without notes, undid a deletion and dealt with somebody who left, with Apache and Chromium. All of it worked. What was wrong or confusing was put right afterwards, and the worst cases were tried again. **No person has done this yet** |
| Grafana, Gitea and Nextcloud | By hand, on 30 December 2026, in their official containers, with two servers: signing in and out, groups, changed names and addresses, a new secret, somebody who is disabled, and a takeover. Then a new AI agent connected all three from their pages in the guide, with the console, in one to two minutes each, went through every row of the tables there, got somebody who had left out of everything, and replaced a secret while people worked. That found, among others: Grafana and Nextcloud turned people away after a takeover because they kept the old key, a sign-out that Nextcloud refused was forgotten without a word, and an address in Grafana's page that only worked for ten minutes. All of that was put right and the changed parts were tried again, but not by somebody new. **No person has done this yet** |
| Losing the server that signs people in, on a working day | By hand, once, on 30 December 2026: a new AI agent with only the guide and the console, two servers, and Apache with the wiki and the rota. It prepared the shared address, and moved it on purpose as a rehearsal. Then dc1 was killed while people worked. New sign-ins were down for about 40 seconds, and whoever was signed in noticed nothing. Somebody who left that morning was out of both applications within two seconds. The next day dc1 was switched on by mistake, and gave way within a second. The guide did not say everything that has to be prepared, and nothing showed that an application still depended on one server. Both do now. **No person has done this yet** |
| A bad week, with one old backup | By hand, once, on 30 December 2026: a third AI agent, new to the company, with the guide, the console and a few messages of a colleague who was away. Both servers were lost, and the only backup was two days old. A trainee had put it back, and had then given up the address of the web applications too early. That was undone with one command, and people were back in both applications about 23 seconds after the call. Somebody who had left since the backup was enabled again by it, and was disabled before the applications worked again. A second server was joined and made ready, the disk of a removed server was started by mistake and did no harm, and at the end the first server was switched off and the second took over. An account that had to be made again stayed somebody new for the applications: that cannot be undone. The guide had forgotten that people's browsers have to trust the second server, put the steps after a restore in an order that let leavers in, and did not say enough about accounts that are made again. That was put right afterwards. The changed steps have not been tried by somebody new again. **No person has done this yet** |
| The steps in the guide | `tests/docs/run.py` runs those that need no other machine |
| Windows Server 2025 as a member | By hand, once, on commit `3ed9d2f` of 28 December 2026. See [the report](windows-test.md). **Not repeated since** |

## What has not been tested

| What | What that means |
|---|---|
| **Windows since 28 December 2026** | Everything after commit `3ed9d2f` has only been tried with other clients. That includes every feature since |
| **Windows 10 and 11** | Never tried. Only Windows Server 2025 |
| **Real devices for passkeys** | No phone, security key, Windows Hello, Safari or Edge. Browsers played the device |
| **The console in a real window** | It has been drawn and used off screen on macOS only. Never on Windows or Linux |
| **Power failure** | Killing the program is tested. Cutting the power, or a disk that lies about what it has written, is not |
| **Snapshots of real virtual machines** | The state that they leave behind was imitated with files. One that is put back with its memory was not tried |
| **Servers of different versions, one of them put back** | Only upgrades were tried with mixed versions |
| **Size** | The console was tried with 10,000 objects. No server has held more in a test here, and none has run for weeks |
| **Distance** | Slow, lossy and cut lines between servers are made up on one machine ([how](../tests/distance/run.py)). No two servers have stood in different places, and no computers or people were far away from their server |
| **More than three servers** | Never tried |
| **Two servers that are cut off from each other but both reached by people** | The guide says to switch the first one off. What happens if nobody does was thought through and not tried: both answer until they hear from each other |
| **An attack on purpose** | Tests send damaged and crafted input, and reviews looked for ways in. But nobody has set out to break into a running server and reported on it. That round was planned for 30 December 2026 and **has not been done** |
| **Someone who attacks it for a living** | No outside security review has taken place |
| **Web applications other than these four** | Apache's `mod_auth_openidc` is tried again with every change. Grafana 13.0.2, Gitea 29.0.0 and Nextcloud 35.0.4 were tried by hand, once, with passwords and in Chromium. Passkeys, SSH keys in Gitea and Nextcloud's own programs were not tried with them. A newer version can behave differently |
