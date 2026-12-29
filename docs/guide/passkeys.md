# Passkeys

A passkey is a key on a phone, a computer or a security key. People unlock it with a fingerprint, a face
or a PIN, and it signs them in. There is nothing to guess and nothing to type into a wrong page: a passkey
only answers the site that it was made for. The server keeps the public half, which is no use to a thief.

Bloodwood has a small web page, the **account site**, where people add passkeys, sign in with them and
remove them. It is off by default.

**Who may:** whoever runs the server turns the site on. After that everybody with a user account that may sign in can
add passkeys to their own account, and nobody can through the site to another. Administrators can list and
remove everybody's.

**What a passkey is good for today:** the account site, and [web applications](web-applications.md) that send people
there. It gives no Kerberos ticket, so computers, file shares and LDAP programs still need a password or a
[certificate](../certificates.md).

## Turn it on

1. Set this in `bloodwood.conf` and start the server again:

   ```sh
   sed -i.bak 's/^passkeys = .*/passkeys = true/' lab/bloodwood.conf
   grep '^passkeys = true' lab/bloodwood.conf
   ```

   A settings file from before 30 December 2026 has no such line. Add `passkeys = true` at its end.

2. The server says where the site is:

   ```text
   bloodwood: the account site is at https://dc1.corp.example.test:10443/account
   ```

   The address without `/account` leads there too.

3. Make sure that browsers can open exactly that address:

   - **The name has to lead to the server**, through the domain's [DNS](dns.md) or a line in the hosts file.
     Browsers offer no passkeys for a bare IP address.
   - **The certificate has to be trusted.** A lab's certificate comes from an authority of its own, and each
     server has another one: `tls/ca.pem` in its home folder. Add that file to the browser or system of a
     test machine, as an authority for websites. Clicking past the warning is not enough: Firefox then
     refuses passkeys, and you could not tell the server from an impostor.

