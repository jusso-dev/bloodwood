# Test with Windows Server 2025

Date: 28 December 2026. Server: commit `3ed9d2f`, built on Ubuntu 24.04 (ARM).
Client: Windows Server 2025 Datacenter, build 26100, from Microsoft's image in the
Azure Marketplace.

## Setup

Two virtual machines sat on private networks, joined by network peering. All
connections from the internet were blocked. The server ran a new forest,
`corp.example.test`, on the standard ports, with one setting changed from its
default: `allow_netlogon = true`. Windows needs that to join.

Windows got the server's address as its DNS server. Microsoft's administration tools
were installed, and automatic sign-in was switched on to take the screenshots. No
other security setting was changed. All names and passwords were made up for the
test, and everything in Azure was deleted afterwards.

## What worked

| Check | Tool |
|---|---|
| Join the domain | `Add-Computer` |
| Find the domain controller | `nltest /dsgetdc` |
| Verify the secure channel, before and after a restart | `nltest /sc_verify` |
| Change the machine's password | `nltest /sc_change_pwd` |
| Register DNS records with a signed update | Windows itself |
| Register service names for remote management and remote desktop | Windows itself |
| Sign in to the desktop as an administrator and as an ordinary user | Windows itself |
| Open `\\corp.example.test\SYSVOL` by the domain's name | PowerShell |
| Browse users, groups and containers | Active Directory Users and Computers |
| Create a policy, set a registry value in it, link it, list policies | GroupPolicy PowerShell module |
| Apply the policy and report on it | `gpupdate`, `gpresult` |
| Open the forest and its domain | Group Policy Management console |

## What did not work

- **Joining as `CORP\Administrator` fails.** A machine outside the domain uses NTLM
  for a short name, and Bloodwood does not offer NTLM. Use
  `administrator@corp.example.test`.
- **"Detect Now" fails** in the Group Policy Management console. The cause has not
  been looked into.
- **A warning at startup.** Windows logs event 5719, because it first tries a newer
  form of the secure channel that uses Kerberos. It then falls back to the older form,
  which works.
- **Property pages and wizards** in Active Directory Users and Computers were not
  tried. The directory lacked the entries that describe them.
- **The Active Directory PowerShell module** (`Get-ADUser` and the rest) was not tried.
  It needs Active Directory Web Services, which Bloodwood did not have then.
- **The DNS console** was not tried. It needs a management protocol that is missing.

## Still to test with Windows

These were built or changed after the test, or could not be examined without Windows:

- **The Kerberos secure channel** (`netlogon_kerberos = true`). Samba 4.22 uses it. In
  this test Windows gave up before it made the call, so the server never saw a request
  and event 5719 may have another cause. The server now logs why it closes an RPC
  connection, which should show it.
- **Active Directory Web Services** with Microsoft's PowerShell module (`Get-ADUser`
  and the rest). Microsoft's WCF libraries for .NET work with it, but the module has
  not been run.
- **Property pages** in Active Directory Users and Computers. New forests now have the
  entries that list them, as far as Microsoft has published them. See
  [property-pages.md](property-pages.md).
- **"Detect Now"**. Two likely causes have been found and fixed since. The console is
  built on .NET, which describes each domain controller with a call that Bloodwood did
  not have (`IDL_DRSDomainControllerInfo`). An administrator who asked for a file's audit
  list was also refused. `tests/interop/status_check.py` now reads everything that
  Microsoft says the feature compares. Only Windows can show whether that is all of it.

One version of Windows was tested, as a member server. Windows 10 and 11, older
servers, and trusts or replication with Windows domain controllers are untested.

## What the test found

No earlier client had shown these problems. All of them were fixed before the run
described here:

- Windows protects ticket requests with an MD5 checksum inside the encrypted part.
- It looks names up over DRSUAPI while joining.
- Its fallback sets a new account's password and other fields in one SAMR call.
- The endpoint mapper's answer must declare the size that the client asked for.
- Windows asks for its original capabilities again, to detect tampering.
- Even a refused NTLM sign-in needs a well-formed answer.
- `\\domain\SYSVOL` needs a DFS referral that names a server.
- A computer reports its name and system, and expects them to be stored.
- Its service names have to follow its DNS name.
- Policy tools ask for the server's role and read a few registry values.
- The consoles look for classes that the schema marks as visible.

`tests/interop` checks most of these with Impacket and Samba, so they stay fixed
without Windows.
