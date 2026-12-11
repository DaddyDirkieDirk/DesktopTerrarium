# Where we are (written 2026-12-11)

Project: desktop terrarium, Godot 4.7.2, GDScript. Work follows the "world-first UI, buildings, placement, characters and seasons" spec in 10 phases.
Working rule: finish a phase, report what to test + performance, WAIT for the user's confirmation, only then commit and continue. Explain and ask before any big restructure.
Commit trailer: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`

## Phases

| # | Phase | State |
| --- | --- | --- |
| 1 | Report only | done |
| 2 | Characters and activities (soft tile claims, favourites, descriptions, 4 new activities) | done, committed `f23b474` |
| 3 | The book (pages, bookmarks, money header, overlay) | done, committed `f2d5e86` |
| 4 | Placement framework (ghost, validity, connectivity, confirm/cancel) | done, committed `5f8aa3d` |
| 5 | Market stall, Dirk, kiosk stock, pooled bubbles | done, confirmed by the user, committed `24c8c87` |
| 6 | Player-placed work objects (owed / spare, bubbles, Place / Auto place) | done, committed `89e0e71` |
| 7 | Workshop, Markus builds everything, decorations catalogue, Island page (move / put away) | done, committed |
| 8 | Onboarding hints (Part F) | done, committed (data in content/ui/hints.json, settings in user://settings.cfg, no save bump) |
| 9 | Seasons and weather (Part G; independent, any time) | todo |
| 10 | Final pass: saves, debug tools, docs, placeholders and templates, full performance report (Part H) | todo |

## Uncommitted right now (Phase 6 + debug panel)
- Work objects (farm plot, hive, mushroom log, campfire, coop) are no longer auto-placed. A resident OWES one (derived, not saved); the book's Residents page lists it with Place (ghost) and Auto place. Objects stay when the owner leaves (spare) and the next resident with that job takes them over. Removal only via debug until edit mode (Phase 7).
- Owed residents do activities and show a pooled bubble now and then (`Tuning.OWED_BUBBLE_REPEAT`).
- `Worksites.auto_place_on_move_in` (debug toggle) brings the old automatic behaviour back; the worksite/campfire/coop/mushroom checks switch it on.
- Save version 14. Bubble atlas `art/ui/bubble_icons.png` is now 160x16 (work-object icons are placeholders).
- F10 debug panel reorganised into tabs (Build, People, Weeds, Objects, Stall, Time), rows wrap; `tools/check_debug_panel`.
- New: `tools/check_workobjects`. Updated: check_worksites, check_campfire, check_coop, check_occupancy, check_characters, check_generation.
- To do first when resuming: the user tests Phase 6 and the new debug panel in Godot (invite a farmer: no plot appears; Residents page shows Place / Auto place; bubble; move out: object stays; new farmer takes it). Then commit ("Phase 6: ...") and start Phase 7.

## Decisions the user made (keep)
- The dock (HUD controls) stays as is for now; it moves over time as buildings are added.
- Book is an overlay (no window growth); font Pixelify Sans; book 248x200 game px at font 12.
- Work objects are placed from the book now; when the workshop exists (Phase 7) its menu shows the same owed/spare list. Objects stay in the world until the player deletes them.
- Placement error text: "Can't block the path".
- No migration code: an old save shows a clear message and starts a fresh game (bump `Tuning.SAVE_VERSION` when the format changes).

## Phase 7 outline (not started)
Workshop building (placeable, like the market stall) with its own keeper (building resident) and book chapter; decorations catalogue (the 4 placeholder decorations exist: potted plant, signpost, stone cairn, bench; appeal; cost); Island page; edit mode (move/remove placed things, including work objects and spares). Check the spec text for details; ask before restructuring.

## Things to remember
- Art the user must redraw: `art/buildings/spr_shop_01.png` (still has the old counter window), market stall atlas, bubble icons, Dirk's sheet (copy of Barry), stall bookmark icon, decoration atlas, UI placeholders. `tools/make_*_placeholders.gd` never overwrite existing art EXCEPT `make_ui_placeholders.gd` (do NOT re-run it).
- `art/characters/Spr_Joy.png` has a capital S: breaks in exported builds on case-sensitive systems. Not renamed.
- Test scripts must NEVER touch the real save: always set `SaveSystem.path = "user://check_xxx_save.json"`.
- After any shell edit of a JSON file, validate it (no python on this machine; perl/sed/bash only).
- `check_mushrooms` is flaky under CPU load (reruns pass). `check_generation` is very slow (not run lately; fixed for the removed counter by reading only).
- Headless idle profiling is noisy (+-8 ms): report node counts and new timers instead.

## How to run things
- Godot console exe: `C:\Users\Diederik\Desktop\Godot_v4.7.2-stable_win64_console.exe`
- Import: `"$G" --headless --path . --import`
- A check: `"$G" --headless --path . res://tools/check_X.tscn` (checks: characters weeds worksites fishing sleep campfire coop mushrooms mask occupancy claims book placement stall workobjects debug_panel). `check_stall` takes about 6 minutes; run checks in the background and stream the output to a file.
