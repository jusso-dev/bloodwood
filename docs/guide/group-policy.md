# Group Policy

A Group Policy object (GPO) is a set of settings for computers and users. It does nothing until it is
**linked** to a site, the domain or a unit. Members read the links from the directory and the settings
from the SYSVOL share.

Bloodwood keeps the policies, their links and their files, and protects them. It does not edit what is
**in** a policy: use Microsoft's Group Policy Management console from a member, or `samba-tool gpo`.

**Who may:** Domain Admins and Administrators. The group Group Policy Creator
Owners has no power here yet. The job "Link Group Policy" on the [Access page](permissions.md) lets somebody
choose the links of one unit.

## Create, link, unlink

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
bloodwood gpo block "OU=Sales,OU=People,$B" off
bloodwood gpo unlink "$ID" "OU=People,$B"
bloodwood gpo delete "$ID"
```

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

**Several links in one place.** `bloodwood gpo links` lists them in the order that they are stored and
applied, so the **last line wins**. Microsoft's console shows the same list the other way round, with
"link order 1" at the top as the winner. A new link is added at the end, so it wins until you add
another. To change the order, unlink and link again.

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

**Limits:** the links of a site can be set with `gpo link`, and are not listed by `gpo links`. It shows blocking only for units that have a link themselves. WMI
filters are not evaluated by the server. The console does not show or edit links yet.

**Tested with** `samba-tool gpo`, `samba-gpupdate`, and Windows Server 2025
([what was tried](../windows-test.md)).

**Roadmap:** [authorization and policy](../roadmap/authorization-policy.md).