| Setting | Default | Change it when |
|---|---|---|
| `passkeys` | `false` | `true` opens the account site on `https_port` |
| `https_port` | `10443` | The port of the site, and of [Kerberos over HTTPS](sign-in.md#from-outside-the-network-kerberos-over-https) if that is on |
| `passkey_addresses` | `https://`, this server's name and `https_port` | People open the site at another address, such as `https://id.corp.example.test` behind something that forwards the port. Separate several with spaces. Any other address is refused. The lab's own certificate only names the server and the domain, so another name needs [a certificate of your own](../certificates.md#the-servers-own-certificate) |
| `passkey_domain` | This domain's DNS name | The site's address is not below it. Browsers insist that it is. **Every passkey stops working when this changes** |
| `synced_passkeys` | `true` | `false` takes only passkeys that stay on one device, such as security keys. Ones that phones share through their maker's cloud are then refused, those added earlier too |

Every server of a domain has its own site, and all of them know all passkeys, which are replicated like
the rest of an account. A sign-in counts on the server where it was made.

## Add a passkey

![The account site: sign in with a passkey, or with a user name and a password](../assets/site/sign-in.png)

1. Open the account site and sign in with your user name and password.
2. Type a name for the passkey, such as the device that it is on, and press **Add a passkey**.
3. Follow what the browser asks. It may offer this device, a phone or a security key.

![The page of somebody who is signed in, with two passkeys and a box to add another](../assets/site/passkeys.png)

From then on **Sign in with a passkey** is enough, without a user name. Add a second one on another device,
in case you lose the first.

**Remove** takes a passkey away after asking. It stays on your device, where it does nothing any more, and
you can delete it there too. An account can have ten.

A sign-in at the site lasts ten minutes. It also ends when the password changes, when the account is switched
off, and when an administrator removes the passkey that it began with. A [lockout](passwords.md) does not end
it. An account can have twenty at a time, and the oldest gives way.

## When a device is lost

The person removes the passkey at the account site. An administrator can do it too, on the server:

```sh
bloodwood passkey list administrator
```

This says `administrator has no passkeys`, or gives each one an ID, when it was added, whether devices can
share it, and its name:

```text
80bbbfe8049f52f4  added 2026-12-29T14:32:32Z  on one device  Work laptop
```

Remove one by its ID, or all of somebody's:

<!-- not run by the test: it needs a passkey, which only a browser can make -->
```sh skip
bloodwood passkey remove morgan.reid 80bbbfe8049f52f4
bloodwood passkey remove morgan.reid all
```

**After a stolen password, look at the passkeys too.** Whoever knew it could have added one, and a new password
does not remove it. The server's output has a line for each passkey that was added or removed at the site,
with its name, and for each sign-in with one. Changes made by an administrator show as a change of
`msDS-KeyCredentialLink`.

## How it is kept safe

- The browser and the server each check the other's part: the address of the page, the domain, a random
  question that works once and for five minutes, and the signature.
- The device always has to check who is using it. A touch alone is not enough.
- Wrong passwords at the site count towards the [lockout](passwords.md) like everywhere else, and a locked
  account cannot sign in with a passkey either. Failed passkeys do not count, since they cannot be guessed.
- A wrong password, a name that does not exist and a locked account all get the same answer, so the site does
  not tell strangers who has an account.
- When a security key's own count of uses goes backwards, there may be a copy of it. The server refuses that
  sign-in and logs `THE PASSKEY MAY HAVE BEEN COPIED`. It remembers the count until it is restarted, and
  each server counts by itself.
- The page is served with rules that let it load nothing from elsewhere and be shown inside no other page. It
  is the one place in Bloodwood with a script in it, because browsers offer passkeys in no other way.

**Whoever may write an account's `msDS-KeyCredentialLink` can sign in as that person**, by adding a key of
their own. That is so in Active Directory too. Administrators have that right, Account Operators have it for
ordinary accounts, and so does anybody who was given full control over the account, so be careful whom you
[delegate](permissions.md) that to.

## Limits

- Tested with Chromium 156 and Firefox 153 on Linux, with the authenticators that browsers simulate for tests.
  No phone, security key, Safari, Edge or Windows Hello has been tried yet.
- The server cannot tell which maker's device it is dealing with, and cannot allow only certain models. It takes
  the device's word for whether a passkey is shared.
- An account with the flag `smartcard-required` takes no password, so it cannot sign in to add its first passkey.
  Add one before you set the flag.
- Neither the site nor the list says when a passkey was last used. The server's output does.
- The site cannot change a password. Somebody whose password has expired has to change it elsewhere first,
  unless they have a passkey.
- When a password was just changed at another server, the site knows the new one only after the next
  replication, within `replicate_seconds`.

## When it goes wrong

| It says | Do this |
|---|---|
| `Open this page at …` | The page was opened at an address that is not in `passkey_addresses`. Use the one it names, or add yours |
| `The name or the password is wrong, or the account is locked for now` | One of the three. The server's output says which, and `bloodwood user unlock NAME` ends a lockout |
| `This browser does not know passkeys` | The browser is too old, or passkeys are switched off in it |
| `This address cannot use passkeys of …, or the browser does not trust its certificate` | Somebody clicked past a certificate warning. Add the authority instead |
| `Too many people are signed in` | The site holds 20,000 visits at a time. Wait a few minutes |
| `Nothing was done: it was cancelled, or took too long` | The person or the browser gave up. This also happens when the device has no passkey for the site |
| `This device has a passkey for your account already` | One is enough. To replace it, remove the old one first |
| `This passkey does not work here. It may have been removed` | The server's output says what was wrong |
| `This forest has no place for passkeys yet` | The forest is older than this feature. See below |
| The server does not start: `Browsers do not let the page at … use passkeys of …` | Change `passkey_addresses` or `passkey_domain` so that the first is below the second |

## What changes on upgrade

Nothing, until you turn it on. The directory then needs two attributes that forests made before 30 December
2026 do not have. The server that holds the [schema role](servers.md) adds them by itself, soon after it
starts with `passkeys = true` and is sure of its role, and says `the schema has a place for passkeys now`. So upgrade that server and
turn the setting on there first. A schema addition cannot be taken back.

Turning the setting off closes the site and leaves the passkeys in the directory.

Passkeys are stored in `msDS-KeyCredentialLink`, in the form that Microsoft documents
([MS-ADTS 2.2.20](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-adts/de61eb56-b75f-4743-b8af-e9be154b47af)).
Whether Microsoft's own programs accept these entries has not been tested.

**Roadmap:** [modern additions](../roadmap/modern.md), NEW-005 to NEW-008.
