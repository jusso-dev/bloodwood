# Property pages in Microsoft's consoles

Active Directory Users and Computers asks the directory which pages to show for a user,
a group and so on. The answers are entries under
`CN=409,CN=DisplaySpecifiers,CN=Configuration,...`, one for each class. 409 is US English.

A new Bloodwood forest has these entries, from `share/schema/display.tsv`. Microsoft
publishes only the changes made since Windows 2000, so some are incomplete:

- Users lack page 2. All other pages of users, groups and computers are there.
- Organizational units, contacts, printers, domains and shared folders have no list of
  their own. Consoles should then show the general pages for any object.
- Only US English is there.

No Windows console has been tried with them yet.

## Use the full set from a Windows domain

If you have a Windows domain, you can copy its entries. On a domain controller there:

```bat
ldifde -f display.ldf -m -d "CN=409,CN=DisplaySpecifiers,CN=Configuration,DC=old,DC=example" -c "DC=old,DC=example" "DC=corp,DC=example,DC=test"
```

Then replace Bloodwood's entries, signed in as an administrator:

```sh
ldapdelete -r "CN=409,CN=DisplaySpecifiers,CN=Configuration,DC=corp,DC=example,DC=test"
ldapadd -f display.ldf
```

The same steps with an export from Bloodwood itself are part of the tests. An export from
Windows has not been tried. A forest made by an older Bloodwood can take its entries from
a new forest in the same way.
