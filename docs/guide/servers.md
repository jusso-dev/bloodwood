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

`repl` lists each server it pulls from, and says `in step` when nothing is missing. Ann appears on the
first server within `replicate_seconds` (15).

## What travels, and when

| What | How fast |
|---|---|
| Password changes, lockouts, disabled accounts | At once |
| Everything else in the directory | Every `replicate_seconds` |
| Group Policy files (SYSVOL) | From the PDC emulator to the others, at the same pace |

When two people change the same attribute on two servers before those have spoken, one value wins
everywhere: the one that was changed more times, and if that is equal, the later one. Two objects
with one name are both kept, and one gets `CNF:` in its name. An object whose folder was deleted
meanwhile goes to `CN=LostAndFound`.

## Operations master roles

Five jobs can only be done by one server at a time:

| Role | What it does |
|---|---|
| `schema` | Changes to the schema |
| `naming` | The list of domains and partitions |
| `pdc` | The last word on passwords, and the master copy of the Group Policy files |
| `rid` | Hands out numbers for new accounts |
| `infrastructure` | Has no work in a forest of one domain |

```sh
bloodwood roles --home "$FIRST"
bloodwood roles take pdc --home second
bloodwood roles take all --home "$FIRST"
```

`roles take` moves a role **to** the server that the command runs on. The holder gives it up first, so
two servers never act in one role.

## A server that is gone for good

1. On a server that is left, take its roles by force:
   `bloodwood roles take all --seize`. This is refused while the holder still answers.
2. Remove it from the directory, so that nobody waits for it:
   `ldapdelete -r "CN=DC2,CN=Servers,CN=Default-First-Site-Name,CN=Sites,CN=Configuration,DC=corp,DC=example,DC=test"`,
   signed in as an administrator.
3. Switch its account off, because it may still read every secret: `bloodwood user disable 'DC2$'`.
4. **Never start it again.** It may still think that it holds the roles. Join a fresh one instead.

A server that holds roles and starts while it cannot reach any other does not act in them until it has
heard from one, because they may have been seized meanwhile. `roles take … --seize` tells it to go ahead.

## When it goes wrong

| What happens | Do this |
|---|---|
| `join` says that the certificate is not trusted | Copy `tls/ca.pem` again from the server you name |
| `join` refuses the name | `--server` needs the full name, as in the certificate |
| `repl` does not say `in step` | It gives the reason. Both have to reach each other's LDAPS port |
| The others connect to the wrong address | Set `replication_address`, if something forwards the port |
| The clocks differ | Set them right. Kerberos refuses clients that are off, and the later of two changes wins by the clock |

**Limits:** all servers belong to one domain. There are no read-only ones, no child domains, no
schedules, and sites do not change who pulls from whom: every server pulls from every other.

**Roadmap:** [topology](../roadmap/topology.md).
