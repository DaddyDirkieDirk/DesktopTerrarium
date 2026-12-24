# Where we are (updated 2026-12-19)

Project: desktop terrarium, Godot 4.7.2, GDScript, GL Compatibility, transparent always-on-top 400x336 window, 16 px isometric grid, sky island (cliff edges, no water), low idle CPU, reduce-motion setting.
Working rule: finish a phase, report what to test + performance, WAIT for the user's confirmation, only then commit and continue. Ask before any big restructure.
Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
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

Save version: 19.

## Restaurant (2026-12-19, committed)
- Placeable `restaurant` (kind `restaurant`, unique, 4x4, mirrorable, `layout` string rows with X = solid, `seats` list, `stock_cap` 8, `staff` francis, `meal_extra` 1). Art `art/buildings/spr_diner.png` (512x256 sheet, 128x128 frames: stage I frame 0, II frame 1, III frame 2; canvas 128x128, anchor [64, 120]). **Upgrades (2026-12-22):** I = 2 chairs on the south-east side; II (150) = second window + the 2 south-west chairs (`level: 1` on the seat entries; `Seats.register` is idempotent and is called again after an upgrade and after loading the level); III (300) = pantry 16. `faster_keeper: false`: Francis does not speed up. Old `spr_restaurant.png` is unused (delete when sure).
- `scripts/autoload/restaurant.gd` (pantry per resource, keeper fetches from the store, meals of 1-3 components, price = sum + `meal_extra` per extra component, open only while keeper awake and food in stock) and `scripts/autoload/seats.gd` (any placeable can have `seats`; chairs are their own y-sorted sprites; `Shop.dine`). Event driven, no polling. Saved under `restaurant` in the save. Check: `tools/check_restaurant.tscn` (0 failures).
- Chair art `art/props/spr_chair.png` is a placeholder.

**Benchmark done (2026-12-20, editor open, Godot 4.7.2):** draw calls had jumped 191 -> 582 at `c0fd594` (cloud shadows drew one polygon per land cell). Fixed: all cells go into one mesh (`_mesh` member in `scripts/cloud_shadow.gd`), draw calls now ~200. Stalls, restaurant and keeper added only ~9. Atlases were NOT needed. Process ms is too noisy with the editor open (7-13 ms for the same code), so the 4.4 -> 7-10 ms question is still open; to settle it, run `tools/benchmark.tscn` with the editor closed (console exe: `Desktop\Godot_v4.7.2-stable_win64_console.exe --path . res://tools/benchmark.tscn -- label=x`; results in `%APPDATA%\Godot\app_userdata\DesktopTerrarium\benchmark_x.txt`).

**Goals + logbook (2026-12-20, done):** ONE event stream, `scripts/autoload/chronicle.gd` (autoload `Chronicle`, last in the list). Game code calls `Chronicle.note(event, n, ctx)` (hooked today: `sale` and `earned` from `Shop.sale`, `meal` in `Shop._serve_meal`, `resident_arrived` in `Visits.accept_candidate`, `home_upgrade`, `discovered`, `weather`; day rollover is lazy and on the midnight event). It keeps lifetime / today / best-day / streak counters, completes goals and writes log lines. Data: `content/world/goals.json` (conditions: counter total, counter in one day, live stat, streak; rewards: decoration into the workshop inventory, money, title; `after` ordering; 3 open at a time) and `content/ui/log.json` (entries with text variants, `when` filters, per-entry daily caps; keeps 7 days). To log or count a NEW thing: add one `Chronicle.note` call and, for log lines, an entry in log.json. Book: main chapter pages `goals` and `log`. Save: optional `chronicle` key, no version bump (old saves load with empty counters). Check: `tools/check_chronicle.tscn`. `check_stalls` clears `Chronicle.goals` because a goal reward adds coins. Idle cost unchanged (benchmark: 200 draw calls, +1 node). The book pages were not looked at on screen yet.

**Done 2026-12-22:** one look per upgrade level (choice window dormant, for skins), buildings fade to `PAINT_FADE_ALPHA` in paint mode, new grounds sand / planks / tiles with their own sheets.

