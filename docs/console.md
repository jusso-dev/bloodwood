# The administration console

Bloodwood Console is a desktop program that does what an administrator uses Active Directory Users and
Computers for: find people, groups and computers, change them, and do the daily jobs. It is an
ordinary LDAP client. It signs in over TLS, checks the server's certificate, and the server decides
what the account may do.

> [!WARNING]
> Like the server, it is **for labs only**. It has not been audited.

![The console showing the Engineering folder of a made-up company, with one person's properties open beside the list](assets/console/user-properties.png)

## What it is written in

The console is written in Blood. It draws its window with Blood's `ui` package, which brings its own
host code, none of it written for Bloodwood:

| System | What `ui` compiles in |
|---|---|
| macOS | Objective-C and C over AppKit, Metal and Core Text |
| Linux | C over Wayland or X11, Vulkan (through `wgpu-native`), HarfBuzz and FreeType |
| Windows | C over Win32, Direct3D 12 and DirectWrite (experimental in Blood) |

There is no web page, JavaScript, Electron, Swift or C# in it.

It is in two parts. `pkg/admin` holds everything it knows and does, as bytes in and bytes out, with
no access to files or the network. `console/` draws it and owns the socket.

## Build

```sh
blood build console.main -o build/bloodwood-console
```

macOS needs the Xcode Command Line Tools 16.3 or newer. On Linux, `ui` asks for Clang 19 or newer,
`wgpu-native` and the development packages [its guide](https://github.com/anomalyco/blood/tree/main/pkg/ui)
lists.

**What has been tried.** The program has been built and tested on macOS on Apple silicon. Its frames
were drawn there by the same renderer into memory, and it was driven with the clicks and key presses
that a window would hand it. **It has not yet been used in a real window by a person**, so window
behaviour such as closing, resizing, pasting and input methods is untried. It has not been run on
Linux or Windows.

## Try it

`tests/console/lab.sh` makes a lab server with a made-up company in it, on loopback and high ports:

```sh
blood build bloodwood.main -o build/bloodwood
tests/console/lab.sh start /tmp/console-lab
```

It prints the command that opens the console against it, and the lab password.

## Signing in

| Box | What goes in it |
|---|---|
| Server name | The name in the server's certificate, such as `dc1.corp.example.test` |
| Port | The LDAPS port, 636 unless the server uses another |
| IP address | Only when DNS does not know the name |
| Certificate authority file | The server's `tls/ca.pem`, copied by a way you trust |
| Account | `ann@corp.example.test`, `CORP\ann` or a distinguished name |
| Password | Typed into the window every time. It is never stored or logged |

The options `--host`, `--port`, `--address`, `--ca`, `--user` and `--dark` fill in the form. There is
no option for a password.

### With a Kerberos ticket

If you have a ticket already, you need not type your password into the console at all.

![The sign-in form for a ticket: a ticket file and the Kerberos port stand in place of the account and the password](assets/console/sign-in-ticket.png)

1. Get a ticket into a file, with MIT Kerberos:

   ```sh
   kinit -c FILE:$HOME/tickets morgan.reid
   ```

2. Tick **Use a Kerberos ticket and no password**, and type the full path of that file. The box knows
   neither `$HOME` nor `~`.
3. Press **Sign in**.

| Box or option | Default | What goes in it |
|---|---|---|
| Ticket file, `--ticket FILE` | What `KRB5CCNAME` names, if that is a file | The file that `kinit -c FILE:…` wrote |
| Kerberos port, `--kdc-port` | 88 | The server's `kerberos_port`. A lab on high ports has 10088, plus its offset |

The console asks the KDC for a ticket to the directory, unless the file holds one. It keeps that ticket
for this sign-in only and writes nothing back. Checking the certificate stays, so the authority's file is
still needed. On top of it the server has to prove with Kerberos that the ticket is for it.

The two proofs are not tied to each other, because Blood's TLS does not tell a program which certificate it
checked. Somebody who holds a certificate for the server's name from the authority that you named could pass
the ticket's proof on to the real server and use it once. With a password the same person would get the
password itself.
 The session has
the rights of the ticket's owner, and it stays open when the ticket ends.

Whoever can read a ticket file can act as its owner until the tickets end, so keep it to yourself, and
remove it with `kdestroy -c FILE:$HOME/tickets`.

**On macOS** the `kinit` that comes with the system keeps tickets in memory, where this console cannot read
them. Use the one from MIT Kerberos with `-c FILE:…`. Other kinds of cache (`API:`, `KCM:`, `KEYRING:`, `DIR:`)
cannot be read either.

Nothing is sent until the server has shown a certificate that the authority you named signed, for the
name you typed. The top bar always says which domain, server and account you are using.

## If you know Active Directory Users and Computers

The same directory, the same attributes, and one window instead of a stack of them. An object opens
beside the list, on pages where the property sheet has tabs. This is where each job went.

**Find and look**

| Job | In Microsoft's console | Here | Different or missing |
|---|---|---|---|
| Find somebody | **Action**, **Find** | ⌘K, type part of a name, account or e-mail address, Enter | No search by other attributes, and no saved queries |
| Browse | The tree | The tree on the left. Folders in the list open with a click | Folders that the system uses are hidden until you tick **Show system folders** |
| See what is hidden | **View**, **Advanced Features** | The same tick, and the Access and Attributes pages, which are always there | |
| Open an object | Double-click | Click, or Enter | One object at a time |
| Open a folder's own properties | Right-click, **Properties** | **Folder properties**, above the list. For the domain **Domain properties** | |

**Users**

| Job | In Microsoft's console | Here | Different or missing |
|---|---|---|---|
| New user | Right-click a folder, **New**, **User** | **New user** or ⌘N. It goes in the folder on screen | One form, not three steps. The domain's password rules stand under the boxes. The account name is made from the person's, without accents, and you can change it. No copying of a user |
| Name, telephone, office, e-mail | **General** tab | **General** page | Mobile is here too, not on a Telephones tab |
| Address, job title, manager | **Address** and **Organization** tabs | **Organisation** page | Direct reports are on the Attributes page |
| Sign-in name, expiry, options | **Account** tab | **Account** page | No logon hours or "Log On To". The server follows logon hours that another program set. A date is typed, like `2027-03-31` |
| Reset a password | Right-click, **Reset Password** | **Reset password** | It can unlock at the same time, if you may unlock. If not, it says that the account stays locked |
| Unlock | **Account** tab, tick **Unlock account** | **Unlock**, on the object or above the list | The list shows who is locked out |
| Enable, disable | Right-click | **Enable**, **Disable** | When [somebody leaves](guide/accounts.md#somebody-leaves), the end of the **Account** page shows where they are still signed in |
| Profile, home folder, sessions, dial-in | **Profile**, **Sessions**, **Dial-in** and other tabs | Attributes page | No pages of their own |

**Groups, computers and folders**

| Job | In Microsoft's console | Here | Different or missing |
|---|---|---|---|
| New group | **New**, **Group** | **New group** or ⌘G | |
| Members | **Members** tab | **Members** page | It also shows who is in through another group, at every depth |
| Member of | **Member Of** tab | **Member of** page | The same. The primary group cannot be changed here |
| Add several to a group | Select, right-click, **Add to a group** | Tick rows, **Add to group** | |
| Turn a group into another kind | **General** tab | Attributes page, `groupType` | No buttons for scope and type once it exists |
| New computer | **New**, **Computer** | Not here: `bloodwood computer add` or [joining](guide/clients.md) makes it | Contacts, printers and shared folders cannot be made here either |
| New unit | **New**, **Organizational Unit** | **New OU** or ⇧⌘N | No tick against accidental deletion. The console counts what is inside and asks |
| Move | Drag, or right-click, **Move** | **Move** | No drag and drop |
| Rename | F2 | F2 or **Rename** | For a person the form has first, last and full name, and what they sign in with. See [a new name](#somebody-has-a-new-name) |
| Delete | Delete | ⌘⌫ or **Delete** | Before a folder is deleted you see how much is in it |
| Restore something deleted | Not there (Administrative Center) | **Recycle bin**, at the foot of the tree | A folder comes back [with what was in it](guide/accounts.md#a-folder-that-was-deleted-by-mistake). Turn the [recycle bin](guide/accounts.md#the-recycle-bin) on first. Without it an object comes back without its groups and password |

**Rights and everything else**

| Job | In Microsoft's console | Here | Different or missing |
|---|---|---|---|
| Hand over a job | Right-click a folder, **Delegate Control** | Access page, **Give access…** | [Worked example](guide/permissions.md#worked-example-let-the-service-desk-reset-passwords-in-one-unit) |
| See who has access | **Security** tab, **Advanced** | Access page, in words | No editor for single entries, no Deny, no owner, no auditing |
| Effective access | **Advanced**, **Effective Access** | **Check someone…** | |
| Any attribute | **Attribute Editor** tab | Attributes page, **Edit** beside it. For one with no value, type its name in the filter | Binary ones are shown and not edited |
| Another domain controller | **Change Domain Controller** | Sign out, and sign in to that server | |
| Sign in as the user of this computer | Always | [With a Kerberos ticket](#with-a-kerberos-ticket) from a file | Not by itself: the ticket has to be in a file |
| Move roles, also that of the [shared address](guide/sign-in-address.md) of web applications | Right-click the domain, **Operations Masters** | The one of the shared address: **Web applications**, **Shared address…**. The others not here: [`bloodwood roles`](guide/servers.md) | The functional level is fixed at 2016 |
| Group Policy links | Group Policy Management | [**Group Policy** page](guide/group-policy.md#links-in-the-console) of the domain or a unit | Links only: no making or editing of policies, no sites, no filters |
| Password policies, the domain's and fine-grained | Administrative Center, and the Default Domain Policy | [**Password policies**](guide/passwords.md#in-the-console), at the foot of the tree | |
| See how replication goes, and which roles a server has | Sites and Services, `repadmin` | [**Servers**](guide/servers.md#how-far-behind-a-server-is), at the foot of the tree. It also says there when one is out of touch | For administrators. Adding and removing servers is done with `bloodwood join` and `bloodwood server remove` |
| Web applications | AD FS Management, **Application Groups** | [**Web applications**](guide/web-applications.md#add-an-application), at the foot of the tree | OpenID Connect only |
| Who is signed in to a web application, and where a person is | Not there | The application's page, and the end of the **Account** page | For administrators. What one server knows |
| Which policy counts for somebody | Administrative Center, **View resultant password settings** | The end of the **Account** page, with the reasons | |

**Several at once.** Tick rows with Space, ⌘-click, ⇧-click or ⌘A, then use the buttons above the
list. While anything is ticked, only ticked rows are acted on.

**Saving.** Boxes that you changed are marked. **Save** or ⌘S sends them together, and nothing is sent
before. **Discard** puts them back.

### Somebody has a new name

![The form for a new name: first, last and full name, the account name and the sign-in name](assets/console/new-name.png)

Open the person and press F2 or **Rename**. Change the last name: the full name follows, and with the tick the display
name too. If they are to sign in with the new name, change **Account name** as well. **Sign-in name** goes along with it.
**Rename** sends it all.

- What people sign in with only changes if you change it. Their password stays, and so do their groups and rights.
- The e-mail address stays. Change it on the **General** page when the mailbox has its new address.
- If the new account name is taken, nothing is changed and the form says so. If only the full name is taken in that
  folder, the other names are changed already, and the form stays. Choose another full name and send it again.
- The full name only follows if the old first or last name is in it as a word. Otherwise change it yourself.

**Who may do what** is decided by the server, for the account that you signed in with. What it may not
change is shown as text and not as a box.

## What it does to protect you

Before anything is deleted, disabled or removed, the console lists what is affected and waits. The
keyboard starts on Cancel. For a folder it first counts what is inside.

**Two people at once.** A save removes the value that was read and adds the new one in one request. If
someone else changed it meanwhile, nothing is changed, the form shows their value beside yours, and
saving again is your choice. Adding values to an attribute that holds several keeps what others added.

**Permissions** are always replaced as a whole list, so the console sends the condition that nobody
has changed the object since it was read (RFC 4528), and the server refuses the change otherwise. An
older server does not know that condition, and there the last one to save wins. It also holds on one
server only: two people who change the same object on two servers before those have spoken follow
the [rules for conflicts](guide/servers.md#what-travels-and-when). Cutting a folder off from those
above copies their entries, so those folders are checked as well, one by one, right before. That
check is not in the same instant as the change: someone who edits a folder above within those few
milliseconds is not noticed. The console warns before a change that would take away your own right
to undo it, marks rights that give a lot to everyone, and says when an account is one of the
powerful ones whose permissions the server resets by itself.

**A lost connection.** The window stays as it was and asks you to sign in again, with the password or the
ticket. Typed forms and
edits are kept. A change that was on its way is reported as "may or may not have happened". With several
objects it also says how many were done before that, and what was refused. Sign in again, and the list shows which.

**Unsaved edits.** Anything that would take them off the screen asks first. A form with typing in it
stays until it is sent or cancelled.

**Text from the directory** is shown as plain text. Characters that reorder or hide text are written
out, such as `⟨U+202E⟩`, and a box whose value holds one does not show it raw.

[Permissions and delegation](guide/permissions.md) explains the Access page, with pictures.

![Members of a group, with the groups inside it and their members indented under each](assets/console/group-members.png)

![The same console in dark mode, showing a locked-out account with an Unlock button](assets/console/dark-mode.png)

## Keyboard

| Keys | Do |
|---|---|
| ⌘K | Search the whole directory |
| ↑ ↓, Page Up, Page Down, Home, End | Move through the list |
| Enter, Space | Open the row; tick it |
| Tab, then Enter or Space | Reach and press any control |
| ⌘1 to ⌘6 | Pages of the open object |
| ⌘N, ⌘G, ⇧⌘N | New user, group, organisational unit |
| ⌘S, F2, ⌘⌫ | Save, rename, delete |
| ⌘A, ⌘R, ⌘D, ⌘/ | Tick all, read again, light or dark, list these. In a box ⌘A chooses the text |
| Esc | Close what is open. A form with typing in it asks for Esc twice |

## When it goes wrong

| It says | Do this |
|---|---|
| "The server did not prove that it is …, so nothing was sent." | Either the name is not the one in the certificate, such as `dc1.corp.example.test`, or the file is not the `tls/ca.pem` of this very server. Correct it. There is no button to go on without. If only DNS is the trouble, put the address in **IP address** |
| "There is no address for …" | Type the address in **IP address** |
| "The name or password is wrong." | Also said for an account that does not exist. Too many tries lock the account, ten unless the [policy](guide/passwords.md) says otherwise |
| "Cannot read the ticket file …" or "… is not a ticket file." | Get one with `kinit -c FILE:…` and name that file |
| "There is no ticket in … that is still good." | It has ended. Run `kinit` again |
| "Cannot reach Kerberos at …" | The Kerberos port is wrong. It is `kerberos_port` in the server's settings |
| "The KDC knows no such server." | Type the server's name as it is in the domain, such as `dc1.corp.example.test` |
| "The clocks of this computer and the server differ too much." | Set them right. Five minutes are allowed |
| "The server did not prove with Kerberos that it is the one the ticket is for …" | It could not open the ticket. Something else answers there with a certificate that you trust, or the server's own password in the domain is not the one it has. Find out which before you try again |
| "This account is locked out." or "… disabled." | Another administrator can change that |
| "The password must be changed before this account can sign in." | Change it with `kpasswd` or on a member first. The console cannot do it at sign-in |
| "your account does not have the right to do this" | Ask for the job on the [Access page](guide/permissions.md) |
| "Copy the secret first, then press Done." | A new secret is on the screen, and nobody can show it again. Copy it, and press **Done** |
| "You have not copied it. Press Done again …" | The page with a new secret is about to close. Copy it first, unless you have written it down |
| "This server is older than the console, and would go on signing people in." | Only a newer server knows applications that are switched off. [Upgrade](guide/setup.md#upgrade) it first |
| "The clipboard did not take it." | Type it from the screen |
| "it was changed by someone else at the same time" | Nothing was changed. Look at the new value, and save again if yours should stand |
| "The server stopped answering." | Sign in again. Typed forms are still there |

## What changes on upgrade

The console keeps nothing on disk: no settings, no list of servers, no password. Replace the program,
and that is all. It works with an older server, and leaves out what that one does not offer.

## Tests

```sh
blood test pkg/admin console          # the logic against the real server code, and the window headless
blood build console.e2e.main -o build/bloodwood-e2e
tests/console/e2e.sh                  # a day of helpdesk jobs against a lab server, over TLS
tests/console/e2e.sh many             # the same window over 10,000 objects
```

The end-to-end run also tries a certificate from another authority, a wrong server name, a cut
connection, an answer that never arrives, a name with a hidden character and an account with few
rights. On an Apple M-series machine, a folder of 10,000 objects loaded and drew in under a second.

The pictures are made by `console.shots.main` (except for those with people signed in to web applications or with two servers, which come from a trial with real ones), which runs the console against that lab and saves what
it drew, without opening a window.

## Known limits

- Not yet used in a real window (see above).
- It signs in over LDAPS only, with a password or a ticket from a file: no StartTLS, no smart cards, no
  tickets kept in memory, and no tickets of another domain.
- Connecting holds the window for as long as it takes: at most about 15 seconds, and about 30 with a ticket.
- A password cannot be shown or generated. The secret of a web application is made here. The console forgets it when you press
  **Done**, but does not wipe it from memory. **Copy** puts it on the clipboard, where other programs can read it. The console wipes the passwords and ticket keys that it holds,
  but copies made while a request is encoded, or while a ticket is in use, are not all wiped.
- A folder is read in full and sorted in the program, up to 100,000 objects. A search shows the first
  500 matches.
- The columns are fixed, and there is no drag and drop.
- What the tables above call missing.
- Binary attributes are shown and cannot be edited. Attributes that hold passwords or keys cannot be
  edited there either.

## A Windows build

The console's own code uses only Blood's portable file, network and name lookup calls. A Windows build
would need Clang 16 or newer, `lld-link`, the MSVC build tools and the Windows SDK, and Blood's Windows
support and the Windows half of `ui` are both experimental. It has not been built or run, so treat it
as not working.
