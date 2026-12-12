# Where we are (updated 2026-12-11, end of day)

Project: desktop terrarium, Godot 4.7.2, GDScript, GL Compatibility, transparent always-on-top 400x336 window, 16 px isometric grid, sky island (cliff edges, no water), low idle CPU, reduce-motion setting.
Work follows the "world-first UI, buildings, placement, characters and seasons" spec in 10 phases (Parts A-H).
Working rule: finish a phase, report what to test + performance, WAIT for the user's confirmation, only then commit and continue. Explain and ask before any big restructure.
Commit trailer: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`

## Phases

| # | Phase | State |
| --- | --- | --- |
| 1 | Report only | done |
| 2 | Characters and activities (soft tile claims, favourites, descriptions, 4 new activities) | done, committed `f23b474` |
| 3 | The book (pages, bookmarks, money header, overlay) | done, committed `f2d5e86` |
| 4 | Placement framework (ghost, validity, connectivity, confirm/cancel) | done, committed `5f8aa3d` |
| 5 | Market stall, Dirk, kiosk stock, pooled bubbles | done, committed `24c8c87` |
| 6 | Player-placed work objects (owed / spare, bubbles, Place / Auto place), tabbed debug panel | done, committed `89e0e71` |
| 7 | Workshop + Markus builds everything, decorations catalogue, Island page (move / put away) | done, committed `a7ea6fe` |
| 8 | Onboarding hints (Part F) | done, committed `cf09190` |
| 9 | Seasons and weather (Part G) | done, committed `0105ccd` |
| 10 | Final pass (Part H): saves, debug tools, docs, placeholders and templates, full performance report | **BUILT, NOT COMMITTED** (save v16: hints_seen in the save; F10 World tab; F3 asset names; prop placeholders instrument/sketchbook/seed_bucket/hammer; JOBS_GUIDE checklists; profile_idle args weather_off/rain/snow). Awaiting the user's test and OK, then commit "Phase 10: ..." |

HEAD is `0105ccd` (Phase 9). Save version is 16 in the working tree.

## Uncommitted right now: Phase 9 (seasons and weather)
- `scripts/autoload/seasons.gd` (autoload `Seasons`, listed before `Wind`), data `content/world/seasons.json`, `scripts/weather_fx.gd` (one CPUParticles2D, capped), shaders `shaders/season.gdshaderinc`, `season_ground.gdshader`, and a `fragment()` added to `sway.gdshader`.
- Season from the real date (Settings: Season Auto/fixed, North/South, Weather On/Off; dock buttons; stored in `[world]` of `user://settings.cfg`). Weather = seeded hash of (island seed, day, block) per `Tuning.WEATHER_BLOCK_HOURS`; snow only in winter. Nothing saved, cosmetic only.
- Effects: tint multiplier (crossfade `Tuning.WEATHER_FADE`, `mix_changed` only during the fade), wind multiplier in `Wind._apply_motion`, stepped palette swap of greens (autumn/winter ramps; spring/summer none), particles (off in reduce motion).
- Hooks: `"season"` on placeable overlays (`PlacedObject.apply_season`), `"when": "<season>"` on home layers. Not wired: seasonal ground atlases, weed season frames, worksite seasonal layers (ART_GUIDE Seasons section says so).
- F10 debug panel has a Seasons tab (overrides, date +1/+7/+30, hash readout). Debug helper `tools/colour_histogram.gd`.
- Checks: `check_seasons` 0 failures (also run once in a real OpenGL window: no shader errors); debug_panel, characters, book, placement, hints, stall, workshop, mask, worksites, weeds, occupancy all 0 failures.
- NOT yet measured: weather on vs off cost (normal and reduce-motion). That goes in the Phase 10 report. New idle cost: one hourly Timer, a Tween only on a change, emitter not emitting/invisible unless raining or snowing.
- To do first when resuming: the user tests Phase 9 in Godot (F10 > Seasons: Winter + Snow, Autumn + Rain, Motion Off; check Season: Auto looks right), then commit.

