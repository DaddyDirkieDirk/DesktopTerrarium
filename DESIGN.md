# Desktop Terrarium - design notes

A small transparent, always-on-top desktop "sticker" idle game (Godot 4.7, GL Compatibility,
GDScript). A floating isometric island mostly runs itself; the player checks in, waters things,
and upgrades over time. Pillars: calm (no timers to beat, no losing), discovery (journal of
species unlocked by pairings), charm (everything reacts to touch, light and time of day).

## Code map

| Area | Files |
|---|---|
| Tunables | `scripts/tuning.gd` - every global number (timers, densities, rates, costs, FPS). Per-species numbers live in the species `.tres` files. |
| Data | `scripts/data/` (`SpeciesData` for critters, `CombinationData`), `content/species/*.tres`, `content/combinations/*.tres` (kept, currently empty) and `content/weeds/weeds.json` (weed types). Add content by adding files; no code changes. |
| Autoloads | `Content` (loads data), `Settings` (preferences), `TimeSystem` (day/night clock, events, speed, light dial), `Home` (home building), `Residents`, `Visits` (bus), `Journal` (discovered species), `SaveSystem` (versioned JSON save). |
| Island | `scripts/terrarium.gd` (`Terrarium`): drawing (cliff edges, hanging rock), slow simulation tick, spawner, combinations, input, save state. `island_shape.gd` generates the land mask from a seed; `island_map.gd` (`IslandMap`) holds everything derived from it: land queries, edge pieces, the obstacle layer, pathfinding, fishing spots, the two plots and the window outline; `island_generator.gd` fills a new island with weeds and decor. |
| Things on the island | `weed.gd`, `creature.gd`, `decor.gd`, `fx.gd`. |
| Art | `scripts/autoload/art.gd` (`Art`) loads every sprite by name from `art/sprites.json`; `island_placeholder.gd` is the code-drawn tile look; `debug_overlay.gd` is the F3 overlay; `tools/make_placeholders.gd` renders the placeholders to PNG. See `ART_GUIDE.md` and "Art pipeline" below. |
| UI | `scripts/ui/hud.gd` - one dock under the island, plus the journal overlay. |
| Window | `scripts/desktop_mode.gd` - transparent/borderless/always-on-top window, click-through mask, move and quit, remembered position; drag the island with the right or middle mouse button (or Alt + left) to move it. F9 toggles a normal window. |

## How the island runs

- **Slow tick, not per-frame.** `Terrarium` runs a `Timer` every `Tuning.SIM_TICK` seconds that
  advances weeds, spawning and combinations. Weeds only repaint when something visible changed;
  creatures only run per frame while walking; the "watered" wobble runs for under a second.
- **Seeded island.** A new save picks a seed, stored in the save file. `IslandGenerator` uses it for the
  starting weeds (mixed growth stages), rocks, flower patches and tufts. Later spawns use one RNG
  stream per spawn event (seed + spawn counter), so they do not depend on frame timing.
- **Spawning.** One regrowth timer (`WEED_REGROW_MIN..MAX`) grows a new small weed while below `weed_target()`; its type is picked by the `weight` of each type in `content/weeds/weeds.json` (usually near a medium or large weed of its own type). Weeds are data-driven types (small -> medium -> large on a timer, `Tuning.WEED_STAGE_SECONDS`), not species: no water, light or wilt. See ART_GUIDE.md "WEEDS SHEET".
- **Manual placement** (drag from a palette, scoop tool) is kept behind
  `Tuning.ALLOW_MANUAL_PLACEMENT` / `Terrarium.allow_manual_placement` (M toggles it for testing).
- **Offline progress.** On launch the island simulates `min(time away, 8h) * OFFLINE_EFFICIENCY`
  in `OFFLINE_STEP` chunks (weed growth, spawning, day/night). Critters just stay put.
  Production is added on top (see "Offline production" below). Sales, buses and construction do not run while the game is closed.

## Miso and the character sheets

Miso (the cat) is the starting resident and an ordinary `Person` (`scripts/person.gd`): the same sleeping, activities, hop and fishing as everyone
else, on his own sheet. Every person (resident, candidate, visitor) is drawn from a character sheet through ONE shared frame map
(`content/characters/animations.json`, `scripts/character_sheets.gd`); see "CHARACTER SHEETS" in ART_GUIDE.md. Timed states use a `Timer`; a person
only runs per frame while walking, bobbing a fishing line or hopping (a tween).

- **Sound hooks:** `Sfx.play("id")` plays `res://audio/sfx/<id>.ogg|wav|mp3` if present, else nothing (`audio/sfx/README.md`).
- **Spots:** fishing happens at cliff-edge cells chosen per island (`IslandMap.fish_spots`): land cells with open sky on the side the fisher
  faces, where the whole line hangs over empty cells and the body stays on land, reachable by path. Fishing spots and the two plots are reserved from weed spawning.
- **Walking:** people and the critters follow grid paths (`AStarGrid2D`, `IslandMap.find_path`) that treat sky and obstacle-layer cells as solid.

## Idle CPU

Drawing a frame in a transparent window is the expensive part (about 1% of a core per frame per
second on the dev machine), so the game draws as few frames as possible: the engine's low-processor
mode skips frames where nothing changed, the frame cap is `IDLE_FPS` unless there was mouse or
keyboard input in the last `INTERACTIVE_HOLD` seconds, critters rest 10-30 game seconds between
strolls, and the clock and day/night tint refresh every couple of seconds.

Wind is the exception: it needs steady redraws, so with motion on the idle cap is the level's `fps`
(`Tuning.MOTION_LEVELS`: Full 24, Calm 15). The **Motion** button cycles Full / Calm / Off and is
stored in `user://settings.cfg` (not the save). **Off** stops the wind clock and the redraw pulse, so
the game goes back to `IDLE_FPS` with redraws only on change. A minimised window pauses the wind and
caps frames at `HIDDEN_FPS`.

## Placement, occupancy and interaction tags

One authoritative layer (`Occupancy`, `IslandMap.occ`) records, per tile: ground flags (home footprint, dock, reserved
plot), permanent **interaction tags** (fishing spot, serving, waiting, door, delivery, bus stop, dock approach,
activity spot, worker stand) and at most **one occupant** (weed, decoration, crop, worksite object, lantern, other).
Walking is separate: `IslandMap.blocked` + the A* grid. `IslandMap.can_place(def, tile, orientation)` is the only
placement rule: it returns `{ok, reason, cells, stand}`. A tile is valid if it is land (not a diagonal cliff cell), off
the building, the dock and the reserved plots, has no interaction tag, holds no occupant (a weed is displaced unless the
object says otherwise) and is not claimed by a character; objects with stand tiles need one free walkable stand tile, and
an object that blocks walking must keep the island connected. Tags: every qualifying cliff tile (and every open dock
edge tile) is tagged FISHING_SPOT forever; the few spread-out spots the edge activities use are also tagged
ACTIVITY. `tools/check_occupancy.tscn` tests all of this.

