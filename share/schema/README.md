# Schema tables

`attributes.tsv`, `classes.tsv` and `rights.tsv` hold the names, OIDs, GUIDs,
syntaxes, flags and containment rules that a new forest starts with. They are
interoperability facts taken from Microsoft's
[Active Directory Schema reference](https://learn.microsoft.com/en-us/windows/win32/adschema/active-directory-schema).
No descriptive text is copied.

`display.tsv` holds what administration consoles read to show property pages and field
names. Its first lines say where the values come from and what is missing.
[docs/property-pages.md](../../docs/property-pages.md) explains how to replace them with
the full set from a Windows domain.

The reference stops at Windows Server 2012 (schema version 56), so later
attributes such as `msDS-KeyCredentialLink` and the `msLAPS-` family are missing.
