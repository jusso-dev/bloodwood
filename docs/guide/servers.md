# Several servers

A domain can have more than one server. Each takes changes and pulls the others' changes over TLS, and a
client can use any of them. This is Bloodwood's own protocol: a Windows domain controller cannot take
part.

**Who may:** adding a server needs the password of a member of Domain Admins. The other commands act as
the administrator of the server that they run on.

## Add a server

You need the first server's `tls/ca.pem`, copied by a way you trust, and a connection to its LDAPS port.
The first server has to run.

```sh
export FIRST=$BLOODWOOD_HOME
echo 'Red-Gum-Sap-2027' | bloodwood join --server dc1.corp.example.test --address 127.0.0.1:$((10636 + ${DOCS_OFFSET:-0})) \
    --ca "$FIRST/tls/ca.pem" --host dc2 --port-offset 1000 --home second
```

| Option | Default | What it is |
|---|---|---|
| `--server` | none, required | The full name of a server that is in the domain |
| `--address` | none, required | Its IP address and LDAPS port |
| `--ca` | none, required | Its `tls/ca.pem` |
| `--host` | none, required | The new server's name |
| `--user` | `administrator` | Who joins it |
| `--own-address` | `127.0.0.1` | The address that this one listens on, and that the others use for it. On another machine it has to be that machine's own |
| `--port-offset` | `0` | Added to every port |
| `--home` | `lab`, or `BLOODWOOD_HOME` | The folder to make |

```sh background second
bloodwood serve --home second
```

Then look at both:

```sh
bloodwood repl --home "$FIRST"
bloodwood repl --home second
echo 'New-Gum-Leaf-99' | bloodwood user add ann --name 'Ann Lee' --home second
```

