# Known issues

None open.

## Fixed: resident offers never appeared (Phase 6)

Cause: the Phase 6 edit to the `_readme` string in `content/residents/residents.json` contained unescaped double quotes, so the file was
not valid JSON. `Residents` then loaded an empty pool and nobody could be offered as a candidate. Fixed by rewording the text; all JSON
content files now parse. Awaiting the user's confirmation that offers appear.
