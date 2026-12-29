# Password policies

A policy says how long a password must be, how often it changes, and when wrong guesses lock an
account. There are two kinds:

- **The domain's policy** covers every account.
- **A fine-grained policy** (a password settings object, PSO) covers the users and groups that you name,
  and replaces the domain's policy for them **as a whole**. Nothing is mixed.

**Who may:** Domain Admins and Administrators. The commands act as the administrator.

## The domain's policy

```sh
bloodwood policy show
bloodwood policy set min-length=16 max-age=none
```

| Setting | Default | What it does |
|---|---|---|
| `min-length` | 14 | The fewest characters |
| `complexity` | on | Three of: capitals, small letters, digits, signs, other letters. The account name and longer parts of the display name may not be in it |
| `history` | 24 | How many old passwords cannot be used again |
| `max-age` | 365 days | After this the password has to be changed. `none` for never |
| `min-age` | 1 day | How long a user waits before changing it again |
| `lockout-threshold` | 10 | Wrong passwords that lock an account. `0` for never. The built-in Administrator is never locked, so that a lab cannot lose its only way in: give it a long password |
| `lockout-window` | 15 minutes | Wrong passwords further apart than this are not counted together |
| `lockout-duration` | 15 minutes | How long the lock lasts. `none`: until an administrator unlocks the account |
| `machine-quota` | 0 | Computers that an ordinary user may add. Not a password rule, but it is kept in the same place |

A user who changes their own password has to follow every rule. When an administrator **resets** it,
only length and complexity count. Computers follow length and history. A new
password that a computer sends over its Netlogon channel is taken as it is, because computers make up long
random ones.

A new policy does not look at old passwords. It counts from the next change, except for the ages and
the lockout, which count at once.

**In Active Directory** these come from the Default Domain Policy. Here the directory's own values
count, and `policy set` and Microsoft's Active Directory tools change those. A password setting that is edited in a
Group Policy object is stored in its files, but the server does not take it over into the directory.

## A stricter policy for some people

```sh
bloodwood group add Payroll
echo 'Broad-River-Stone-27' | bloodwood user add ann --name 'Ann Lee'
bloodwood group add-member Payroll ann
bloodwood pso add Strict --precedence 5 --min-length 20 --max-age 90
bloodwood pso apply Strict Payroll
bloodwood pso list
bloodwood user show ann
```

The last command names the policy that counts for Ann:

```text
  password policy  CN=Strict,CN=Password Settings Container,CN=System,DC=corp,DC=example,DC=test
```

It says `domain` when no fine-grained policy reaches the account.

`pso add` takes the domain settings above as options, without `machine-quota`, and these defaults:
`precedence` 10, `min-length` 14, `history` 24, `complexity` on, `max-age` none, `min-age` 1 day, and
lockout after 10 for 15 minutes. `pso unapply NAME WHO` and `pso delete NAME` take it back. To change
one that exists, make the new one first, apply it to everybody whom `pso list` shows for the old one, and
delete the old one last. Nobody is left without it that way. Do not type an age into the attribute by hand: it is a
negative count of 100-nanosecond units, and a plain `90` there means "never".

## Which policy applies, and why

The server decides in this order, for each user:

1. **Policies applied to the user directly.** If there are any, groups are not looked at.
2. **Policies applied to a global group** that the user is in, also through another group.
3. **The domain's policy**, if there was neither.

If one step finds several, the one with the **lowest precedence** number wins. If two have the same
number, the one with the lower GUID wins, which is as good as chance, so give each its own number.

What does not count:

- A policy on a **domain local or universal** group. Only global groups count, as in Active Directory.
- A policy on a **unit**. Make a group with the same people in it.
- A policy for a **computer**. Computers always follow the domain.

**Example.** Ann is in Payroll, which has Strict (precedence 5). She is also in Staff, which has Relaxed
(precedence 20). Strict wins, because 5 is lower. Then somebody applies Relaxed to Ann herself. Now
Relaxed wins, whatever its number, because it is on the user.

```sh
bloodwood group add Staff
bloodwood group add-member Staff ann
bloodwood pso add Relaxed --precedence 20 --min-length 8
bloodwood pso apply Relaxed Staff
bloodwood user show ann | grep 'password policy  CN=Strict'
bloodwood pso apply Relaxed ann
bloodwood user show ann | grep 'password policy  CN=Relaxed'
```

## When it goes wrong

| What happens | Why |
|---|---|
| `it is too short`, although the domain allows it | A fine-grained policy applies. `bloodwood user show NAME` names it |
| `it was changed too recently` | `min-age`. An administrator can reset it instead |
| `it was used before` | `history` |
| `it needs three kinds of character and must not contain the account name` | `complexity` |
| An account locks again and again | Something still uses the old password: a phone, a service, a mapped drive. `user show` counts the wrong ones |

**Limits:** there is no list of banned words, and no check against leaked passwords. The console shows
the domain's rules under its password boxes, and does not edit policies yet.

**Roadmap:** [authorization and policy](../roadmap/authorization-policy.md), and
[what is planned beyond Active Directory](../roadmap/modern.md).
