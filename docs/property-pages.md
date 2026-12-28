# Property pages in Microsoft's consoles

Active Directory Users and Computers asks the directory which pages to show for a user,
a group and so on. The answers are entries under
`CN=409,CN=DisplaySpecifiers,CN=Configuration,...`, one for each class. 409 is US English.

A new Bloodwood forest has these entries, from `share/schema/display.tsv`. Microsoft
publishes only the changes made since Windows 2000, so what never changed is missing:

- The page list for users has no pages 2, 9 and 10.
- Organizational units, contacts, InetOrgPersons, printers, domains, trusts and shared
  folders have no page list of their own. Consoles should then show the general pages
  for any object.
- Only US English is there.

No Windows console has been tried with them yet.

## Use the full set from a Windows domain

If you have a Windows domain, you can copy its entries. The attribute list matters,
because Bloodwood refuses values that only a server sets. On a domain controller there:

```bat
ldifde -f display.ldf -d "CN=409,CN=DisplaySpecifiers,CN=Configuration,DC=old,DC=example" -c "DC=old,DC=example" "DC=corp,DC=example,DC=test" -l "objectClass,cn,classDisplayName,treatAsLeaf,adminPropertyPages,shellPropertyPages,adminContextMenu,contextMenu,createWizardExt,iconPath,attributeDisplayNames,extraColumns,dSUIAdminNotification"
```

Then replace Bloodwood's entries, signed in as an administrator. The first command keeps
a copy of the old ones, which the last command can bring back:

```sh
SHOW="CN=409,CN=DisplaySpecifiers,CN=Configuration,DC=corp,DC=example,DC=test"
ldapsearch -LLL -o ldif-wrap=no -b "$SHOW" '(objectClass=*)' objectClass cn \
    classDisplayName treatAsLeaf adminPropertyPages shellPropertyPages adminContextMenu \
    contextMenu createWizardExt iconPath attributeDisplayNames extraColumns \
    dSUIAdminNotification > old.ldif
ldapdelete -r "$SHOW"
ldapadd -f display.ldf
```

A test makes such a copy with `ldapsearch`, deletes the entries and adds them again. An
export made with `ldifde` on Windows has not been tried. A forest made by an older
Bloodwood can take its entries from a new forest: use the `ldapsearch` command there.