## What each recent phase added (short)
- Phase 7: `Workshop` autoload (`scripts/autoload/workshop.gd`), placeable `workshop`, building resident Markus (job `building`, kind builder, `Person.begin_build` / `_go_build` / `_build_next`). Everything the player places while a workshop exists is an ORDER Markus builds one spot at a time (tiles reserved with `Occ.PENDING` + a "to be built" marker); without a workshop work objects place instantly and decorations cannot be bought. Book chapter "workshop": pages Workshop, Catalogue, Island (Move / Put away; half price back, `Tuning.REFUND_FRACTION`). Orders are saved (save v15). `check_workshop`.
- Phase 8: `Hints` autoload (`content/ui/hints.json`, 9 hints, one at a time, cooldown `Tuning.HINT_COOLDOWN`, `immediate` hints skip the cooldown), `HintBubble` node, pulse on `self_modulate`, `BookPanel.set_pulse`. Seen list and on/off in settings.cfg (not the save). Dock buttons Hints On/Off and Replay hints. `check_hints`.

## Decisions the user made (keep)
- The dock (HUD controls) stays as is for now; it moves over time as buildings are added (it has grown: Hints, Replay hints, Season, North/South, Weather buttons).
- Book is an overlay (no window growth); font Pixelify Sans; book 248x200 game px at font 12. At most 3 pages per chapter.
- Workshop keeper is called Markus; he places ALL decorations (and work objects) himself, walking to the spots one by one.
- Work objects stay in the world until the player deletes them (spare when the owner leaves).
- Placement error text: "Can't block the path".
- No migration code: an old save shows a clear message and starts a fresh game (bump `Tuning.SAVE_VERSION` when the format changes).
- Edit mode is the Island page in the workshop chapter (not clicking objects in the world); the user did not object. Moving to a tile overlapping the object's own old footprint is refused (known limit).

## Phase 10 outline (Part H, not started)
The full Part H text is in the earlier conversation transcript (search the .jsonl for "Part H: Saves, debug, art and docs"). From what was read:
- Saves: bump version, no migration. Save placed buildings (type, tile, orientation, state), kiosk stock, Dirk's and the workshop keeper's state, placed decorations, the decoration inventory, owed and spare work objects, placed work objects with stand tiles, the hints-seen set (currently in settings.cfg: decide whether the spec wants it in the save). Do NOT save UI state, bubbles, claims, season or weather. Rebuild occupancy and claims on load.
- Debug panel (F10 only): place any building or decoration free, build stall/workshop instantly, set kiosk stock, force restock, set Dirk's state, spawn owed work objects, set money, claim overlay, why can_place rejects a hovered tile, trigger ... (rest of the list is in the transcript).
- Docs (ART_GUIDE, DESIGN, JOBS_GUIDE), placeholders and templates for the remaining art, and the FULL performance report: CPU, GPU, memory, draw calls, node count, in normal and reduce-motion mode, before/after, plus every new timer and interval; weather on vs off.
- Check what already exists before building (the debug panel already has Build/People/Weeds/Objects/Stall/Seasons/Time tabs).

## Things to remember
- Art the user must redraw: `art/buildings/spr_shop_01.png` (still has the old counter window), market stall atlas, workshop (`art/buildings/spr_workshop.png`), bubble icons (160x16, work-object icons are placeholders), Dirk's and Markus's sheets (copies of Barry's), stall and workshop bookmark icons, decoration atlas, UI placeholders. `tools/make_*_placeholders.gd` never overwrite existing art EXCEPT `make_ui_placeholders.gd` (do NOT re-run it).
- `art/characters/Spr_Joy.png` has a capital S: breaks in exported builds on case-sensitive systems. Not renamed.
- Test scripts must NEVER touch the real save or settings: always set `SaveSystem.path = "user://check_xxx_save.json"` (Settings also refuses to write when the save path is not the default). Set `Settings.persist = false` in new checks.
- After any shell edit of a JSON file, validate it (no python/node on this machine; perl/sed/bash only). Perl heredocs: do not nest `<<'EOT'` inside the edit script; append GDScript chunks with `cat >>` instead.
- `check_mushrooms` is flaky under CPU load (reruns pass). `check_generation` is very slow (not run lately).
- Headless idle profiling is noisy (+-8 ms): report node counts and new timers; the headless renderer cannot compile shaders (run a check without `--headless` to see shader errors).
- JSON numbers load as floats: compare with `int(x)`, `Array.has(int)` fails.
- Background-task notifications and monitor expiries are not user messages.

## How to run things
- Godot console exe: `C:\Users\Diederik\Desktop\Godot_v4.7.2-stable_win64_console.exe`
- Import: `"$G" --headless --path . --import`
- A check: `"$G" --headless --path . res://tools/check_X.tscn`. Checks: characters weeds worksites fishing sleep campfire coop mushrooms mask occupancy claims book placement stall workobjects workshop hints seasons debug_panel. `check_stall` takes about 6 minutes; run checks in the background with output to a file and watch with a Monitor, do not poll.
