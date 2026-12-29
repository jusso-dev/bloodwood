# Roadmap inventory format

Each file in this folder covers one area of Active Directory. Together they are
the full target for Bloodwood, including everything nobody has started. Legacy
features stay in the lists, marked as left out, so that nothing disappears quietly.
[modern.md](modern.md) lists what goes beyond Active Directory.

Every item is one row in a Markdown table with exactly these columns:

| ID | Item | What it does | Source | Status | Notes |
|---|---|---|---|---|---|

- **ID**: area prefix and a three-digit number, such as `DIR-014`. IDs are never reused.
- **Item**: the feature, setting, attribute, flag, control, OID or cmdlet, using Microsoft's name.
- **What it does**: one sentence in our own words. Give the default value for a setting where the source states it.
- **Source**: a Markdown link to the Microsoft Learn page, Open Specifications section or RFC section that defines it.
- **Status**: exactly one of the five values below.
- **Notes**: Windows Server version limits, deprecation, dependencies, or what is missing from a partial item.

| Status | Meaning |
|---|---|
| `not started` | No code. |
| `partial` | Some of the behaviour exists. Notes say what is missing. |
| `working` | Implemented and covered by Bloodwood's own tests. |
| `left out` | Legacy, and not coming. Notes say what to use instead. [direction.md](../direction.md) explains the choice. |
| `client-tested` | Also exercised by a real client that Bloodwood did not write. Notes name the client. |

A pipe inside a cell is written `\|`. Rows are one line each.

`tools/roadmap-summary.sh` counts the rows and rewrites the table in
[ROADMAP.md](../../ROADMAP.md).
