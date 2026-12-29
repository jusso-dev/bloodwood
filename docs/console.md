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

Nothing is sent until the server has shown a certificate that the authority you named signed, for the
name you typed. The top bar always says which domain, server and account you are using.

## The jobs

| Job | How |
|---|---|
| Find someone | ⌘K, type part of a name, account name or e-mail address, Enter |
| Browse | The tree on the left. Folders in the list open with a click |
| Look at an object | Click its row. It opens beside the list, on pages for general details, account, organisation, groups and all attributes |
| New user, group or unit | The buttons above the list, or ⌘N, ⌘G, ⇧⌘N. A new object goes in the folder on screen |
| Edit | Type in the box, then Save (⌘S). Several fields are saved together |
| Reset a password | Reset password. The domain's rules are shown under the boxes |
| Unlock, enable, disable | The buttons on the object, or above the list for ticked rows |
| Group membership | Members and Member of show what is nested in what, at every depth. Add members, Add to groups or Remove |
| Move, rename, delete | The buttons on the object. F2 renames, ⌘⌫ deletes |
| Several at once | Tick rows (Space, ⌘-click, ⇧-click or ⌘A), then use the buttons above the list. While anything is ticked, only ticked rows are acted on |
| Restore | Recycle bin, at the foot of the tree. Restore acts on ticked rows, or the highlighted one |
| See who has access | Access page. Each line says who, what they may do, and where; what a folder above passes down is listed under that folder |
| Hand over a job | Access page of a folder, then Give access: tick jobs such as "Reset passwords", choose a group. It counts in that folder and below |
| Take access away | Take away, beside what is set on the object itself. What is inherited is changed on the folder it comes from |
| Check one person | Access page, Check someone: what they can do to this object, and through which group. A question mark means that your own account may not read what the answer hangs on |
| Any attribute | Attributes page, then Edit beside it. To set one that has no value, type its name in the filter |

Before anything is deleted, disabled or removed, the console lists what is affected and waits. The
keyboard starts on Cancel. For a folder it first counts what is inside.

**Two people at once.** A save removes the value that was read and adds the new one in one request. If
someone else changed it meanwhile, nothing is changed, the form shows their value beside yours, and
saving again is your choice. Adding values to an attribute that holds several keeps what others added.

**Permissions** are always replaced as a whole list, so the console sends the condition that nobody
has changed the object since it was read (RFC 4528), and the server refuses the change otherwise.
Cutting a folder off from those above copies their entries, so those folders are checked as well,
one by one, right before. That check is not in the same instant as the change: someone who edits a
folder above within those few milliseconds is not noticed. The console warns before a change that
would take away your own right to undo it, marks rights that give a lot to everyone, and says when
an account is one of the powerful ones whose permissions the server resets by itself.

**A lost connection.** The window stays as it was and asks for the password again. Typed forms and
edits are kept. A change that was on its way is reported as "may or may not have happened".

**Unsaved edits.** Anything that would take them off the screen asks first. A form with typing in it
stays until it is sent or cancelled.

**Text from the directory** is shown as plain text. Characters that reorder or hide text are written
out, such as `⟨U+202E⟩`, and a box whose value holds one does not show it raw.

![The access page of a folder: the service desk may reset passwords and unlock accounts for the users in it](assets/console/access.png)

![Checking what one person can do to an account, with the group that each right comes through](assets/console/check-access.png)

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
| ⌘A, ⌘R, ⌘D, ⌘/ | Tick all, read again, light or dark, list these |
| Esc | Close what is open. A form with typing in it asks for Esc twice |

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

The pictures are made by `console.shots.main`, which runs the console against that lab and saves what
it drew, without opening a window.

## Known limits

- Not yet used in a real window (see above).
- It signs in over LDAPS with a name and password only: no Kerberos, no StartTLS, no certificates.
- Connecting holds the window for as long as it takes, at most about 15 seconds.
- A password cannot be shown or generated. The console wipes what it holds, but copies made while a
  request is encoded are not all wiped.
- A folder is read in full and sorted in the program, up to 100,000 objects. A search shows the first
  500 matches.
- The columns are fixed, and there is no drag and drop.
- Permissions are given as whole jobs. There is no editor for single entries, and forbidding something
  is shown but not offered. Auditing entries and ownership cannot be changed.
- Password policy objects and Group Policy links cannot be edited yet.
- Binary attributes are shown and cannot be edited. Attributes that hold passwords or keys cannot be
  edited there either.

## A Windows build

The console's own code uses only Blood's portable file, network and name lookup calls. A Windows build
would need Clang 16 or newer, `lld-link`, the MSVC build tools and the Windows SDK, and Blood's Windows
support and the Windows half of `ui` are both experimental. It has not been built or run, so treat it
as not working.
