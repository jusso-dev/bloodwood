# Permissions and delegation

Every object in the directory has a list that says who may do what with it. This page is about reading
that list, handing a job to somebody without making them an administrator, and taking it back. You do it
in [the console](../console.md), on the **Access** page of any object.

**Who may:** to see the list, an account needs the right to read permissions, which everybody who has
signed in has by default. To change it, the right to change permissions: Domain Admins, Administrators,
Account Operators for users, groups and computers, the owner of the object, and whoever got "Full
control". The server checks each time. The console only
hides buttons that would be refused.

## Worked example: let the service desk reset passwords in one unit

The company has a unit **People** with everybody's accounts in it. The group **Service desk** should
reset forgotten passwords there, and nowhere else.

![Handing jobs over: the service desk is given password resets and unlocking for the folder People](../assets/console/give-access.png)

1. Sign in to the console as an administrator.
2. Select **People** in the tree, then press **Folder properties** above the list. If the window is too
   narrow to show that button, widen it or close the open object.
3. Open the **Access** page and press **Give access…**.
4. Tick **Reset passwords**. Tick **Unlock accounts** too, since the two belong together.
5. Type `service` under "Who gets it" and choose **Service desk**. Choose a group and not a person, so
   that the next colleague only has to join the group.
6. Press **Give access**.

The page now has a line for each job, under "Set here":

![The access page of People: the service desk may reset passwords and unlock accounts for the users in it](../assets/console/access.png)

**Check it.** Open somebody in People, such as Zara Ahmed. On their Access page the jobs stand under
"Inherited from People". Press **Check someone…** and choose Tom Okafor, who is in Service desk:

![Checking what one person can do to an account, with the group that each right comes through](../assets/console/check-access.png)

Tom can reset the password and unlock the account, through Service desk, and nothing more. For somebody
outside of People the same question says No.

**What Tom does now.** Tom signs in to the console with their own account, opens Zara and presses
**Reset password**. The buttons for things that Tom may not do are refused by the server if pressed. If
Tom was signed in while being added to the group, they have to sign in again.

**Take it back.** Open the Access page of People and press **Take away** beside the line. It asks first
and says what goes. Whoever could **create** objects owns the ones they made, and the owner can still
change the permissions of those. On Zara's page there is no such button, because the right is not set there.
**Open it** leads to the folder where it is.

## The jobs

On a folder a job counts for the objects of its kind in that folder and every folder below:

| Job | What it gives |
|---|---|
| Reset passwords | Set a new password, and make people change it at the next sign-in |
| Unlock accounts | After too many wrong passwords |
| Enable and disable accounts | And every other account option, because they are one attribute. That includes options that weaken the account |
| Change people's details | Contact details, job title, department, company and manager. Also certificates and Kerberos encryption types, because Active Directory puts them in the same set |
| Change who is in groups | The members of the groups there. Whoever controls a group controls all that it gives |
| Create, delete and manage users, groups or computers | Three jobs, each with full control over that kind of object |
| Link Group Policy | Choose which [policies](group-policy.md) apply here and below, and block those from above |
| Read everything | See every object and its details |
| Full control | Everything, and the right to give rights to others |

On a single user, group or computer the smaller jobs of its kind are offered, with "Read everything" and
"Full control".

## Read the page

| You see | It means |
|---|---|
| **Set here** | Entries of this object. They can be taken away here |
| **… that every user starts with** | Entries that each new object of the kind gets. Folded, because they are the same everywhere |
| **Inherited from X** | Passed down by a folder above. Change them there |
| **… from the whole domain** | Passed down by the domain itself. Folded as well |
| `NOT ALLOWED:` | The entry forbids something. A refusal set on the object beats what is allowed, and what is set on the object beats what comes from above |
| "This gives a lot to a great many people" | An entry for everybody that changes, deletes or controls. Look at it twice |
| "This is marked as a powerful account" | The server resets its permissions every hour, while it is in one of the groups that give power. See [powerful accounts](accounts.md#powerful-accounts) |
| "more entries are of a kind that this console cannot put in words" | Such as conditional ones. Changes made here leave them alone |
| "Unknown account S-1-5-…" | Usually a deleted account. The line can be taken away |

**Stop inheriting** cuts an object off from the folders above. What it had from them is copied. One
thing can change at once: if something was forbidden higher up and allowed nearer by, the refusal now
wins. The console says so before you agree. Later changes above no longer reach it. **Inherit again** joins it to them,
and keeps what is set on it.

In **Check someone** a question mark means that your own account may not read what the answer hangs on.

## When it goes wrong

| What happens | Why |
|---|---|
| "it was changed by someone else at the same time" | Another administrator changed the list since you opened it. Nothing was overwritten. The page shows the new list: look, and do it again |
| "They have that already, set right here." | Nothing to do |
| "Your account cannot read this object's change number" | Without it the console could overwrite somebody else's change, so it offers none. Ask for the right to read the object's properties |
| The desk cannot reset one person's password | That person is an administrator, or their object does not inherit. Its Access page says which |
| It works in Check someone, and not for the person | They have to sign in again after joining a group |
| The console says YOU LOSE THE RIGHT | After this change your own account could not undo it. Ask yourself who can |
| Somebody was locked out of an object | The owner can always change its permissions. That is usually Domain Admins, and the Access page names it. Ownership cannot be changed in the console |

## In Active Directory Users and Computers

| There | Here |
|---|---|
| Right-click a folder, **Delegate Control…** | Access page, **Give access…** |
| **View**, **Advanced Features**, then **Properties**, **Security** | Access page. It is always there |
| **Advanced**, the list of entries with "Inherited from" | The same page. Entries that belong to one job are one line |
| **Advanced**, **Effective Access** | **Check someone…** |
| **Disable inheritance**, "Convert into explicit permissions" | **Stop inheriting**. The other choice, to remove them, is not offered |
| Adding a Deny entry, editing one right, changing the owner, Auditing | Not here yet. `dsacls` or `samba-tool dsacl` can do the first two |

The jobs write the same entries as Microsoft's wizard does for the same tasks where there is one, so
either program can read what the other set.

## What changes on upgrade

Nothing is rewritten. The console works with a server from before this feature too. Such a server does
not know the condition that protects two administrators from each other
([RFC 4528](https://www.rfc-editor.org/rfc/rfc4528)), so there the last one to press the button wins.

**Roadmap:** [ADM-580 to ADM-611](../roadmap/administration.md),
[NEW-038](../roadmap/modern.md).