**Do web applications sign people in here?** Then the new server cannot take that over yet. `join` reminds you. When the domain has
a [shared address](sign-in-address.md) already, these of [its steps](sign-in-address.md#prepare-it-on-a-quiet-day) are for the new server:

| Step | For the new server |
|---|---|
| 1 | `passkeys = true` and `openid = true`, and the same `passkey_domain` as at the others, if they set one |
| 2 | Only if its certificate does not name the address. `bloodwood app address` on it says so |
| 4 | A copy of `tls/applications.pem`, if the others have one |
| 5 | Ask it whether it could take over |
| 6 | Only the second line: give each application the new server's `ca.pem` as well |
| 7 | Hand its `ca.pem` out to people's browsers |
| 8 | Try it |

Leave out step 3, because the address stays as it is, and leave the sessions in the applications alone.

`repl` lists each server it pulls from, and says `in step` when its changes have arrived. When files for Group Policy have not, a line `SYSVOL files of` says why. Ann appears on the
first server within `replicate_seconds` (15).

## What travels, and when

| What | How fast |
|---|---|
| Password changes, lockouts, disabled accounts | At once. Over a [slow line](#servers-that-are-far-apart) within seconds, and over a cut one when it is back |
| Everything else in the directory | Every `replicate_seconds` |
| Group Policy files (SYSVOL) | From the PDC emulator to the others, at the same pace |

When two people change the same attribute on two servers before those have spoken, one value wins
everywhere: the one that was changed more times, and if that is equal, the later one. Two objects
with one name are both kept, and one gets `CNF:` in its name. An object whose folder was deleted
meanwhile goes to `CN=LostAndFound`.

## How far behind a server is

**In the console:** press **Servers**, at the foot of the tree. For every other server it says when this one last heard from it, and whether it has what was changed here.

![The servers page: dc1, which the console is signed in to, and dc2, which has been out of touch for some minutes, with what that means](../assets/console/servers.png)

The console looks once a minute, also when the page is closed. When nobody uses it for two minutes, or for ten with this page open, it stops until somebody does, so that the server can sign out a console that was left alone. When a server is out of touch, the foot of the tree says **OUT OF TOUCH** with its name, and before you disable somebody the question says where that does not
count yet. The tick **Account is disabled** on the Account page says it as well. The question also says so when a server only may hear of it late, because it does not answer just now or has only just joined, and when the console cannot tell, because your account may not see it. This is for administrators of the domain. Others are told that they may not see it.

| It says | That means |
|---|---|
| **In step** | This server hears from it, and it takes what was changed here |
| **Not known yet** | This server was started a moment ago, or has only just learned of the other one, and they have not spoken in both directions |
| **Not in step** | It has asked for changes and did not keep the last ones. If it stays so, it becomes *out of touch* |
| **No answer just now** | The last try to reach it did not work. On a bad line that happens now and then. If it stays so, it becomes *out of touch* |
| **Joining** | It was added within the last hour and has neither asked for anything nor answered yet. It fetches the whole directory first, and then somebody has to [start it](#add-a-server) |
| **OUT OF TOUCH**, *has heard nothing from it* | What was changed there does not arrive here. The reason stands beside it |
| **OUT OF TOUCH**, *has not asked for changes* | What was changed here does not arrive there, because it is off or the line is cut |
| **OUT OF TOUCH**, *asks for changes, but has kept none of them* | It runs and is reached, and cannot save anything. Its disk may be full. Its log says so: `NOTHING CAN BE SAVED`. When there is room again, it goes on by itself |

**On the command line,** `bloodwood repl` says the same. `bloodwood server list` shows what stands behind the address in its first line:

```text
pulls from  dc2.corp.example.test  192.0.2.2:636  cannot connect, last heard from at 20261230113410.0Z
gives to  dc2.corp.example.test  asked at 20261230113412.0Z  lacked 34 of the updates here  asks every 15 s  known since 20261230070012.0Z
now  20261230114420.0Z  asks every 15 s  started at 20261230070012.0Z
```

| Line | What it says |
|---|---|
| `pulls from` | Whether the changes of that server arrive here. `in step at` is the time when that last worked. When it does not work, the reason stands there, and when it last did |
| `gives to` | When that server last asked for the changes from here, and how many it had not confirmed yet. A few are normal while people work. Many, with an old time, mean that they do not arrive. `asks but does not take them since` stands there when it asks again and again and keeps nothing. `known since` is when this server first knew of it since its own start |
| `SYSVOL files of` | Only when something is to be said: files for Group Policy are being copied from there, or could not all be copied, and why |
| `now` | The time at this server, how often it asks, and since when it runs. What was before that it does not know |

A server is **out of touch** when it has not been heard from, or has not asked, for three times `replicate_seconds` and a minute more. The two can have different settings: each server tells the others how often it asks. A very large number of changes over a slow line can take longer than that, and until they have arrived, the server really is behind. Each server only knows its own side. When `dc1` hears from `dc2` and not the other way round, look at
both.

## Servers that are far apart

Two servers can stand in different towns. **People sign in at the server beside them, so a slow line does not slow that down.** What it slows is how soon one side hears of the other:

| Line | An ordinary change | A new password, somebody who is disabled | A server joins |
|---|---|---|---|
| 300 ms there and back, 2 % of the packets lost, 2 Mbit/s | 1 to 4 s | under 5 s | 40 s |
| 700 ms, 5 % lost, 0.5 Mbit/s | 4 to 9 s | 1 to 13 s | 2 ½ minutes |

These were measured with 300 to 400 objects ([how](../evidence.md)). A new password that has not arrived yet still works on the other side when the line is up: that server then asks the one with the `pdc` role.

**When the line is cut,** both sides go on alone, and people sign in on both. Until it is back:

- **Whoever is disabled on one side can still sign in on the other**, and an old password goes on there. If it cannot wait, call somebody on the other side, and have them disable the account there as well. Both may do it.
- Accounts can be made on both sides. A server has numbers for up to 500 new accounts in stock, and more only come from the server with the `rid` role. It asks for more when fewer than 250 are left. So accounts can be made until the stock is used up, which is sooner when it was low already.
- Changes to Group Policy files wait, and the roles stay where they are. **Do not take a role by force because of a cut line.** The other server still runs, and then both would act in it. See [Operations master roles](#operations-master-roles).

A server notices within a minute that it does not hear from the other. **When the line is back,** they find each other by themselves within `replicate_seconds` and some seconds more. Everything that was changed meanwhile then comes in one piece, and **whoever was disabled is out on the other side when that has arrived**: 7 to 14 seconds after a cut of a minute or two, and a minute
after a cut of an hour with 860 changed objects, on the first line above. After that both hold the same, also where both sides changed the same person ([which change wins](#what-travels-and-when)). Nothing has to be started.

**Large files for Group Policy** take their time over a slow line. Changes to the directory do not wait for them: whoever is disabled meanwhile is out on the other side as soon as otherwise, or some seconds later, because the line is shared. When the line breaks during a copy, the copy begins again up to five minutes later. `bloodwood repl` and the console say so when files are not all there.

Look at the clocks on both sides, because the later of two changes wins by the clock.

## Operations master roles

Some jobs can only be done by one server at a time:

| Role | What it does |
|---|---|
| `schema` | Changes to the schema |
| `naming` | The list of domains and partitions |
| `pdc` | The last word on passwords, and the master copy of the Group Policy files |
| `rid` | Hands out numbers for new accounts |
| `infrastructure` | Has no work in a forest of one domain |
| `web` | Looks after the [address that web applications share](sign-in-address.md). It is only there while there is such an address |

```sh
bloodwood roles --home "$FIRST"
bloodwood roles take pdc --home second
bloodwood roles take all --home "$FIRST"
```

`roles take` moves a role **to** the server that the command runs on. The holder gives it up first, so
two servers never act in one role.

## A server that is gone for good

On a server that is left:

<!-- not run here: tests/lifecycle does these steps -->
```sh skip
# 1. See what the lost one held.
bloodwood server list
# 2. Take its roles by force. This is refused while it still answers.
bloodwood roles take all --seize
# 3. Remove it.
bloodwood server remove dc2
```

`server remove` takes the server out of the directory, removes its records from DNS, and deletes its account, which
could read every secret. Without that, clients go on trying it, and wait each time. It refuses while the server holds a
role or still answers, and it cannot remove the server that you run it on.

- If it is cut off, or says `Not finished`, run the same command again. It goes on from there.
- It removes what the server had written into DNS itself. Records that somebody made and that lead to it, such as an
  alias, stay. The command lists them, so that you can change them.
- An address that another server has too, because it is the replacement, stays.
- **Web applications with a [shared address](sign-in-address.md)** go on: `roles take all --seize` has moved it here. See
  [what becomes of what](sign-in-address.md#the-server-is-lost).
- **Web applications that were set up with the lost server's own address** cannot sign anybody in any more, and hear of no sign-outs. Set each one up
  with [an address for all servers](sign-in-address.md), and end its old sessions in the application itself. This matters most for people who
  have just left.

**Never start the lost server again.** If somebody did, see [below](#one-of-the-old-servers-comes-back). To replace it, [join a new one](#add-a-server) with an empty folder. It can have
the same name.

| Command | What it does |
|---|---|
| `bloodwood server list` | Every server, its roles, and what `repl` says about it: when this one last heard from it, or why it does not |
| `bloodwood server remove NAME` | Removes one that is gone. `NAME` is `dc2` or its full name |

## A server that was away

Just start it. It fetches what it missed, and gives the others what it knows. `repl` says `in step` when that is
done.

**After more than 180 days** (`tombstoneLifetime`, and twice that with the recycle bin on) the others may have forgotten
deletions that it has not heard of. Then both sides refuse to exchange anything, roles and policy files included, and
`repl` says:

```text
refused: This server has been away for longer than deletions are remembered, so it may still hold what was deleted. Remove it from the domain and join a new one
```

Do that: stop it, [remove it](#a-server-that-is-gone-for-good), and join a new one. What was changed only on it is
lost.

Servers note what they forget since the version of 30 December 2026. What was forgotten before that does not count, so
after a long time do not rely on the message: remove the old server anyway.

## A snapshot was put back

Restoring a snapshot of a virtual machine or a disk takes a server back in time without its noticing. The others know
what it did afterwards, and which of its starts they have heard of. So when it next exchanges anything with one of them,
both see that their histories do not fit, however much was done on the old state meanwhile. The server logs
`another server knows later changes of this one than it does itself`. Then:

1. It takes a new identity, and fetches what it had lost. What was done on the old state counts as well.
2. It does not act in its roles until it has heard from another server, which may have taken them.
3. It makes no accounts until the server with the `rid` role has given it new numbers.
4. If it has the `pdc` role, it compares its [policy files](#policy-files-after-that) with those of the others before
   anybody copies or changes them.
5. Whoever signed in to a [web application](web-applications.md#when-the-server-stops-or-is-gone) after the snapshot was made is
   not known here any more, and it says so. End the sessions of people who left in the application itself.

`bloodwood repl` says what it is still waiting for. When the other servers run, all this takes a few seconds. The same
happens when [a backup is put back](setup.md#put-a-backup-back) while others run.

| `repl` says | What it means |
|---|---|
| `waiting for new RIDs from the RID master` | No accounts can be made here. Start the server with the `rid` role |
| `comparing the SYSVOL files with those of the other servers` | Start the others. If they are gone for good, [remove them](#a-server-that-is-gone-for-good). If you do not want to wait, `bloodwood roles take pdc --seize` **on the server that has the `pdc` role** keeps the files as they are there |
| `TWO ACCOUNTS HAVE ONE SECURITY IDENTIFIER` | See below |

### Policy files after that

Every server knows which states its policy files have gone through. So two servers can tell whose are newer:

| The files here | What happens |
|---|---|
| are older than another server's | They are replaced by the newer ones |
| are the same, or newer than all the others' | They stay |
| have changes that no other server ever had, because somebody edited them on the old state | They are replaced too, and what was here is kept in `sysvol.before-…` in the server's folder. Look there for the edits, and make them again |

A server that comes back later with newer files than the holder of the `pdc` role keeps them, and the holder fetches them.

One thing it cannot put right: accounts that were **made on the old state before it heard from another server** may
have numbers that others have too. The servers name them, in their output and in `repl`:

```text
TWO ACCOUNTS HAVE ONE SECURITY IDENTIFIER: 'CN=…' (made 20261230081500.0Z) and 'CN=…' (made 20261230094500.0Z). Delete the one that was made while the server worked on the old state, and make it again
```

Do so at once. Until then each of the two has the other's rights. It is usually the later one.

**What it does not notice:**

- That the only server was put back. [Do this](setup.md#a-snapshot-of-the-only-server).
- A virtual machine that is put back *with its memory*, goes on with a clock that nobody corrects, and exchanges changes
  with a third server before one that knows better. Put back disks, not memory. If it was with memory, start the server
  again at once, before anything is done on it.
- With servers from before 30 December 2026, a server that has done more on the old state than it had lost.

## All servers are gone

There is a [backup](setup.md#back-up) of at least one. Use the newest one, on one machine only. Its age does not matter
here, because nobody is left who knows better. If the machine has another address, change `listen` and `addresses`, and
`replication_address` if that is set, in `bloodwood.conf` before the start.

<!-- not run here: tests/lifecycle does these steps -->
```sh skip
# If there is still a broken folder, move it away first. Otherwise the copy lands inside it.
mv lab broken
cp -Rp backup-of-dc2 lab
bloodwood serve --home lab
# In another window, FIRST: whoever left since the backup is enabled again. Disable each of them now.
bloodwood user disable zoe --home lab
# Take whoever has lost a right since then out of its group again, and limit applications to their groups again.
bloodwood group remove-member Operations bob --home lab
bloodwood app set rota --group Operations --home lab
# Then take every role. Until then web applications cannot sign anybody in, and with this they can.
bloodwood roles take all --seize --home lab
# Then remove each of the others.
bloodwood server list --home lab
bloodwood server remove dc1 --home lab
```

**The server lets people in as soon as it runs, with the accounts and passwords of the backup.** If you know that somebody left on bad terms, start it where nobody can reach it, for example
with the network cable out, and disable them before you connect it. Accounts can be made, and web applications with a [shared address](sign-in-address.md) sign people in, once it has the
roles. DNS has a new address of this server once the others are removed.

Then:

1. **Go through the rest of [what changed after the backup](setup.md#what-changed-after-the-backup).**
2. [Join new servers](#add-a-server) with empty folders. **Do not put back the backup of a second server.** The new ones get everything from the first.
3. With web applications, [prepare the new server](sign-in-address.md#prepare-it-on-a-quiet-day) to take over. The applications and people's browsers have to trust its `ca.pem` too.
4. Make a new backup, and destroy the old one when you no longer need it. In the old one whoever left is still enabled, and secrets that have leaked still count.

If somebody has already tried something, look at where you are: `bloodwood roles` and `bloodwood server list` say who has which role, `bloodwood app address` says what
web applications use, and the server's log has every change since its start. The steps above can be done again, also when some of them are done. If in doubt, start over
with a fresh copy of the backup: what counts is that only one copy runs, and that the backup itself is never started.

### One of the old servers comes back

Say its disk could be read after all, or it was only switched off. **Switch it off again.** It has been removed, so it gets nothing from the others and gives them nothing.
But it still answers whoever has its address, with accounts and passwords as they were on its last day. At the others `sign-in failed for 'DC2$'` is in the log every few seconds, and on it
`bloodwood repl` says:

```text
refused: it has no account of this server. If this server was removed from the domain, switch it off, and leave it off. …
```

If a new server has got its name meanwhile, it says `it has another password for the account of this server` instead.

It cannot be taken back into the domain, even if it knows more than the backup did. **To look something up** that was lost, start a copy of its folder on a machine that has no network, and
read there what you need, for example `bloodwood user list` or `bloodwood group show Operations`. Type that into the running domain. Do not carry over whole files.
There is no command that compares two servers. `bloodwood search '(objectClass=user)' whenChanged` on the copy lists every account with the time of its last change. Those after the backup are
the ones to look at. The same with `group` instead of `user` does it for groups.

### A server says that it has no account of another

`bloodwood repl` on `dc2` says that `dc1` has no account of it. Find out which it is before you switch anything off:

| What happened | What to do |
|---|---|
| `dc2` was removed with `bloodwood server remove dc2` | Switch `dc2` off, and leave it off |
| `dc2` has just joined, through a third server | Wait. `dc1` hears of it from the others within `replicate_seconds`, and the message goes away. If not, `dc1` cannot reach them |
| `dc1` was put back from a backup that is older than `dc2` | **`dc2` has everything since that backup, so keep `dc2`.** Stop `dc1`. On `dc2`: `bloodwood roles take all --seize`, then `bloodwood server remove dc1`. Then [join a new `dc1`](#add-a-server) with an empty folder |

## A server that starts alone

A server that holds roles and starts while it cannot reach any other does not act in them until it has
heard from one, because they may have been seized meanwhile. `roles take … --seize` tells it to go ahead.

## When it goes wrong

| What happens | Do this |
|---|---|
| `join` says that the certificate is not trusted | Copy `tls/ca.pem` again from the server you name |
| `join` refuses the name | `--server` needs the full name, as in the certificate |
| `repl` does not say `in step`, or the console says **OUT OF TOUCH** | It gives the reason, see [above](#how-far-behind-a-server-is). Both have to reach each other's LDAPS port |
| `join` says `has sent nothing for a minute` | The line was broken while the directory was copied. The first server knows the new one already, so remove that there, `bloodwood server remove dc2`, and then run the same `join` again. Joining may take minutes over a slow line, as long as something arrives |
| `join` says `There is already a server called …` | An earlier try broke off: remove it as above. Or there really is one, then take another name |
| The others connect to the wrong address | Set `replication_address`, if something forwards the port |
| `repl` says that it waits for something | [A snapshot or backup was put back](#a-snapshot-was-put-back) |
| `repl` says that a server was away for too long | [Remove it and join a new one](#a-server-that-was-away) |
| Clients are slow since a server was lost | It is still in DNS. [Remove it](#a-server-that-is-gone-for-good) |
| `repl` says `it has no account of this server` | Did you remove that server? Then [switch it off](#one-of-the-old-servers-comes-back). If not, **leave it on** and look [here](#a-server-says-that-it-has-no-account-of-another) |
| The clocks differ | Set them right. Kerberos refuses clients that are off, and the later of two changes wins by the clock |

**Limits:** all servers belong to one domain. There are no read-only ones, no child domains, no
schedules, and sites do not change who pulls from whom: every server pulls from every other.

**Roadmap:** [topology](../roadmap/topology.md).