## Wind and foliage reaction

- `Wind` (autoload) publishes the wind as global shader parameters (`wind_dir`, `wind_time`,
  `wind_base`, `wind_gust`, ...), all from `Tuning`. The gust wave and per-weed phase are computed in
  `shaders/sway.gdshader`, so no script runs per weed.
- The shader weights each vertex by its height above the node origin (`-VERTEX.y`); vertices with
  alpha under 0.5 (shadows) stay put. Real sprites need their origin at the weed's base.
- Which kinds sway, how much, and how much they react to walkers: `Tuning.SWAY` (key = decor kind; weeds use `sway` in `content/weeds/weeds.json`). `Wind.material_for(key)` / `Wind.material_with(...)` share one material per distinct setting, so batching holds.
- Walk-through reaction: 2D has no per-instance shader parameters (tested on 4.7.2), so movers call
  `Wind.touch()` when they enter a tile or walk `PUSH_STEP_DISTANCE`. That writes a 64x32 float data
  texture (`push_map`) for the 3x3 tiles around them; the shader reads its tile's touch time, direction
  and mover position and computes the damped wobble from `wind_time`.
- Motion level scales `wind_sway_pixels` and `push_pixels`; at Off, `Wind.touch` does nothing.

## Fishing

A fisher sits at a cliff edge or the dock with a rod; the line and bobber hang below the island in open air. A bite timer fires
`FISH_BITE_SECONDS` before the cycle ends and the bobber dips. A catch is ONE unit of the
single resource (times the `fishing` job's `yield` in `content/residents/jobs.json`): `Economy.add_stock` puts it in the store, a fish
effect pops ("full" if the store had no room) and the `fish_catch` sound hook plays. There are no fish species any more. Offline, production for every resident 
(Miso included) is worked out by `Residents.simulate_offline` (see "Offline production").

## Offline production

On launch `Main._catch_up_offline` works out `counted = min(time away, Tuning.OFFLINE_CAP_SECONDS (8 h)) x Tuning.OFFLINE_EFFICIENCY (0.5)` and
calls `Residents.simulate_offline(counted)`:

1. Everyone first hands in what they were carrying, as far as the store has room.
2. Each resident with a **resource** job makes `offline_rate x counted` units. The rate is closed form: `yield / (mean cycle + overhead)` x
   `Tuning.OFFLINE_WORK_FRACTION` (0.3, the share of time spent on job cycles) x the share of the day their chronotype is up
   (`Tuning.OFFLINE_ACTIVE_SHARE`). Service jobs make nothing.
3. The total goes into the store; whatever does not fit is lost (it says so in the welcome-back message, which lists who brought in what).

It is one pass over the residents, not a simulation, so the cost does not grow with the time away. **Not simulated offline:** sales, buses and
candidates, construction progress (`Home.advance` is real play time only), the resident's day (everyone starts at the door as in the save).
Debug (F10 > Debug in the home panel): "Away 1 / 4 / 12 h" runs the same code now (production only), and the residents readout shows each
person's job, carry, offline rate per hour and the total. Other debug tools: +/- stock, fill/empty store, cap +20, +/- 50 coins, everyone
carries +3, deliver all now, morning/evening bus (morning with a candidate), jump the clock to the next bus, visitors always buy, skip construction/complete/set stage.

## Economy

One resource and one currency (`scripts/autoload/economy.gd`, `Economy`):
- **Stock**: every unit any resident produces is the same unit (named by `Tuning.UNIT_NAME`). One number with a **cap** that comes from the
  building stage (`storage_cap` in `home.json`: tent 20, cabin 40, cottage 80, tower house 120; hard maximum
  `Tuning.STOCK_HARD_MAX` = 200). `add_stock` returns how many fitted. When the store fills, `store_full` fires and `jobs_paused()` turns on
  (resource jobs wait; service jobs never do); it turns off, with `space_available`, once the stock falls below `Tuning.STORE_RESUME_FRACTION`
  (90%) of the cap.
- **Money** (`Tuning.CURRENCY_NAME`): the only number the player sees (small counter in the dock bar). Visitors buying is the only income
  (Phase 4); building stages are paid in money (`cost` in `home.json`).
- **Stock display hook** (deferred art): `Economy.stock_fill_changed(fraction, level)` fires when the fill crosses one of
  `Tuning.STOCK_LEVELS` (25/50/75/100%), so a pallet can swap sprites without touching the economy.
- **Carrying and delivery** (see JOBS_GUIDE.md): residents carry what they produce (`Resident.carry`, capacity per resident) and
  hand it in at the door (`Resident.hand_over`) before resting or doing anything but more of the same job; a full store makes them keep it
  and do activities until space opens. Event driven; everyone uses the `_deliver` step. Carry is saved.
- Stock is not a permanent counter: F10 > Debug shows it (with the cap, level and money, and buttons to add or remove stock and money and to
  change the cap).

**Window mask note:** on Windows the click-through mask is a window region, which clips drawing as well as input.
Everything visible (people, rod, line, the home building, the bus) must fit inside `Terrarium.mask_polygon()`; tune `MASK_*` in `Tuning`.

## The two plots

Every island has two reserved plots, guaranteed by `scripts/island_plots.gd` (`IslandPlots`, no random numbers: the same land
always gives the same plots). `IslandShape.generate` only accepts a shape that has both, repairs one that nearly does, and
falls back to a plain block after 60 failed attempts, so an island can never be without them.

- **Home plot** (north / back rim): a `HOME_PLOT_W` x `HOME_PLOT_D` (4x4) block of flat land plus an L-shaped border of walkable land: `HOME_ENTRANCE_ROWS` row(s) along the south-west (+y) face, where the shop window and its queue are, and `HOME_ENTRANCE_COLS` column(s) along the south-east (+x) face, for the door (a 5x5 block of cells in all). Reserved at the largest stage, so foliage, decorations and fishing spots stay away from it.
  The cells behind it are open sky, so the building stands flush on the rim. No cell may be a diagonal edge
  piece, and the island must stay one walkable piece with the building in place. Every stage of the home building uses this one
  footprint; the art is one sheet (`home.main`, 128x128 frames, pivot (32, 112)); its click and click-through area come from the sheet's opaque pixels (`Home.art_rect`).
- **Dock** (south-west): a straight stretch of cliff (`PIER_W` land cells, open sky on the +y side) with a `PIER_W` x `PIER_D`
  platform over the sky. The platform cells are walkable (`IslandMap.pier_platform`) but not land. At least `PLOT_GAP` cells
  separate it from the home plot.

`IslandMap._place_structures` reserves the cells (`reserved`), blocks the building footprint (`blocked`, `structure_cells`) and
keeps a ring free of rocks (`keep_clear`). The window shape includes the building's headroom and the platform's posts. F3 shows
both plots. Placeholders for both are drawn by `Terrarium._draw_plot_placeholders` until art exists.


Later obstacles (plant pots, decorations) go through `IslandMap.can_block` and `set_blocked`, and are avoided the same way.

## The home building

`content/building/home.json` defines it; no code changes are needed to edit it (the file has a `_readme`). The `Home` autoload
(`scripts/autoload/home.gd`) holds the state and the rules; `HomeBuilding` (`scripts/home_building.gd`) draws it; the book (`BookPanel`, `scripts/ui/book_panel.gd`, content in `content/ui/book.json`) is what opens when the building is clicked.

- **Stages** form ONE line (tent, cabin, cottage, tower house): each stage lists `next` (the one after it), `requires`
  (counts the island must have: `weeds`, `creatures`, `residents`), `cost` (money, spent when construction starts),
  `build_hours`, `looks` and `layers`. `Home.start(id, look)` pays and starts; `Home.can_start` checks everything. **Looks** are visual only: a stage lists two or more `{id, name, frame}` (frames of the sheet) and the player picks one in a window (`UpgradePicker`) when pressing Upgrade; the choice is saved (`Home.looks`) and changes no number. The sheet id (`sheet` in `home.json`) can later be pointed at another sheet with the same frame order (skins). Old saves' branch stages (fishing hut, workshop, lighthouse) become the B looks of cabin and cottage (`Home.LEGACY_STAGES`). Every upgradable building is meant to use this same flow: one Upgrade button with a price, the look window when there is a choice.
- **Upgrades cost money and have requirements** (all must hold, all shown in the home panel as [x]/[ ] lines; a disabled Upgrade button's
  tooltip lists what is missing, `Home.blockers`): counts (`weeds`, `creatures`, `residents`), `hours_since_upgrade` (play time since the
  last construction finished, `Home.since_upgrade`) and `flags` (special flags set by events: `first_sale` on the first sale,
  `busy_shop` after `Tuning.BUSY_SHOP_UNITS` units sold; labels in the top-level `flags` of `home.json`; `Home.set_flag`). Flags,
  `since_upgrade` and `Economy.units_sold` are saved.
- **Stage perks**: `storage_cap` (the store's cap) and `carry_bonus` (added to every resident's carry capacity, clamped to
  `Tuning.CARRY_HARD_MAX`). The panel shows the current perks and what each next stage adds.
- **Construction time is real play time**: `Terrarium._on_tick` calls `Home.advance(real)` with the tick length clamped to 5 s. It is not
  multiplied by the game-speed button, it keeps counting while the window is minimised, and it never counts while the game is closed
  (offline catch-up does not call it). Progress is saved.
- **One footprint, one canvas**: every stage stands on the 4x4 plot and shares a canvas of `canvas: [w, h]` from the data. Pivot =
  (w/2, h-32), sort line = the pivot line (see "Drawing order"). `h` may be raised later (the window outline and click area follow it); keep it a power of two.
- **Layers**: a stage draws its `layers` in order: `body`, plus extras such as `windows` (`"when": "night"`) or an `animated` chimney `smoke`.
  Layer art sheet ids are `home.<stage>` (body) and `home.<stage>.<layer>`; with no art a code-drawn placeholder is used. While building,
  `home.construction` (or a scaffold placeholder) is shown. Animated layers stay still when Motion is Off.
- **Working tiles** (`layout` in `home.json`, a default for every stage and an optional override per stage; offsets from the plot corner): the **door** (a wall cell on the south-east face) with the **delivery point** in front of it (where residents hand in goods, `IslandMap.entrance`); the **counter** (the shop window, a wall cell on the south-west face) with the **serving spot** in front of it and 2 or 3 **waiting spots** along the same row. `IslandMap.set_layout` turns them into cells (the current stage's, set by `Terrarium._apply_home_layout`); F3 shows them (door red, counter blue, delivery yellow, serving "S", waiting 1-3). `tools/check_generation` checks they are walkable and reachable on 500 islands.
- **Shop layers**: `shop` (static window and counter) and `shop_awning` (an animated overlay) are layers like any other: art ids `home.<stage>.shop` and `home.<stage>.shop_awning`.
- **Debug panel** (F10, or the Debug button on the home panel): skip 1 min / 10 min / 1 h, complete now, set any stage, reset, and the economy, shop and visitor controls.
- **Saving**: the save has a `home` object (`stage`, `building`, `progress`); a save without it starts at the start stage.

## Bus, visitors and residents

`Visits` (autoload, `scripts/autoload/visits.gd`) runs it from Terrarium's tick. The bus keeps a **timetable on the game clock**
(`Tuning.BUS_MORNING_FRACTION` 0.32, about 07:40, and `BUS_EVENING_FRACTION` 0.78, about 18:40; the other numbers are in `Tuning` too:
`VISIT_*`, `BUS_*`, `CANDIDATE_CHANCE`, `MAX_RESIDENTS`). It follows the clock speed and the debug clock, a jump serves only the latest due bus,
and nothing runs while the game is closed (the first tick after launch only notes which bus is due, so none appears at once).

- A visit: `Bus` (`scripts/bus.gd`) slides in to hover past the dock platform's end. The **morning bus** unloads 1-3 passengers (`Person`,
  `scripts/visitor.gd`) one by one and leaves as soon as the last is off. They stay on the island all day (wandering, or shopping first,
  see "The shop"). The **evening bus** brings nobody: every visitor walks to the dock and boards, residents who were asked to leave go with
  it, and it leaves when they are aboard (after 150 s it calls them back, 30 s later it leaves regardless). It is drawn in front of everything
  (`z_index` 100) and only exists during a visit. A visitor who finishes shopping keeps wandering until the evening bus.
- **One candidate at a time**: if nobody waits, the first passenger may be a candidate (`Tuning.CANDIDATE_CHANCE`), also when the island
  is full. They walk to the home's door and wait, as long as it takes, with a "!" bubble. While one waits, every passenger is just a
  visitor. Click them for the **candidate card** (portrait, job, three favourite activities, description, headcount):
  **Invite**, **Decline**, **Keep waiting**.
- **Who is offered**: the pool entries who do not live here, are not waiting, are not on cooldown and whose `arrival` requirements the island
  meets (same keys as a stage's `requires`: weeds, creatures, residents, flags, hours_since_upgrade). The pick is weighted by the entry's
  `weight` (default 1), doubled when nobody on the island has their job yet, and uses a generator seeded by island seed + bus count
  (`Visits.bus_count`, saved; only morning buses count), so the same island gives the same offers.
- **Resident cap**: each home stage has `resident_cap` (tent 2, cabin 4, cottage 6, tower house 8; houses add their beds; never more than
  `Tuning.MAX_RESIDENTS` = 8). Miso counts as one and cannot be asked to leave. When full, Invite asks who moves out (then a second
  confirmation); that person leaves at once.
- **Declined or moved out**: that person is not offered again until `Tuning.CANDIDATE_RETURN_BUSES` (3) more mornings have come
  (`Residents.declined`, saved).
- **Ask to leave** (residents list, R): click, then confirm. The resident is marked and walks to the dock when the evening bus arrives
  (`Residents.release_asked`); what they carry goes into the store. "Stay" cancels while they are marked.
- **Window outline**: only while the bus is out, `IslandMap.set_visit_points` widens the visible/clickable outline over the bus lane (inside the
  window); `bounds` is untouched so the island never shifts. `Terrarium.hull_changed()` makes the click-through shape rebuild.
- **Saving**: `visits` holds the bus count and the waiting candidate (name, hue, archetype). A visit in progress is not saved.
- A welcomed candidate is handed to `Residents.adopt` and lives on as a resident (see "Residents").
- **Debug** (F10 panel): morning bus, bus with candidate, evening bus, jump to next bus (moves the clock), clear people, add a resident (random or one of each).

## The shop

The only income. `Shop` (autoload, `scripts/autoload/shop.gd`); visitor types are data (`content/visitors/visitors.json`: weight and a coin
budget range). Visitors never go inside the building and never use the residents' indoor state.

1. The bus drops visitors; each is rolled once (`Shop.roll_visitor`): a type, a budget, and whether they feel like buying
   (`Tuning.purchase_chance(appeal)`: 0.6 x (1 + 0.5 x island appeal), at most 0.95; needs at least one unit's price in budget).
2. A buyer walks to the shop window. One is served at a time at the serving spot; as many as there are waiting spots (2 or 3, from the stage's
   layout) wait in line. Anyone else wanders for `SHOP_RETRY_WAIT` game seconds and tries once more (`SHOP_RETRIES`), then gives up.
3. At the counter: the buy pose for `BUY_SECONDS`, then 1 to `BUY_UNITS_MAX` units (limited by budget and stock) at the one price
   `UNIT_PRICE`. Stock goes down, money goes up, a coin indicator shows and the visitor leaves with a bag (`props.bag`, placeholder drawn).
4. No stock: a shrug ("?"), and they just wander. Stock is checked on joining and again at the counter.
5. Clicking the shop window shows the stock readout (a toast); the money counter is in the dock bar.

Everything is event driven (a walk ending, a timer). Island appeal (service workers on duty) only raises the purchase chance. F10 > Debug shows
the queue and the totals, and "Visitors always buy" forces every visitor to buy.

## Day and night

`TimeSystem` keeps the day as a fraction (0 = midnight, 0.25 = dawn, 0.5 = noon, 0.75 = dusk).

- **Length**: the HUD clock button cycles 10-minute, **20-minute (default)**, 40-minute and 1-hour days (real minutes at 1x speed), or
  **Real clock**, where the day fraction follows the computer's local time (the speed button then only speeds up growth). The choice is a
  preference (`Settings.clock_mode`, in `settings.cfg`), not part of the save. Weed growth and spawning run on game seconds, so day
  length does not change how fast the island grows.
- **Periods and events**: `period()` is night / dawn / daytime / dusk (derived from the same daylight curve as `is_night()`). Signals:
  `period_changed(period)` and `event_fired("midnight" | "dawn" | "noon" | "dusk")`, checked twice a second, also after a jump (debug or
  offline catch-up, where the clock advances in steps and the real clock re-syncs afterwards). Today's listeners: residents re-plan when the
  period changes (night owls get up at dusk, others go to rest), the home building's night layers, the clock label.
- **Light**: `Main.SKY` is a table of colour stops along the day (island tint and window background): rosy dawn, white noon, orange dusk,
  purple twilight, blue night; colours blend smoothly and the tint refreshes every `TINT_TICK` seconds. The player's lamp dial still lifts
  the island's tint towards white. Weeds, creatures and fish keep using `daylight()` / `is_night()`.
- **Debug** (F10 panel): Dawn / Noon / Dusk / Midnight, +1 hour, +6 hours, freeze the clock.

## Drawing order

Everything on the island that moves or stands is y-sorted together (`Terrarium._entities`), by the **y of its node position**, which is the
pivot, the centre of its footprint. For a 1x1 thing that is the usual "lower on screen = in front". For an object that covers several
tiles (the home building, 4x4) the bottom corner of the diamond would be the wrong line: the entrance row in front of the door sits
higher on screen than that corner but is in front of the building. The rule: **a character is in front of a big object when it is
past its front edge on either axis (south-west or south-east side), and behind when it is beside or behind it.** Sorting the object at
its footprint centre line gives exactly that, so big objects stand at the centre of their footprint and sort there. The bus is the
exception: it is always in front of everything (`z_index`).

## Residents

Everyone who lives on the island is a `Resident` (`scripts/resident.gd`): every `Person` (`scripts/person.gd`) who moved in. The base class is the shared interface: name, archetype, `hit_test`, `clicked`, `react`,
`status_text`, `get_state`/`set_state`. The `Residents` autoload (`scripts/autoload/residents.gd`) is the registry: who lives here, who was
clicked , what to save. The **Residents panel** (R, or the HUD button) lists everyone with what they are doing.

- **Activities, jobs and the pool are data** (see JOBS_GUIDE.md): `activities.json` (anything anyone does in free time; produces nothing),
  `jobs.json` (resource jobs yield units, service jobs add to the hidden island appeal) and `residents.json` (the starting resident, and the pool of
  people who can move in: sheet, one job, chronotype, activity preferences, tags). A resident's day is event driven: rest outside their
  chronotype hours, otherwise job cycle or activity by `Tuning.WORK_SHARE_*`, mood and time of day. Indoor activities fade the resident out
  at the door and back in afterwards. Fishing is an ordinary job.
- **Looks** (each pool entry names one): each person has a `look`, one of the `people.<look>.*` sprite sheets (see ART_GUIDE.md). A
  candidate wears their pool entry's look, a plain visitor gets one nobody has yet when one is free. Saved as `look`; old saves get one from the name.
- **A new resident** is a welcomed candidate (a pool person who does not live here yet; their job and description are in the prompt) or a debug add.
- **Saving**: the save has a `residents` object (`people`: id, name, hue, archetype (the entry id), position, carry, sleep offsets; `next_id`). Miso is saved like everyone else; a save without him gets him back.
- Cost: nothing runs per frame for a resident who is standing; a walking one repaints while it moves.

## Island shape

The island is a blob of land cells on a `Tuning.GRID` x `Tuning.GRID` (32) mask, `1` = land, `0` = open sky.
`IslandShape.generate(seed)` builds it: an ellipse of the wanted area, a noisy coastline, a few cellular-automata smoothing passes,
only the largest connected region kept, holes filled. It retries until the land count is within `Tuning.LAND_MIN..LAND_MAX` and a
both plots (home and dock, see below) fit. A shape that nearly fits is repaired (`IslandPlots.ensure`). The mask is stored in the save (`terrarium.land`), so later tuning changes cannot reshape
an existing island; a save without one regenerates the mask from its seed.

Everything asks `Terrarium.is_land(c)` (or `map.is_walkable(c)`: land and not blocked). Nothing spawns on sky, reserved or blocked cells.

**Tile size (16 px).** A tile is a 16x8 px diamond (`Tuning.TILE_SIZE`; it was 32 before). The grid is 32x32 and the land count 320-520
cells, so the island keeps the same size on screen as with 32 px tiles and has four times the cells; the window grid doubled
(25 x 21 tiles, still 400x336 px). People, the cat, effects, wind speed and the window allowances keep their pixel size and use
`Tuning.FIXED_SCALE`; weeds, sway, the building and the cliff band follow the tile (`Tuning.TILE_SCALE`). Distances counted in cells doubled
(plot gap 6, dock 3x5 (3 wide, 5 long), fishing spot gap 8, cat wander radius 6, weed spread radius 4, combination radius 2, `Wind.TOUCH_REACH` 3). The home building is
still a 4x4-tile footprint, so it is half its old size on screen (canvas 64x64). Weeds: the initial and maximum counts are the same numbers as before (the per-tile fractions are a quarter, since there are four times the tiles),
each weed half the size, so the island is sparser; raise `MAX_WEEDS_FRAC` and the `INITIAL_*_FRAC` values to taste (it costs drawing time).
The code-drawn home building is written for 32 px tiles and drawn scaled by `TILE_SIZE / 32`. The save version went to 7 (a 16 px island's
mask does not fit an old save).
`IslandMap.blocked` is the shared obstacle layer (rocks use it; the home building, pots and decorations can too) via `set_blocked`.

**Cliff edges:** each tile is classified by which neighbours are sky (`IslandMap.piece_for`: interior, edge_*, corner_*, strip_*,
peninsula_*, islet, inner_*). Placeholder art draws cliff faces on the two front sides, a grass lip, strata and a hanging rock cone with
roots. The tiles are cells of `art/tiles/tiles_atlas.png` (`ART_GUIDE.md`); a blank or missing cell falls back to the placeholder.

**Layout:** the island node is scaled and centred so its outline fills the window (`ISLAND_SCALE_MIN/MAX`); the dock hangs from the rock
tip. `Terrarium.layout_changed` tells the HUD and the window shape to update.


## Diagonal edges

The mask stays whole cells and the source of truth; diagonal pieces are derived from it (nothing is
saved). A convex corner piece (`corner_s/e/w/n`) becomes a diagonal (`diag_s/e/w/n`) when a
neighbouring cell along the staircase (table `IslandMap.DIAGONALS`) has the same corner piece, so a
lone corner stays square. A diagonal cell is cut across its own diagonal and keeps a half-diamond of
land. On this isometric grid that appears as a flat horizontal cliff (`diag_s`, `diag_n`) or a
straight vertical edge seen edge-on (`diag_e`, `diag_w`).

- **Choice of autotiling:** a neighbour lookup table, not Godot's terrain system. The pieces are a
  pure function of the mask, the table is five readable lines, and nothing needs the editor.
- **Movement rule:** `IslandMap.land_at(p)` / `walkable_at(p)` test an exact screen point, with the
  cut-away half of a diagonal cell counted as sky. Path waypoints use `anchor(c)` (the middle of the
  land half), line-of-sight smoothing (`segment_clear`) checks the real shape with a small margin,
  and spawning, wandering and fishing all use the same two functions. New weeds and obstacles are
  not put on diagonal cells (`is_free_for_weed`, `can_block`); weeds already saved there are drawn
  at the anchor.
- **Fishing:** a vertical diagonal cliff is fishable facing outward (diag_e faces right, diag_w
  left). A flat diagonal is tried too, but the line test usually rejects it (neighbouring land is in
  the way), so it is rare. The line must hang over empty sky on every sample.
- **Underside:** the hanging rock is drawn from `IslandMap.front_edges`, the outline of the union of
  the true cell shapes, so it follows diagonals, steps and straight cliffs with no gaps.
- **Generator:** `IslandShape.tidy` removes one-cell spikes and fills one-cell gaps and channels.
- **Plots:** neither the home plot nor the dock approach ever contains a diagonal piece.

## Art pipeline

All sprites are PNG sheets under `art/<folder>/`, listed in `art/sprites.json` (id -> file, frame size, frame count,
columns, fps, loop, pivot, optional names/symmetry/margin). `Art.sheet(id)` returns the sheet or `null`; every drawing
site does `if not Art.draw(...): <placeholder code>`, so a missing file, a wrong size (one logged warning, `Art:`),
or an unlisted sheet falls back to the built-in drawing for that asset only. `Art` reads the PNG straight from disk
when it can (F6 reloads manifest and images while the game runs) and through the importer otherwise (exports).

- Sheets: `tiles.atlas`, `weeds.sheet` (all weed types), `grass.flower|rock`, `creatures.<species>`,
  `effects.heart|sparkle|drop|cloud`, `fish.pop`, `icons.*` (not shown yet), `ui.panel` (nine-patch). `tiles.underside` is optional.
- Placeholders are the old code drawing, rendered by `tools/make_placeholders.gd` (frame size and pivot are measured from the drawing).
  `Weed.bare` and `Creature.bare` exist only for that tool (no night glow, no ground shadow, no brain).
- What stays in code even with art: firefly night glow, creature hop, shadow and "z z",
  the fishing line, effect fade and motion.
- Sway: the wind shader works on any art. The vertex origin is the node origin, so the pivot must be the base. A sprite
  is a 4-vertex quad, so it leans as one piece (the code-drawn placeholders bend at more points).
- Pixel settings: nearest filter, no mipmaps, lossless import, `snap_2d_*` on, stretch mode `canvas_items` with
  `scale_mode = integer`, base window 960x820, window scale 1x/2x/3x (`Settings.window_scale`, only sizes that fit the screen).
- F3 (`DebugOverlay`): tile outlines, diagonal cuts, walkable and blocked cells, sprite pivots, home and dock plots.
- Not done by design: the hanging rock stays procedural unless `tiles.underside` is listed (one image cannot follow every
  island's outline); edge tiles are one image per piece, so the per-cell checker shade of placeholder edge tiles is gone.

## Save file

`user://terrarium_save.json`, `version` = `Tuning.SAVE_VERSION` (currently 10; older saves are not converted). It stores:
- `terrarium`: the island seed **and land mask**, spawn counters, weeds/critters, decorations, combination progress;
- `residents`: the people who live here (id, name, hue, archetype, position), `next_id`, and the `next_id`;
- `home`: the home building (`stage`, `building`, construction `progress` in play seconds);
- `visits`: the bus count and the waiting candidate (name, hue, archetype);
- `economy` (`stock`, `money`), `time` (day fraction, day count, speed, lamp), `journal`, `window_pos` and a `saved_at` timestamp.
The day-length and window-size settings are preferences in `user://settings.cfg`, not in the save. The version history is at the top of
`scripts/autoload/save_system.gd`.

**Old saves** are not converted. A save from an older version shows a message ("...cannot be loaded, so a new game was started") and a fresh
game starts; the next save replaces the file. Unreadable saves and saves from a newer game are archived next to the save
(`terrarium_save.<tag>.bak.json`), ignored, and a new island starts, with a message.

`tools/check_generation.tscn` checks island generation (500 seeds). Test scripts must always point `SaveSystem.path` at a test file.

To change the format: bump `SAVE_VERSION` and add a note to the history in `scripts/autoload/save_system.gd`.

## Performance

`tools/benchmark.tscn` (F6, or `godot --path . res://tools/benchmark.tscn -- label=after`) runs the real game scene on a fixed seed for 20 s
in normal motion and with Motion Off, with saving redirected to a test file and the bus switched off. It prints and writes
`user://benchmark_<label>.txt`. The honest proxy for CPU is **frames drawn per second** (the window draws only when something changed).
To compare with before this work, run it in `..\desktop-terrarium-baseline` (a checkout of the commit before the home/plots work) with
`label=before`, then here with `label=after`, and paste the two tables below.

What the new features add at rest: the home building wakes a timer every 2 s (4 times a second only while an animated layer such as
chimney smoke is showing and Motion is not Off) and repaints only when something changed; residents standing still cost nothing and walking ones
repaint while they move; `Visits` and `Home` run a few lines of arithmetic on the existing 0.5 s tick; the bus exists only during a visit.


### Performance pass after the 16 px tiles (analysis; not measured)

Four times the cells made these things cost more, and each has been bounded (nothing measured, I could not run Godot):
- **Path smoothing** (`IslandMap.find_path`) tried every later waypoint, so a long walk was quadratic and its straight-line test samples twice as often.
  It now looks at most `SMOOTH_LOOKAHEAD` (14) waypoints ahead and samples every 6 px. This was the likeliest cause of hitches when someone sets off.
- **Weed and decoration counts** were returned to the old absolute numbers (every weed is an extra canvas item, drawn on every frame the window updates).
- **The island's back-to-front order** is sorted once per layout, not on every repaint; hovering over bare ground no longer repaints the island.
- A bug fixed on the way: weeds that count as a pair for a discovery now use the same radius (`Tuning.COMBO_RADIUS`) as the placement check.
What still costs more than at 32 px: about 400 terrain tile draws and about twice as many cliff facets are re-submitted on every frame the window draws
(they are a single canvas item, so only the command count grows). If idle CPU is still too high, the next step is to bake the terrain into one texture.
### Cost of the island/economy phases (analysis; not measured)

I could not run Godot while writing these phases, so this is what the code does, not benchmark numbers. Run `tools/benchmark.tscn` before
and after (see above) to get real ones. Everything added is event driven; nothing polls per frame while the island is at rest:

- **Economy**: signals only when stock, money or the fill level changes (`stock_fill_changed` carries a level, so UI that cares about
  thresholds is told once per level, not per unit). `jobs_paused` is a boolean, not a scan.
- **Carrying and delivery**: a resident's cycle ends in one function call; the sack is part of their own redraw. Delivery is a short walk and a
  timer, no entering the building.
- **Shop and visitors**: one visitor is served at a time; waiting uses the existing walk and wait timers; the roll for each visitor is a few
  random numbers when they step off the bus. Nothing runs between buses.
- **Island appeal**: recomputed only when a service worker goes on or off duty (`appeal_changed`).
- **Home panel / residents list**: refresh on a 3-5 s timer and only while visible; hidden panels cost nothing. Candidate offers use a
  generator seeded once per bus.
- **Panels fitting the window**: two layout calls when a panel opens or its content changes size.
- **Offline**: one pass over the residents at launch (closed form).
- **Upgrades**: `Home.advance` adds to one float per 0.5 s tick; flags are set from the `Shop.sale` path.

## Roadmap (this is the current plan)

1. Auto-populated island, placement behind a flag - done.
2. Cat character with a state machine and swappable art slots - done (later replaced: Miso is an ordinary resident on a character sheet).
3. Fishing off the island edge and a fish resource (fish types as data) - done.
4. The windmill was tried and removed (see item 5).
5. Structured islands with a home plot and a dock, the growing home building, the bus with visitors and new residents, the resident
   framework (cat included), the day/night cycle with events, save version 5 - written; waiting for real art and playtesting.
6. Ideas not started: building perks (a growth multiplier hook exists in `Terrarium._sim_step`), more archetypes and activities,
   bus schedule tied to the time of day, dawn/dusk events driving more of the island.

## Profiling: before vs after the production-jobs work
`tools/benchmark.tscn`, seed 4242, 20 s per mode, rendered window, nobody invited, no bus. Before = commit d935b56.

| mode | | frames drawn/s | process ms | draw calls | objects | nodes | static MB | video MB |
|---|---|---|---|---|---|---|---|---|
| normal | before | 24.0 | 4.41 | 185 | 791 | 304 | 84.7 | 11.9 |
| normal | after | 24.0 | 4.42 | 234 | 831 | 344 | 88.7 | 11.9 |
| reduce-motion | before | 12.0 | 4.69 | 191 | 772 | 308 | 84.7 | 11.9 |
| reduce-motion | after | 9.3 | 4.35 | 240 | 824 | 346 | 89.1 | 12.2 |

Idle cost is unchanged: the redraw rate is the same (reduce-motion draws even less often), and everything new is event-driven
(one weed timer, bee timers that stop when hidden or Motion is Off). The extra ~50 draw calls and 40 nodes are the lanterns,
the denser weed target and the new objects. Worksites and their bees are only added when a resident needs them.

## Saves and debug tools (production jobs)
- Save version 8 (7 before). No migration: an older save shows "cannot be loaded" and a fresh game starts. Saved: worksites
  (crops, hive fill), weeds (stage, age), litter, lanterns, the regrowth timer. Occupancy is rebuilt on load, never saved.
  Gardener and sweeper claims are not saved (they pick a new target).
- F3 overlay: occupancy colours (weed green, decor grey, crop yellow, worksite orange, lantern gold, litter brown), tag
  letters, and under the mouse the tile's occupant, tags and `can_place` reason for every worksite object; also weeds vs target.
- F10 home panel, Debug section: force regrowth, set the weed target (-2/+2/auto), spawn a weed of a chosen type and stage (random tile or click a tile), set a weed's stage, force a growth step, weed counts per type and stage, add/clear litter, place/remove test plots and hives,
  add three farmers/beekeepers (clustering and no-room tests), add a gardener or sweeper, run gardener and sweeper x10.
- F11 starts a brand-new game (deletes the save and restarts). `tools/delete_save.ps1` deletes it from outside.


## Market stall, kiosk stock and the shopkeeper (Phase 5)

- The main building has no counter window any more. Selling happens at the **market stall**, a placeable building (Build page of the book, or F10 > Build stall now). Its access tiles come from the placeable data: a serving tile and three waiting tiles in front, a stand tile behind the counter for the keeper.
- **Kiosk** (`scripts/autoload/kiosk.gd`): the stall's own shelf (cap = the placeable's `stock_cap`). Visitors buy from the shelf; **Dirk** (a building resident: not in the pool, not counted towards the resident cap, cannot be asked to leave, sleeps inside the main building) carries units from the store to the shelf on a restock trip when it falls to `Tuning.KIOSK_RESTOCK_FRACTION` of its cap. States: none, open, restocking, closed, sold_out, asleep; a sign on the stall shows closed, back soon and sold out. Event driven: no timers of its own.
- **Customers**: wait in line up to `Tuning.SHOP_PATIENCE` for a closed or restocking stall, then wander off unhappy with a bubble. Sold out or asleep: no queue. With no stall at all a buying visitor shows a purchase bubble (`NOSTALL_BUBBLE_COUNT` times per visit, `NOSTALL_BUBBLE_REPEAT` apart).
- **Bubbles** (`scripts/bubbles.gd`): a pool of at most `Tuning.BUBBLE_CAP` sprites from one atlas and one coalescing timer that runs only while a bubble is visible.
- Save version 13: `kiosk` (shelf, earnings today); the stall is in `placed`, Dirk in `residents`.

- Work objects (Phase 6): placed by the player from the Residents page (Place with a ghost, or Auto place); owed objects are derived, objects stay when their owner leaves (spares) and are taken over by the next resident with that job. Save version 14.

## Phase 7: the workshop and Markus
- The workshop is a placeable building (`workshop` in `placeables.json`, 3x2, stand tile behind it). Its keeper Markus is a building resident (`building_residents.markus`, job `building`, kind `builder`), like Dirk: not counted, cannot leave.
- Everything the player places while a workshop exists is BUILT by Markus: decorations (bought in the workshop's Catalogue page) and work objects (Place / Auto place). The ghost picks the spot and pays; the order goes into `Workshop.jobs`, the tiles are reserved (`Occ.PENDING`, so nothing else can go there; a "to be built" marker shows the footprint) and Markus walks to the spots one by one and works `Tuning.BUILD_SECONDS` at each. Without a workshop work objects are placed instantly and decorations cannot be bought.
- Orders can be cancelled (full refund). If a spot is invalid when Markus arrives the order is refunded and a toast says why. Markus asleep: orders wait.
- Island page (workshop chapter): Move (ghost, free) and Put away (half the price back, `Tuning.REFUND_FRACTION`) for decorations; Put away for spare work objects. Markus does the work. A move whose new spot fails puts the object back. Moving to a tile that overlaps the old footprint is refused (the old tiles still count as occupied).
- Event driven: no timers or polling in `Workshop`; Markus's wait is the same one-shot timer the other residents use. Save version 15 (the queue is saved; removal/move orders find their object again by tile).
- Placeholder art to redraw: `art/buildings/spr_workshop.png` (done, 48x48), `art/ui/book_icon_workshop.png`, `art/characters/spr_Markus.png` (copy of Barry's). `tools/make_workshop_placeholders.gd` never overwrites.

## Phase 8: onboarding hints
- All hint data is in `content/ui/hints.json` (id, trigger, text of at most about four words, icon, who speaks, target to pulse, optional `requires`). The game fires triggers: `Hints.fire("start" | "book_open" | "no_stall" | "stall_placed" | "first_sale" | "candidate" | "owed" | "upgrade" | "workshop", ctx)`; "upgrade" is checked when money or the building changes.
- A hint is a small `HintBubble` (child of the speaking character, drawn once, no `_process`) plus a soft pulse on the target's `self_modulate` (the building, the stall, the workshop, or the book's right arrow and then the stall's Place button). The pulse is a looping tween that exists only while the hint is up and stops when the target is clicked or after `Tuning.HINT_SECONDS`; with Motion: Off it is a steady tint instead.
- One at a time; `Tuning.HINT_COOLDOWN` real seconds between hints; at most 3 queued. Never modal, never blocks input. Both timers are one-shot SceneTreeTimers.
- The seen list and the on/off switch live in the settings file (`[hints]` in `user://settings.cfg`), not the game save: no save version bump, and a new island does not repeat them. Dock buttons: "Hints: On/Off" and "Replay hints". Tests never write settings (they use their own save path).

## Phase 9: seasons and weather
- `Seasons` autoload, data in `content/world/seasons.json`. Season from the real date (Settings: Season Auto or fixed, North/South); weather picked per block of real time (`Tuning.WEATHER_BLOCK_HOURS`) from a hash of (island seed, date, block) with the season's weights, so nothing is saved. Snow only in winter (rain elsewhere). Settings: Weather On/Off. Cosmetic only.
- Effects: a tint multiplier on the day/night tint (crossfaded for `Tuning.WEATHER_FADE` s after a change; `mix_changed` fires only during that), a multiplier on the wind's sway, a stepped palette swap of the greens (`shaders/season.gdshaderinc`, used by the ground material on the Terrarium node and by the sway shader of weeds and grass) and ONE `WeatherFx` CPUParticles2D (at most `Tuning.WEATHER_MAX_PARTICLES`, not emitting and invisible unless it rains or snows, off with Motion: Off where the weather tint stands in).
- Evaluated at launch and on one hourly timer (`Tuning.SEASON_CHECK_SECONDS`); no per-frame work. Debug (F10, Seasons tab): season and weather overrides, date +1/+7/+30 days, readout with the hash.
- Seasonal art hooks: `"season"` on placeable overlays, `"when": "<season>"` on main building layers. See ART_GUIDE.md.


## Performance report, end of Phase 10 (seasons and weather, placement, stall, workshop, hints)
Measured 2026-12-13 with `tools/benchmark.tscn` (rendered window, seed 4242, 20 s per mode, bus off, test save path) on the dev machine
(RTX 4070, Godot 4.7.2, OpenGL compatibility). The Godot editor was open in the background, so absolute `process ms` is higher than in
older tables; compare rows of the same table only. `benchmark.gd` now takes `weather_off`, `rain` and `snow` after `--`.

| run | mode | frames drawn/s | process ms | draw calls | objects | nodes | static MB | video MB |
|---|---|---|---|---|---|---|---|---|
| weather off | normal | 24.0 | 10.83 | 245 | 854 | 590 | 103.7 | 30.0 |
| weather off | reduce-motion | 12.0 | 10.56 | 244 | 820 | 590 | 103.7 | 30.0 |
| weather auto (clear today) | normal | 24.0 | 10.89 | 245 | 855 | 590 | 103.7 | 30.0 |
| weather auto (clear today) | reduce-motion | 12.0 | 10.46 | 244 | 820 | 590 | 103.7 | 30.0 |
| forced rain | normal | 24.0 | 11.24 | 246 | 856 | 590 | 103.8 | 30.0 |
| forced rain | reduce-motion | 12.0 | 10.12 | 244 | 820 | 590 | 103.8 | 30.0 |
| forced snow | normal | 24.0 | 11.57 | 245 | 856 | 590 | 103.7 | 30.0 |
| forced snow | reduce-motion | 12.0 | 10.74 | 244 | 820 | 590 | 103.7 | 30.0 |

Against the last recorded table (commit d935b56, "after" rows, other machine state): frames drawn/s unchanged (24 / 12), draw calls 234 -> 245,
objects 831 -> 855, **nodes 344 -> 590**, static memory 88.7 -> 103.7 MB, **video memory 11.9 -> 30.0 MB**, process ms 4.4 -> about 10.8.
The old `desktop-terrarium-baseline` checkout is from an even earlier commit and cannot run without a fresh import, so it was not used.

What this says:
- **Weather costs nothing measurable at rest.** Clear, rain and snow differ by about 0.5 ms of process time per drawn frame, which is inside the
  run-to-run noise (the two weather-off runs differ by 0.5 ms themselves). Rain adds one draw call (the particle emitter). With Motion Off there
  is no emitter at all and the numbers match the clear case. The redraw rate (24 / 12 per second) does not change with weather.
- **Reduce motion still halves the redraw rate**, with and without weather.
- **Not explained, flagged:** process ms per frame has roughly doubled since d935b56, and video memory is 2.5x. Nodes rose by 246 (workshop, stall,
  Dirk, Markus, bubbles pool, hints, particles, debug panel tabs, book). I could not tell machine state (editor open) from a real regression with
  these tools. Suggested next step if you care: close the editor, rerun, and if it is still ~10 ms, bisect with the benchmark across the Phase 5-9 commits.
  The video memory rise is probably the new atlases (stall, workshop, decorations, weather palette textures); not itemised.
- Headless script-cost profile (`tools/profile_idle.tscn`, 30 fps pinned, no drawing) was run for weather off, rain and auto. The numbers are too
  noisy to read a weather effect from: the empty island alone swings between 10 and 20 ms per second between runs and some differences come out
  negative. The only stable figure is the chicken micro-benchmark: 67-112 us per chicken per real second (about 0.01% of a core).

New timers since the last report (all event-driven or slow): one hourly `Seasons` check (`Tuning.SEASON_CHECK_SECONDS`), a crossfade Tween
only for `Tuning.WEATHER_FADE` s after a weather change, the hint cooldown and hint lifetime as one-shot SceneTreeTimers, one coalescing book
refresh Timer (runs only while a bubble or the book is visible), Markus's one-shot waits. No per-frame polling was added.
GPU load was not measured separately (no profiler capture); draw calls and video memory above are the proxy.


## UI / flow overhaul: final performance report (Phases 2-7)

Windowed `tools/benchmark.tscn`, 3 s settle, nobody interacting, editor possibly open.

| point | mode | frames drawn/s | process ms | draw calls | nodes | static MB | video MB |
| --- | --- | --- | --- | --- | --- | --- | --- |
| before (end of Phase 10) | normal | 24.0 | ~10.8 | 245 | 590 | 103.7 | 30.0 |
| before (end of Phase 10) | reduce motion | 12.0 | ~10.5 | 244 | 590 | 103.7 | 30.0 |
| after (Phase 7) | normal | 25.1 | 9.3 | 245 | 601 | 102.5 | 19.4 |
| after (Phase 7) | reduce motion | 12.0 | 9.8 | 245 | 601 | 102.5 | 19.4 |

- Redraw rates are unchanged (24 / 12 per second); reduce motion still halves them.
- Nodes +11 (the edit-mode node, its dim, the undo bubble and the new `Residents.fresh` data are not nodes; the rest is not itemised). Draw calls are unchanged.
- The book pages (grid, card, workshop list, building list) exist only while the book is open and are freed on close; no new timers, no per-frame work. Edit mode adds one full-window dim and raises the affected nodes only while active.
- Process ms moves 7-10 between runs on this machine (editor open or not); treat differences under 3 ms as noise.
- Save version 17. Old saves show the old-version message and start fresh (no migration code, as required).
- Click paths (before -> after): place a building 3 -> 2, place a work object 3 -> 2, ask to leave 4 -> 5, see a resident 2 -> 3; the rest unchanged.
