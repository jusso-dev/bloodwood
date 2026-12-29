# Group Policy

A Group Policy object (GPO) is a set of settings for computers and users. It does nothing until it is
**linked** to a site, the domain or a unit. Members read the links from the directory and the settings
from the SYSVOL share.

Bloodwood keeps the policies, their links and their files, and protects them. It does not edit what is
**in** a policy: use Microsoft's Group Policy Management console from a member, or `samba-tool gpo`.

**Who may:** Domain Admins and Administrators. The group Group Policy Creator
Owners has no power here yet. The job "Link Group Policy" on the [Access page](permissions.md) lets
somebody link, enforce and block in a unit **and in every unit below it**.

## Links in the console

Select the domain or a unit in the tree, press **Domain properties** or **Folder properties** above the
list, and turn to the **Group Policy** page.

![The Group Policy page of the unit People: two policies linked there, and below them the four that reach it, with the winner first](../assets/console/policy-links.png)

- **Linked here** has the links of this folder. The first wins over the ones under it.
- **What reaches this folder** has everything that arrives, also from above, in the order in which it wins,
  and where each policy is linked.

| To do this | Press |
|---|---|
| Link a policy | **Link a policy…**, choose one or more, **Link**. They come in at the bottom, so they lose against what is there |
| Change who wins | **Up** or **Down** |
| Make a policy count whatever is set below | **Enforce** |
| Take a link out of use and keep it | **Switch off**. It asks first |
| Remove a link | **Unlink**. It asks first, and the policy itself stays |
| Keep out what is linked above | Tick **Keep out policies from the folders above**. It asks first, and names what goes and what stays |

What is kept out is still listed, with a cross and the folder that keeps it out:

![The unit Operations keeps out policies from above: three are crossed out, and the enforced one still comes first](../assets/console/policies-kept-out.png)

If somebody else changed the links since you opened the page, nothing is overwritten. The page shows the new
list, and you can try again.

| In Group Policy Management | Here |
|---|---|
| **Linked Group Policy Objects** tab, "Link Order" | **Linked here**, in the same order |
| **Group Policy Inheritance** tab | **What reaches this folder**. It also lists what is blocked |
| Right-click, **Link an Existing GPO** | **Link a policy…** |
| The arrows beside the list | **Up**, **Down** |
| Right-click a link, **Enforced**, **Link Enabled** | **Enforce**, **Switch off** |
| Right-click a unit, **Block Inheritance** | **Keep out policies from the folders above** |
| **Create a GPO in this domain**, **Edit**, **Delete** | Not here. `bloodwood gpo add` and `delete`, and Microsoft's or Samba's tools for what is in it |
| Scope tab: security filtering, WMI filters | Not here |
| Sites | Not here. `bloodwood gpo link` takes the name of a site |

## The same with commands

```sh
B=DC=corp,DC=example,DC=test
bloodwood ou add People
bloodwood ou add Sales --in "OU=People,$B"
bloodwood gpo add 'Desk rules'
ID=$(bloodwood gpo list | awk -F '\t' '$2 == "Desk rules" {print $1}')
bloodwood gpo link "$ID" "OU=People,$B"
bloodwood gpo links
bloodwood gpo block "OU=Sales,OU=People,$B" on
bloodwood gpo link "$ID" "OU=People,$B" --enforced
bloodwood gpo link "$ID" "OU=People,$B" --off
bloodwood gpo links | grep "$ID.*enforced  disabled"
bloodwood gpo link "$ID" "$B" --order 1
bloodwood gpo links | grep "1  CN=$ID"
bloodwood gpo block "OU=Sales,OU=People,$B" off
bloodwood gpo unlink "$ID" "OU=People,$B"
bloodwood gpo unlink "$ID" "$B"
bloodwood gpo delete "$ID"
```

`gpo link` puts a new link last, so it loses against the ones that are there. On a link that exists it
changes only what you name:

| Option | What it does |
|---|---|
| `--order N` | Moves it. `1` wins, and a number beyond the end is the last |
| `--enforced`, `--not-enforced` | Starts or ends the enforcing |
| `--off`, `--on` | Switches the link off or on |

A new forest has two policies, as in Active Directory: Default Domain Policy, linked to the domain, and
Default Domain Controllers Policy, linked to that unit. They start empty.

`gpo delete` leaves links to the policy behind. Members skip a link that leads nowhere. Unlink first to
keep the list clean.

## Which policies reach an object, and in what order

A member collects the links on the way from the outside in, and applies them in that order:

1. its **site**
2. the **domain**
3. each **unit**, from the one nearest the domain to the one that it is in

When two policies set the same thing, the one applied **last wins**. So the nearest unit normally wins.

Two switches change that:

- **Block inheritance**, on a unit: policies from above do not come in.
- **Enforced**, on a link: the policy cannot be blocked, and it wins over everything below. If two
  enforced links disagree, the one **higher up** wins.

**Several links in one place** have an order. The one with order 1 wins. The console, `bloodwood gpo links`
and Microsoft's console all show that one first. The attribute behind it, `gPLink`, holds the list the other
way round, with the winner at the end. A test lets a real Samba member decide this.

**Example.** Desk rules is linked to the domain, and Sales rules to the unit Sales. Both set the screen
lock. A computer in Sales uses Sales rules, because that is applied last. If the link of Desk rules is
enforced, it wins instead.

After that, a policy only counts for those who may read it and have the right "Apply Group Policy"
(security filtering). By default that is everybody who has signed in.

## The files

`gpo add` also makes the policy's folder in SYSVOL. Its permissions are worked out from the policy
object every time, so the two always agree. With several servers, files are changed on the PDC emulator
and copied to the rest. See [Several servers](servers.md).

## When it goes wrong

| What happens | Look at |
|---|---|
| A policy does not arrive | `gpresult /r` on Windows, or `samba-gpupdate --rsop`. Then `bloodwood gpo links`: is it linked? Which units block is in `bloodwood search '(gPOptions=1)' gPOptions` |
| It arrives on some machines only | Which unit is each machine's account in? `bloodwood computer list`, then the console |
| A policy is there and has no effect | A later one sets the same thing |
| `There is no such policy` | `gpo link` takes the ID with its braces, in quotes, and not the name |
| A file cannot be changed on the second server | It is changed on the PDC emulator only |

**Limits:** the links of a site can be set with `gpo link`, and are not listed by `gpo links`. That
command shows blocking only for units that have a link themselves, while the console shows it on every
unit. WMI filters are not evaluated by the server.

**What changes on upgrade:** until 29 December 2026 `bloodwood gpo link` put a new link where it won over
the others, and `gpo links` listed the winner last. Linking again made that policy the winner,
switched it on and ended enforcing unless `--enforced` was given. Now it changes nothing by itself. A
script that relied on this needs `--order 1 --on`, with `--enforced` or `--not-enforced`. Links that exist keep their order. Look at `gpo links` once, and
move what is not where you want it.

**Tested with** `samba-tool gpo`, `samba-gpupdate`, and Windows Server 2025
([what was tried](../windows-test.md)).

**Roadmap:** [authorization and policy](../roadmap/authorization-policy.md).
