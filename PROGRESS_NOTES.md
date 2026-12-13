# Where we are (updated 2026-12-13)

Project: desktop terrarium, Godot 4.7.2, GDScript, GL Compatibility, transparent always-on-top 400x336 window, 16 px isometric grid, sky island (cliff edges, no water), low idle CPU, reduce-motion setting.
Working rule: finish a phase, report what to test + performance, WAIT for the user's confirmation, only then commit and continue. Ask before any big restructure.
Commit trailer: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`
Tests never touch the real save: use `SaveSystem.path = "user://check_xxx_save.json"` and `Settings.persist = false`.

## Original 10 phases: all committed (last: `ab30e02`, performance report). Save format changes reset the save (no migration code).

## UI / flow overhaul (7 phases)
| # | Phase | State |
| --- | --- | --- |
| 1 | Report only (click-depth audit) | done |
| 2 | Mirrored placement for stall and workshop (isometric axis swap) | done `2466c42` |
| 3 | Remove / Move modes, dim overlay, undo bubble, decoration inventory, Markus carries things, save v17 | done `12f77e4` |
| 4 | One-page workshop: decoration icon grid, work object list | done `c1746a1` |
| 5 | Residents icon grid (4x2 slots of 36 px), detail card, arrivals, drag scroll; no work-object placing without a workshop | done `4586954` |
| 6 | Building list on the Home page, Build page removed, lock and tick icons | done `c26d2cd` |
| 7 | Docs, legacy Markus remove-job cleanup, Undo refuses a second copy (coop exploit), final performance report | done |

Save version: 17.

## To tackle later (rough edges and open ideas)
1. **Move onto its own old footprint:** a decoration or work object cannot be placed overlapping its own old tiles, because it stays until Markus lifts it. Idea: treat the object's own tiles as free while choosing the new spot.
2. **Ask to leave takes 5 clicks** (building, arrow, slot, Ask to leave, Sure) against the two-click goal; "see a resident" is 3. Options: the book remembers its last page (saves 1), or a right-click or hover action on the slot (saves 2). Keep the Sure step.
3. **Placed (owned) work objects are not listed in the workshop list.** Idea: list them with a tick next to the ones still owed.
4. **Process ms is unexplained:** about 4.4 ms at `d935b56`, now 7-10 ms (video memory 11.9 -> 19.4 MB, nodes 344 -> 601). Could be the editor being open. To settle it, close the editor and run `tools/benchmark.tscn` across the Phase 5-9 commits.
5. **Node count rose by 11 in Phase 3** (3 are the edit-mode node, dim and undo bubble; 8 unexplained).
6. **Text audit proposals (nothing changed yet):**
   - Home page: `[x]` / `[ ]` requirement lines -> tick and lock icons.
   - "Houses 6 (you have 4). Carry +2 each." -> a house icon with "4 / 6", carry bonus as an icon with a tooltip.
   - Construction line -> progress bar with a time label and a tooltip for "real play time".
   - Stall page (Shelf, Store, Price, Earned today) -> icon plus number rows.
   - Work objects section sentences ("X needs a farm plot") -> rows with job icon, object icon and a Place button.
7. **All new UI icons are placeholders** to redraw (see ART_GUIDE.md, "UI: icons, the resident grid, scrolling and mirroring").
8. **Coops:** removing a coop removes its chickens, and Undo gives a fresh set of three. Undo is refused once the owner has a replacement (`check_coop_remove`). Move keeps the chickens. Nothing open here unless you see something else.
