# Keep web applications going when a server is lost

A [web application](web-applications.md) that was set up with the name of one server stops when that server does: nobody can sign in to it, and it
hears of no sign-outs. This page gives all your applications **one address that belongs to no single server**. One server looks after it. When that
one is lost, you tell another to take over, and the applications go on without any change.

**For whom:** every domain with web applications and more than one server. With one server only it does no harm, and saves you from changing
every application later.

**Who may:** Domain Admins and Enterprise Admins set the address and move it.

**Where:** always at the server that is to look after it. In the [console](../console.md) that is the one that you are signed in to: press **Web applications** at
the foot of the tree, then **Shared address…**. The commands run on that server itself.

| | Without it | With it |
|---|---|---|
| Applications know | `https://dc1.corp.example.test:10443` | `https://id.corp.example.test:10443` |
| `dc1` is lost | Set up every application anew, for another server | One command on `dc2` |
| People who are signed in there | Stay in, whatever happens to their account | Stay in. Whoever is disabled is signed out |

## Prepare it on a quiet day

You need two servers of [one domain](servers.md#add-a-server). Do all of this **before** you lose one. After that it is too late for steps 2, 4, 6 and 7.

1. **Turn it on at both servers**, in each `bloodwood.conf`, and start them again. See [Turn it on](web-applications.md#turn-it-on).

   ```sh
   sed -i.bak 's/^passkeys = .*/passkeys = true/; s/^openid = .*/openid = true/' lab/bloodwood.conf
   ```

2. **Have both certificates name the address.** Servers that were made after 30 December 2026 name `id` in their domain already. For
   an older one, or for another name, do this **at one server at a time**:

   ```sh skip
   bloodwood new-certificate id.corp.example.test --home lab
   ```

   Start that server again, and wait until `bloodwood repl` says `in step` on **both** servers. Only then do the same at the other one. They tell each
   other of a new certificate, and if both change at once, neither trusts the other any more. (The way out: at one of them stop the server, put
   the folder `tls.before-…` back in place of `tls`, start it, and wait.)

   This also makes a new `tls/ca.pem`. Everybody who had the old one needs the new one.
   If your certificates come from an authority of your own, ask it for ones that name both the server and the address.

3. **Set the address**, on the server that is to look after it now. Use the port that people and applications reach, and the same one at both servers.

   **In the console:** press **Shared address…**. It proposes one. Press **Use this address**.

   ![The page for the shared address before there is one, with a proposal](../assets/console/set-shared-address.png)

   **On the command line:**

   ```sh
   bloodwood app address https://id.corp.example.test:$((10443 + ${DOCS_OFFSET:-0}))
   bloodwood app address
   ```

   It can be any name below the domain, but not the domain itself and not the name of a server. It answers `is looked after by this server` and `can look after it`.

4. **Give the other server the same `tls/applications.pem`**, if you [use one](web-applications.md#signing-out). It is not passed on. Without it people can sign in after a
   takeover, but applications hear of no sign-outs.

5. **Ask the other server** whether it could take over. Sign in to it with the console and press **Shared address…**. It has to offer **Have dc2… look after
   it…**. If it says **cannot take over**, it says why. Put that right today.

   ![The same page at the second server: who looks after the address, how old the copy of the sessions is, and the button to take over](../assets/console/shared-address.png)

   On the command line `bloodwood app address` says `This server, dc2…, can look after it`, or `CANNOT LOOK AFTER IT` and why. `BUT NOT EVERYTHING WOULD WORK` means that the
   file from step 4 is missing, or is not the same at both.

6. **Set up each application** with the new address as its issuer, and give it what it needs to trust **both** servers:

   | It needs | Why |
   |---|---|
   | Issuer: `https://id.corp.example.test:10443` | It stays the same whichever server answers |
   | The `tls/ca.pem` of **both** servers, as trusted authorities. One file can hold them one after the other | Each server has its own certificate. With an authority of your own, that one is enough |
   | Nothing else | Client ID and secret are in the directory, so every server knows them |

   **Until you have done this, the application still depends on one server**, whatever the console shows under **What the application has to know**. When the last sign-in came by a
   server's own address, the application's page and `bloodwood app list` at that server say so.

   **Then end the old sessions in the application**, for example by starting it again. Sessions from before the change belong to the old address: only the first
   server knows them, and the application may not take its word for them any more.

7. **Have people's browsers trust both servers.** They open the sign-in page at the address, and the other server shows a certificate from its own `tls/ca.pem`. A browser that does not know that
   file shows a warning instead of the page, such as `NET::ERR_CERT_AUTHORITY_INVALID`. So hand out the `ca.pem` of **both** servers to every computer and telephone, the way you hand out other
   certificates, as a trusted authority. With an [authority of your own](../certificates.md#the-servers-own-certificate) that everybody trusts already, there is nothing to do.
   Do this before step 8. A browser that has shown the warning once may go on refusing until it is started again.

8. **Try it.** [Move the address](#move-it-on-purpose) to the other server, sign in to each application **from an ordinary person's computer**, and move it back. Whatever
   fails here would have failed on the bad day.

**The name in DNS:** if `id.corp.example.test` is in a zone of this domain, the server in charge leads it to itself, within seconds after a move.
Computers may remember the old place for a minute. If you have led the name elsewhere yourself, such as to something that forwards, or with an
alias, the servers leave it alone and say so. Then you, or the forwarder, have to send people to the server in charge.

Applications that still have a server's own address go on as before. Both work side by side, so you can change one application at a time.

## The server is lost

**First make sure that the lost one is really off, and stays off.** Then, at a server that is left:

**In the console:** sign in to that server. If the console says **Not connected**, type the other server's name, its port and its own `ca.pem` right there. Press **Web applications**, **Shared address…**, and
**Have dc2… look after it…**. The console asks the lost server first. When that does not answer, it asks you:

![The question whether the server that looks after the address is lost, before another takes over](../assets/console/take-address.png)

Press **Take over**. The page then says that `dc2` looks after it.

**On the command line:**

<!-- not run here: tests/lifecycle does these steps -->
```sh skip
# 1. Make sure that the lost one is really off, and stays off.
# 2. Take over. This is refused while the other one still answers.
bloodwood roles take web --seize
# 3. Look.
bloodwood app address
bloodwood app list
```

`bloodwood roles take all --seize`, the first step when [a server is gone for good](servers.md#a-server-that-is-gone-for-good), does this as well.

| What | What becomes of it |
|---|---|
| New sign-ins | Work as soon as the name leads to the new server |
| People who are signed in to applications | Stay signed in, and notice nothing |
| The page at the address itself | Asks for the password or passkey once more |
| Somebody signs out, is disabled or leaves the group from now on | The applications hear of it from the new server |
| Somebody was disabled while no server was in charge | The applications hear of it right after the takeover |
| A sign-out that an application had not heard of yet | The new server goes on trying |
| Whoever signed in, or signed out, **in the last second or two** before the loss | The new server does not know that. If the lost one ever comes back, it says so, and the new one makes up for it. Until then `disable` does not reach the sessions from that moment, and whoever signed out in it may still be signed in at an application |

The server's output says how old its knowledge is:

```text
it goes on with 12 sessions of web applications and 1 sign-outs that wait, as they were at 20261230052234.0Z. Whoever signed in after that is not known here
```

If that time is long before the loss, the two servers had not spoken for a while. If it says `IT KNOWS NO SESSIONS`, it never had a copy, for example
because `openid` was off there. In both cases end the sessions of people who have left in the applications themselves.

### Will it come back?

You need not know that to take over the address. The [other roles](servers.md#operations-master-roles) of the lost server can wait, for days if need be:

| Without the holder of | This does not work | This goes on |
|---|---|---|
| `rid` | A server cannot get more numbers for new accounts when its own are used up. It fetches 500 at a time | Everything else, and new accounts until then |
| `pdc` | Changes to Group Policy files do not reach the other servers | Sign-ins and password changes |
| `schema`, `naming` | Changes to the schema and to the list of domains | Everything else |

- **It will be back** in hours or days: leave them where they are. When it starts, it goes on by itself.
- **It will not be back**, or you cannot wait: [take all roles, and remove the server](servers.md#a-server-that-is-gone-for-good). After that it must never start again.

## The lost server comes back

Somebody finds it, repairs it and starts it. That is no accident: it keeps quiet at the address until it has heard from another server,
and then learns that it is not in charge any more. `bloodwood app address` says `looked after by dc2`. What it began in its last second goes to `dc2`.

While it is **alone**, it answers nobody at the address, even if it was in charge before. It says `was looked after by this server. It has just started, and
waits until it has heard from another one`. Start another server, or, **if you are sure that no other one is in charge**:

```sh skip
bloodwood roles take web --seize
```

**With three servers or more, start the one in charge first.** A server that comes back believes the first other one that it reaches. If that one
was off during the takeover too, it knows nothing of it, and both could act until the one in charge is there again.

If you have [removed it from the domain](servers.md#a-server-that-is-gone-for-good), never start it again.

## Move it on purpose

Before you upgrade or repair the server in charge, move the address to the other one. **Do this at the server that is to have it:** in the console press
**Shared address…** and **Have dc2… look after it…**, or run

```sh skip
bloodwood roles take web
```

The one in charge first passes on every session, then stops, and only then the new one begins. So nothing is missed. People who are signed in to
applications notice nothing. Run the same command on the first server to move it back.

## Undo, or change it

| You want to | Do this |
|---|---|
| Undo a takeover, because the first server was fine after all | Start the first server, wait until **Shared address…** or `bloodwood app address` there says that `dc2` looks after it, and [move it](#move-it-on-purpose) back. If applications could have fetched the keys while the first server was lost, start them again before you move it: that server's key was not among them. Or wait for as long as they keep keys. [Nextcloud](app-nextcloud.md#when-another-server-takes-over) keeps them for an hour, also when it is started again. The console's page looks by itself for two minutes, and after that when you press ⌘R |
| Another address | First have the certificates of **both** servers name the new address, as in [step 2](#prepare-it-on-a-quiet-day), and hand out what that changes. Then, at a time when few people work, `bloodwood app address https://sso.corp.example.test:10443 --anyway`, with your port, at the server in charge. Then give every application the new address, and start each one again, so that its old sessions end. Without `--anyway` it refuses while applications have sessions by the old one, because they would take no notice of what ends those. A session counts until it ends, or for seven days after its sign-in. In the console, **Change the address** in **Shared address…** does the same once there are none |
| Take back that the address was given up too early | Set the same address again: `bloodwood app address https://id.corp.example.test:10443`, with the same port as before, or type it in **Shared address…**. The applications need no change. Whoever was signed in stays known |
| No shared address any more | Set the applications up with a server's own address **first**, and start each one again, so that its old sessions end. Then `bloodwood app address none --anyway` at the server in charge. Without `--anyway` it refuses for as long as sessions count, as above. In the console it is **Give the address up…** |
| Know who is in charge | The line under **Web applications** in the console (unless `openid` is off at the server that you are signed in to), `bloodwood app address`, `bloodwood roles` or `bloodwood server list`, on any server |

## Why it works like this

- **Why no server takes over by itself.** With two servers, neither can tell whether the other is lost or only the connection between them. If both went
  on, somebody who is disabled at one could stay in through the other. A person can look.
- **Why no key is copied.** Each server signs with a key of its own, `openid.key`. The secret half never leaves it.
- **Why the others' public keys are at the address before they are used.** Many applications keep the keys that they have seen for an hour or longer, and turn people away when they meet another one. Grafana and Nextcloud do. So the
  server in charge publishes the public keys of all servers that could take over beside its own. Each server writes its own into the directory, where only administrators and the servers can write.
- **Why the key of a lost server is not among them.** Whoever takes the address by force says that nobody knows where the other server is. So its key goes out of the directory in the same moment, and what it signs counts for nothing once
  applications have fetched the keys again. When it is started again and has given way, it writes its key there again.
- **Why the role waits after a start.** A server that was lost does not know what has happened since. It is the same rule as for the
  [other roles](servers.md#a-server-that-starts-alone).
- **What travels between the servers:** who has a session in which application, which sign-outs wait, and hashes that tell a browser and a password
  change apart. No passwords, no secrets, nothing that would let somebody in. It goes over the encrypted connection that the servers have anyway.

## Limits

- **If the first server still runs somewhere, but cut off from the others,** it goes on answering whoever reaches it, until it hears from another server. So
  switch it off before you take over. The name in DNS leads people to the new one within about a minute.
- A takeover needs somebody who does it. Until then nobody can sign in at the address.
- The two servers need the same port at the address, or something that forwards it.
- The address has to be below `passkey_domain`, because browsers would not let it use the passkeys otherwise. Any other is refused.
- When a server took over without any copy, and the first one comes and goes more than once afterwards, sessions that have ended can be listed as open again, for up to seven days. Nobody
  gets in by that.
- The seven days, the numbers of sessions and the other [limits of sign-outs](web-applications.md#limits) are the same as before.
- Everything that belongs to the page itself, such as a half-finished sign-in, is lost with the server. People begin again.

## When it goes wrong

| What you see | Do this |
|---|---|
| `Another server looks after this address at the moment` | The name leads to the wrong server. Look at DNS, or at what forwards. `bloodwood app address` says who is in charge |
| `This server has just started and is not sure yet` | It waits for another server. See [above](#the-lost-server-comes-back) |
| `No server looks after this address at the moment` | Its server was removed. On the one that is to have it: `bloodwood roles take web --seize` |
| `roles take web` says that it cannot connect to the server in charge | That one is off. If it stays off, add `--seize` |
| `roles take web` says that the sessions keep changing | Very many people are signing in at this moment. Try again |
| `roles take web --seize` is refused, although the other one is lost | Something still answers at its address. Switch that off first |
| `CANNOT LOOK AFTER IT: its certificate does not name …`, or **cannot take over: its certificate …** | [Step 2](#prepare-it-on-a-quiet-day). Start the server again afterwards |
| `CANNOT LOOK AFTER IT: passkeys and openid are not both true` | [Step 1](#prepare-it-on-a-quiet-day), and start it again |
| After a takeover people see a warning about the certificate, such as `NET::ERR_CERT_AUTHORITY_INVALID` | Their browsers only trust the first server. [Step 7](#prepare-it-on-a-quiet-day), and then start the browser again. Do not have people click past it |
| `WHICH DOES NOT ANSWER`, or **DOES NOT ANSWER** in the console | The server that you are signed in to cannot reach the one in charge. [Is it lost?](#the-server-is-lost) |
| `CANNOT LOOK AFTER IT: another server does not know this one` | Was this server removed from the domain? Then [switch it off](servers.md#one-of-the-old-servers-comes-back). If not, leave it on and look [here](servers.md#a-server-says-that-it-has-no-account-of-another) |
| After a takeover one application says that the certificate or the authority is not trusted | It only has the first server's `ca.pem`. Give it the second one's too |
| After a takeover one application says that a signature or a key is wrong or unknown | It has kept the keys from before the new server was there. Start the application again. See the next row for how to avoid it |
| You have added a server, a lost one has come back, or you have upgraded from a version before 31 December 2026 | Start the applications again before you move the address there. Then they have the new server's key. Or wait for as long as they keep keys. [Nextcloud](app-nextcloud.md#when-another-server-takes-over) keeps them for an hour, also when it is started again. For others look into their documentation |
| `BUT NOT EVERYTHING WOULD WORK: tls/applications.pem is missing here` | [Step 4](#prepare-it-on-a-quiet-day). The server looks at the file once a minute |
| The page of an application, or `app list`, says that the last sign-in came by the server's own address | [Step 6](#prepare-it-on-a-quiet-day) is still to be done there |
| `did not take the news of a sign-out: … answers with 400`, at the server that was in charge before | A session from before the application had the shared address. End it in the application |
| After a takeover people sign in, but applications hear of no sign-outs | `tls/applications.pem` is missing at the new server, or it cannot reach them. `bloodwood app list` says why |
| `the name … leads to …, which is no server of this domain`, or `has other records in DNS than addresses` | Somebody has set that record. Change it yourself, or delete it, and the server writes its own |
| `repl` does not say `in step` since both servers have new certificates | See the way out in [step 2](#prepare-it-on-a-quiet-day) |
| `Web applications share no address, so there is no such role` | [Set one](#prepare-it-on-a-quiet-day) |

## What changes on upgrade

Nothing until you set an address. **Upgrade every server first**: an older one does not know the role, does not keep copies, and refuses to hand it
over. Applications with a server's own address go on as they are.

If your applications already use an address of your own through [`passkey_addresses`](passkeys.md#turn-it-on), such as `https://id.corp.example.test`, set exactly
that one here. The applications need no change, and the sessions that are there go along.

Servers that are made from now on have a certificate that also names `id` in their domain. Certificates that are there already stay as they are.

An older version that is started again leaves the address and the copies alone, and only answers at its own address.