**Building residents + upgrade effects (2026-12-22, committed at the user's request before a full in-game test):**
- Placeables have `spots` (people living there, keeper included), `sleeps` (here = keeper and residents go to bed at its door access, else its stand tile; home = main building, no place used) and `prefers_jobs`. Upgrade levels may override `spots` and `stock_cap`; `PlacedObject.stat(key, default)` reads the value at the current level.
- Numbers: workshop 1/2/3 (sleeps here, lamplighting/sweeping/beekeeping), stand 1/1/2 (here, gardening/farming/mushrooms), restaurant 2 (here, cooking/fishing/eggs), stalls 1 (home). Stall shelf 12/18/24; stalls got a level III (cost 200) that reuses frame 1 as a PLACEHOLDER picture.
- Island cap = Home stage cap + every building's places beyond its keeper (`Terrarium.resident_places`), at most `Tuning.MAX_RESIDENTS` = 10 (was 8). The residents grid is 5 columns now.
- `Residents.home_assignments()`: job match first, then move-in order, buildings by id; Miso and keepers never assigned; the rest live in the main building. `house_for`, `occupants(po)`, `main_building_count()`. The main building's windows count only its own sleepers.
- Keepers work `Tuning.KEEPER_SPEED_PER_LEVEL` = 0.15 faster per level (`PlacedObject.work_seconds`): Markus building, Gunther laying tiles, stall serving. The restaurant has no upgrades yet.
- Book: "Residents n/m" row with portraits on the workshop, stand, restaurant and stall pages; the upgrade row shows what the next level gives; Home shows "Lives here n/m" and "Island n/m"; the resident card says where they live.
- Check: `tools/check_building_residents.tscn` (0 failures). Current check failures are listed in KNOWN_ISSUES.md.
- Benchmark (editor open): 201 draw calls, 595 nodes, same as before. Video memory 20 -> 30 MB comes from the changed building PNGs (HEAD code with the new art also gives 30.3).

**Building lights + first launch (2026-12-23, confirmed in game):**
- `scripts/building_lights.gd` (`BuildingLights`): a building lights up if `<sheet>_lights.png` exists next to its sheet (same frame layout), drawn unshaded over the body. Evening and pre-dawn, each window with its own offset; late at night now and then one window. Separate windows are found from the alpha, so touching pixels count as one. Hours and chance: `LIGHTS_*` in `tuning.gd`. The first frame of the main building, workshop and groundskeeper lights sheets is empty.
- First launch (no save, no chosen scale): window scale fits `FIRST_LAUNCH_HEIGHT_SHARE` of the screen (not tried as a real first launch).
- Flip hint: "R" beside the flip icon, placed against the building's visible pixels.

**NEXT:** daily log content and events (restaurant upgrades with a 5th chair are still an option).

## Direction (user answers, 2026-12-19) - READ BEFORE PLANNING
The island is a STICKER on the desktop: it must NOT grow much. Idle performance is the top priority; every feature event driven, with a reduce-motion version.
- **Island expansion:** at most a tiny, bounded step; probably not. Do not propose big grids.
- **Milestones / goals:** wanted ("planned for sure"). Unlocks, not an endless idle loop.
- **Upgrades with real effects** (stock cap, shelf slot, speed): wanted, brainstorm.
- **Restaurant menu / recipes / reputation:** liked but "a bit more work"; do after the cheaper things.
- **Resident likes/moods:** residents CANNOT pick houses or neighbours. Instead a **narrative daily log** (needs many text variants, data-driven in JSON). Mood from job, weather, events.
- **Events** (birthday, storm, festival, visiting merchant): wanted, brainstorm. Data-driven.
- **Visitor types with tastes, rare visitors, collection page:** wanted, brainstorm.
- **Upgrade looks / SKINS (2026-12-20):** every upgrade level has exactly ONE look (the player picks nothing when upgrading). The look-choice window (`UpgradePicker`, `Home.needs_choice`, `looks` per level in home.json and placeables.json, the saved look id) is kept on purpose, dormant: the plan is later optional SKINS the player can swap, like character skins in other games. A skin = another look id for a level (or a `sheet` pointing at another sheet with the same frame order, see the home.json readme). The tests inject a second look to keep the window and the saved look working. The unused B frames are still in the sheets.
- **Weather / seasons that change rates:** NO, the player has no control over it. Cosmetic-only weather is fine if cheap.
- **Order of work agreed:** (1) restaurant wrap-up (done) (2) brainstorm and pick from the lists below (3) milestones + upgrade effects (4) daily log and events (5) visitor tastes and collection (6) restaurant menu layer. Benchmark with the editor closed before and after each step; settle the 4.4 -> 7-10 ms question first.

### Brainstorm (nothing built)
- **Milestones:** first meal served; 25/100/500 meals; earn 500/2000 in a day; all three stalls stocked at once; 5 residents; appeal 10/20; 7 days in a row open. Rewards: a decoration, a stall look, a new visitor type, a new resident, a title in the book. A "goals" page in the book with 3 open goals at a time keeps it short.
- **Upgrade effects:** stall II = +cap, III = +cap and faster serve; restaurant II = 5th chair, III = menu slot; main building = more storage or carry bonus; keepers get a skill level that speeds serving.
- **Daily log:** one line per notable thing, chosen from tagged templates ("{name} caught {n} fish before breakfast"), 3-5 lines per day, kept for the last 7 days, shown in the book. Variants per job and per event; templates in `content/ui/log.json`.
- **Events:** festival day (visitors x2, a bunting decoration appears), visiting merchant (buys surplus at a bonus, one day), birthday (a resident's cake, small mood and a log line), storm night (visitors stay home, residents indoors, a log line), shooting-star night (cosmetic, rare visitor chance). Trigger on day change only, one roll per day.
- **Visitor tastes:** gourmet (3-component meals, tips), hiker (cheap fish, fast), collector (buys goods only), child (produce only, small). Rare visitors (bard, painter, old sailor) with a stamp in a collection page; a painter could leave a decoration.
- **Restaurant menu (later):** named combos, a "dish of the day" (+price), reputation number that nudges visitor flow.

## Longevity ideas (discussed 2026-12-23, nothing built)
Problem: all upgrades cost about 2,500 coins in total, then money and resources have no use.
Menu rule (user: watch out for menu bloat): if something can be an object on the island, it gets no book page.

**Liked by the user:**
- **Token shop:** skins (the dormant look machinery), rare decorations, ground types. One page, opened by clicking a thing on the island. Costs a steady supply of art.
- **Long island project:** e.g. a lighthouse on the rock's edge, 5-6 stages paid with coins, resources and tokens over weeks.
- **Rare finds:** golden carp, giant pumpkin. Shown on a placeable display shelf (hover: name and finder), bubble and log line. No new page.
- **Festivals (lantern night):** was unsure how to picture it. Festival post on the island, click when stocked: string lanterns light one by one, bonfire with residents around it, extra bus visitors, paper lanterns float up. Mock-up offered. A harvest fair could reuse it.
- **Postcards:** one button saves a picture without menus, with island name and day; no in-game gallery.

**Also suggested, not decided:** visitor collection (special visitors attracted on purpose), airship orders that pay tokens, weekly goals (token source if there are no orders), project stages with perks, resident skill levels with hats, restaurant recipes and stars.
**Open:** where tokens come from.

**Second round (2026-12-23, user's verdicts):**
- Liked: slow-growing plants (sapling to blossom tree over weeks); island pets (duck, dog, tortoise); message in a bottle ("oh yes, this is great": note, seed or map piece, pieces lead to a rare decoration).
- Wants more clickable things, to explore further (came up with catching shooting stars for constellations).
- Later: island themes (autumn, snow, candy).
- Resident wishes: doubt, hard to convey in the few pixels of a bubble. An icon-only bubble might do it.
- Guestbook post: no answer yet.

**Clickable things (suggested 2026-12-23):** ripe fruit on the grown tree (stock); jumping fish by the dock (bonus, sometimes rare); drifting balloon (small parcel); mole (coin or seed); crab on the rock ledge (drops something shiny); catch fireflies into a jar by the house; kite stuck in a tree (a resident comes to fly it); wind chime or bell (residents look up).
- Rules: no penalty for missing one (they wait a long while), only one or two at a time, click area a bit bigger than the sprite. Links: bottles, fruit and fish feed the display shelf; bottle seeds grow the slow plants.

**Message in a bottle (2026-12-24, built and committed 2026-12-24, not yet tried in game):** `scripts/autoload/bottles.gd` + `scripts/bottle.gd`, data in `content/world/bottles.json` (first after 3 min, then 90-150 min; time away counts; one at a time, waits forever). Washes up on a front coast tile, click to open: a note (toast + logbook line) or 1 of 4 map pieces (35%, certain after 3 notes). Full map puts the `rare` Treasure chest (appeal 2) in the workshop inventory, once. Save: optional `bottles` key. Debug panel, World tab: two bottle buttons. Check: `tools/check_bottles.tscn`. Placeholders: the chest `art/decorations/spr_treasure.png` (16x16) and the code-drawn bottle (sheet id `props.bottle`, 16x16, 2 frames: plain, glint; pivot (8, 12)).
**Animal house + pets (2026-12-24, built and committed 2026-12-24, not yet tried in game):** placeable `animal_house` (2x2, free to build, on the Home page list, unique, movable); book chapter with one Pets page. Duck 150, tortoise 250, dog 400, one of each, owned for good. `scripts/autoload/pets.gd`, `scripts/pet.gd` (extends `Animal`, home = the house), pet entries in `content/creatures/creatures.json` (`pet` block = cost and note). Save: optional `pets` key. Check: `tools/check_pets.tscn`. Placeholders: `art/buildings/spr_animal_house.png`, `art/ui/icons/icon_animal_house.png`, pets drawn in code (sheets `creatures.<pet>.idle/walk/peck/react`), book bookmark reuses the workshop's icon.
**NEXT (not started):** the display shelf for finds.

## Resources and stalls (2026-12-15; Phases 1-3 committed, last `d9099df`)
- **Phase 1, resources:** `content/world/resources.json` (fish, produce, goods: name, icon frame in `art/icons/spr_resources.png`, price, `visit_weight`); every resource job names its `resource` in `jobs.json` (fishing = fish; farming and mushrooms = produce; honey and eggs = goods; cooking = goods until it is reworked). `Economy` keeps a count per resource and EACH RESOURCE HAS ITS OWN CAP (the stage `storage_cap` per resource), its own "full" state and its own paused jobs (`Economy.jobs_paused(res)`); a full pile never blocks another resource. The book shows icon-and-number rows (`_icon_row`).
- **Phase 2, stalls:** `Kiosk` is now a manager of `Stall` objects (`scripts/stall.gd`: shelf, keeper, queue, one per stall id). Placeables `market_stall` (fish, Dirk), `market_stall_produce` (Nigel) and `market_stall_goods` (Bram): kind `stall`, `unique`, `resource`, `unlock_resource` (a resident whose job makes it, `Residents.has_resource_job`), 3x1 footprint, canvas 64x64, anchor (24, 56), `upgrades` (frame 1, cost 80, looks only) and a `stock_overlay` table: sheet frames [[4,5],[8,9],[12,13]] = fill low, medium, full by upgrade level. Visitors roll a `want` (resource weights in resources.json, or `wants` per visitor type) and queue at the stall of that resource (`Shop`, per-stall queue); with no stall for it they show the purchase bubble. Save version 19 (kiosk state is `{stalls: {id: {stock, earned_today, day}}}`).
- **Phase 3 (next):** need bubbles with the resource icons (wants X but sold out, closed or not built).
- Tools: `check_resources`, `check_stalls`; `check_stall` and friends use `_k()` (the fish stall). Debug panel: produce and goods stock, build buttons, visitors that want produce or goods.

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

## Next ideas (discussed 2026-12-13, nothing started)
The user is thinking about more buildings and progression. Estimates were given, not measured.
- **Cheap (data plus art):** more decorations, work objects and jobs, one-off buildings (the building list, bookmark tab and mirroring are data-driven), Home upgrade stages.
- **Several resources (medium):** `Economy.stock` becomes a dictionary (13 call sites), per-resource price, icon and name in JSON, producers declare what they make, icon-and-number rows in the book, save version bump. Idle cost: none measurable.
- **More than one stall (largest medium item, ASK BEFORE STARTING):** `Kiosk` (72 outside references) becomes a list with a shelf, keeper and post per stall, visitor and restock rules, a stall list or tab in the book, a list in the save (version bump). Suggested steps: list but still one stall; allow several; per-stall book UI. Do resources first.
  Estimated cost, 1 -> 4 stalls: nodes 601 -> 650-700, draw calls 245 -> 260-280, +0.3-1 ms per drawn frame, +0.5-2 MB video, redraw rate unchanged. To confirm, benchmark 1, 2 and 4 stalls before and after each step.
- **Decide first:** is money the only currency, and does the island grow (a bigger grid changes the occupancy and the save)?
- **Expensive (watch the idle budget):** self-animating things, big crowds, anything that polls per frame. Give each a reduce-motion version.
