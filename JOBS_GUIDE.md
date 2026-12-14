# Jobs, activities and residents

Everything here is data in `content/residents/`; adding to it needs no code (except a brand-new kind of *spot*, see the end).

| File | What it holds |
|---|---|
| `activities.json` | ACTIVITIES: things **anyone** can do in free time. They produce nothing. |
| `jobs.json` | JOBS: what a resident does for a living. Each resident has exactly **one**. |
| `residents.json` | Miso (the starting resident) and the **pool** of people who can move in (sheet, job, preferences, ...). |

## The idea in four lines

- A resident works while awake and **sleeps inside** the building between bedtime and wake time. Their chronotype (`day`, `night`,
  `any` = flexible) sets the base times (`Tuning.SLEEP_SCHEDULE`: day 22:00-06:30, night 05:30-17:00, any 01:30-09:00); each resident
  also has a stored bed offset (+-45 min) and wake offset (+-30 min), plus an optional daily jitter (`Tuning.SLEEP_DAILY_JITTER`).
  Bedtime never interrupts: the current action ends, they hand in what they carry, walk to the door and go in. While the home is
  under construction (or if there is no door or way to it) they sleep outdoors beside the door instead. The home's windows can be
  shown by who is inside: layer `when` `"lit"` (someone awake inside, not full daylight), `"dark"`, `"asleep"`, optionally with a
  `resident` pool id. On launch everyone is placed in bed or up by the clock, with no walk simulated. Debug: F10 > Debug > time of day.
- Between tasks they choose **job cycle or activity**: the chance of a job cycle is `Tuning.WORK_SHARE_BASE` x time of day x mood.
- **Activities** are chosen from the resident's own preference weights, times the activity's suitability for the time of day, times mood
  (happy residents lean to lively activities, low ones to calm ones). The player never assigns anything.
- **Jobs** are either **resource** (hand in `yield` units per cycle) or **service** (produce nothing, but add their `appeal` to the hidden
  island appeal while on duty). Service jobs are never held up by a full store; resource jobs will pause when it is full (Phase 3).

Resource jobs fill the ONE stock (see Economy in DESIGN.md), via the carrying rules below. Miso fishes like everyone else (cliff-edge numbers; see "Fishing" below).

## HOW TO ADD AN ACTIVITY

1. Open `activities.json` and copy an entry, for example `cloud_watching`. Give it a new id (`"pond_staring": {...}`).
2. Fill in:
   - `name`, `status`: the text shown in the Residents list.
   - `place`: `"outdoor"`, or `"indoor"` (the resident walks to the door, fades out, is gone for the duration, then comes out).
   - `spot` (outdoor): `anywhere`, `here`, `edge` (a cliff-edge fishing spot, facing out), `door`, `fishing` (any free fishing-spot tile), `worksite` (the job's own object, see below), `lantern` (a lamplighter makes a ROUND at dusk or night: nearest unlit lantern first, `cycle` is the time spent at each, until all are lit; one lamplighter is enough).
   - `anim`: `"idle"` (the standing animation) or `"other"` (the sit / rest frame, frame 16 of the sheet).
   - `duration`: `[min, max]` game seconds.
   - `suitability`: weight multiplier for `night`, `dawn`, `day`, `dusk` (0 = never at that time).
   - `energy`: 0 calm to 1 lively (decides how mood tilts the choice).
   - `prop`: a prop name for future art, or `null`. `window_pose`: what shows in the window when done indoors, or `null` (data only for now).
3. Make someone like it: in `residents.json`, add `"pond_staring": 2` to a pool entry's `activities`. Only listed activities are ever picked.

## HOW TO ADD A JOB

1. Open `jobs.json` and copy an entry of the same kind (`farming` for resource, `sweeping` for service). New id, for example `"beekeeping"`.
2. Fill in:
   - `name`, `title` (what the resident is called in lists: "Beekeeper"), `status`.
   - `kind`: `"resource"` (needs `yield`: units per cycle) or `"service"` (needs `appeal`: usually 1.0).
   - `spot`: where the work is done (`fishing`, `worksite`, `edge`, `door`, `lantern`, `anywhere`).
   - `anim`: `"idle"` or `"other"`. `cycle`: `[min, max]` game seconds of work per cycle.
3. Give it to a resident: in `residents.json` set `"job": "beekeeping"` on a pool entry. For one person to do it differently add
   `"job_overrides": {"cycle": [20, 40], "yield": 3}` (any job field can be overridden).
4. Check: press R in the game for the resident list (hover a name for the job) and F10 > Debug for the island appeal.

## HOW TO ADD A RESIDENT (a character)

**A resident is a data entry plus a sheet. No code.** Draw `art/characters/spr_<Name>.png` (128x64, the shared frame map in
`content/characters/animations.json`; see CHARACTER SHEETS in ART_GUIDE.md), then add one entry to `"pool"` in `residents.json`:

```
"name": {"name": "Name", "sheet": "res://art/characters/spr_Name.png", "faces_right": true, "job": "farming", "chronotype": "day",
         "activities": {}, "tags": [], "description": "", "arrival": {}}
```
The key is the lower-case name (`spr_RedCat.png` -> `"redcat"`, display name "RedCat", case kept). `job` is an id in `jobs.json`.
`chronotype` is `day`, `night` or `any` (defaults used for the first 24: fishing any, mushroom growing and lamplighting night, the rest day).
`activities` (id -> weight): **empty means every activity is equally likely**, until someone fills in preferences; `tags` and `description`
are free text and empty for now (no personalities are written yet). Optional: `speed` (default `Tuning.VISITOR_SPEED`), `carry_capacity`,
`job_overrides`, `spot_preference` (fishing: `dock`, `cliff`, `any`), `work_animation` (overrides the job's), `animations` / `hands` /
`pivot` (per-character overrides of the frame map), `visitor_allowed` (default true: a visitor may wear this sheet), `weight` (how likely
to be offered) and `arrival` (island requirements, the same keys as a stage's `requires` in `home.json`). A pool entry is never offered
twice at once: someone who already lives here is not offered again.

**Miso** is the one resident in `"starting"` instead of the pool: he is on every island from the start, never offered and cannot be asked
to leave. He is an ordinary `Person` (fishing, sleeping, hopping like everyone else).

**Jobs and animations.** A job can name a `work_animation` (a name in the frame map; default `job_idle`): fishing and gardening use `sit`.
**The hop:** a resident who finishes a job cycle and goes on to a leisure activity hops once (`hop_on` in `animations.json`, `Tuning.HOP_*`).

**Visitors** wear the same sheets, chosen by a seeded rule: sheets with `visitor_allowed`, preferring ones not worn by a resident, then
not by the waiting candidate, then not by another visitor (`visitor_sheet_priority` in `animations.json`; `Visits.choose_visitor_sheet`).
They have no job, home, hop or character name. The debug panel can spawn a visitor with a chosen sheet and shows who wears what.


## Island appeal

`appeal = min(1, sum of the appeal of service workers on duty / Tuning.APPEAL_FULL)`. A visitor with budget buys with chance
`Tuning.purchase_chance(appeal) = 0.6 x (1 + 0.5 x appeal)`, at most 0.95. The numbers are in `scripts/tuning.gd`. The appeal is hidden from
players; F10 > Debug shows it. (The purchases themselves arrive with the shop window in Phase 4.)

## A new kind of spot

The spots are in `Person._go_to_spot` (`scripts/person.gd`). A new kind (for example a bench) is one new `match` branch that walks to the
right cell and then calls the callback it was given.

## Carrying and delivering

Resource jobs do not put units straight into the store. Each cycle's `yield` goes into the resident's hands (`carry`, up to their
capacity: `carry_capacity` on the pool entry, else `Tuning.CARRY_CAPACITY_DEFAULT`, plus the home stage's `carry_bonus`, at most `Tuning.CARRY_HARD_MAX`). A small sack shows while they carry something.

- **Full hands**: a job cycle that would not fit makes them walk to the delivery point (the cell in front of the door) first. They stand
  there for `Tuning.DELIVERY_SECONDS`, the units go into the store (a "+N" puff), and they go back to work. Nobody goes inside.
- **Rest rule**: before a resident stops working for any reason (resting, an activity, sleeping), they always deliver first.
- **Store full** (`Economy.jobs_paused()`): resource jobs stop. A resident mid-cycle finishes the current action, then does activities or
  rests. Delivery is partial if only some space is free. If there is no room they keep what they carry and do activities or rest while
  carrying (the rest rule is waived); they hand it in at the next break after space opens up. Resource jobs resume only when the stock is
  below `Tuning.STORE_RESUME_FRACTION` of the cap. Service jobs are never affected.
- Miso follows the same rules as everyone.
- All of this is event driven (a finished cycle, a full store, space opening); nothing polls.
- Art: the carry prop is the sheet id `props.sack` (16x16, pivot at the sack's bottom centre; declare it in `art/sprites_custom.json`).
  Without it a small placeholder sack is drawn. Its position is `Tuning.CARRY_PROP_OFFSET`.

## Fishing (one job for everyone)

There is ONE fishing job, `fishing` (the old `dock_fishing` is gone). Every cliff-edge tile that qualifies and every open
dock-edge tile is a fishing spot for good (tag FISHING_SPOT, see DESIGN.md). A fisher claims a free spot when a cycle
starts, so two fishers never share one, and lets go of it when the cycle ends or is cut short. The numbers depend on the
kind of spot, in `by_spot` in `jobs.json` (`cliff`: cycle 5-14, yield 1; `dock`: cycle 20-45, yield 2). A resident's own
`job_overrides` win over both. In `residents.json`, `"spot_preference"` is `"dock"`, `"cliff"` or `"any"` (the default): a
soft preference, so a fisher takes any free spot when none of the preferred kind is free. If no spot is free at all they do
an activity instead. A fisher sits (`sit`) with a rod from the hand to `Tuning.ROD_TIP`; the line hangs straight down off the cliff edge or dock, the bobber dips just
before the catch (`Tuning.FISH_BITE_SECONDS`), then the splash and sound. Cliff spots keep the feet `Tuning.FISH_BODY_INSET` further in from the
edge so the body stays on land.

## Worksites (objects a job works at)

A job that needs a place to work lists its objects in `jobs.json` (`"worksites": {"farm_plot": 1}`, `"spot": "worksite"`);
the objects themselves are defined in `content/worksites/worksites.json`. Fishing, sweeping, lamplighting and the gardener
need none. When a resident whose job needs one moves in (or a save loads without it) the game places it:
- **Where:** `IslandMap.can_place` decides what is legal (land, off the building, dock and plots, no interaction tag, free of
  anything but weeds, a free walkable stand tile). Among legal spots it prefers tiles that share an edge with an object of
  the same kind, then the nearest within `Tuning.PLACE_CLUSTER_RADIUS`; the first of its kind prefers `Tuning.PLACE_MARGIN`
  cells of margin from the building, the dock and the cliff edge. Ties go to the seeded generator. Weeds under it are removed.
- **No room:** nothing is placed, a warning goes to the log (and `Worksites.warnings`), and the resident does activities.
  The invite card says so before you invite.
- **Moving out:** the object is removed, its weeds can grow back, and the spot is remembered: the next resident with that
  job gets the same spot (and orientation) back if it is still legal.
- **Walking:** the farm plot and mushroom log are walkable (`"blocks": false`). A blocking one (the campfire, the coop, the 2x2 beehive) makes
  its tiles impassable for walkers (`IslandMap.set_blocked`) and is checked at placement so it never cuts the island in two.
- **The farm plot:** 2 tiles, 2x1 or 1x2 (whichever fits and clusters best). Steps, in this order of need: harvest (ripe),
  till, plant, water; with nothing to do (the crops are growing) the farmer does an activity. Crops grow in game time
  (20 s per stage, 3 stages, a quarter speed when dry, watering lasts 90 s), also while the game is closed.
  Harvest gives 2 units per ripe tile (4 for the plot). All numbers are in `worksites.json`.

## HOW TO ADD A WORKSITE JOB

1. `worksites.json`: copy an entry, give it a new id, set `job`, `behaviour`, `footprint`, `orientations`, `canvas`/`pivot`/
   `anchor` (power-of-two canvas), `stand` offsets, `blocks`, the art sheet ids and the behaviour's numbers and `tasks`.
2. `jobs.json`: add the job (`"spot": "worksite"`, `"worksites": {"<id>": 1}`, `kind`, `cycle`/`yield` for one full round).
3. `residents.json`: add a pool resident with that job and a sprite sheet (idle, walk, other, plus work/rest/sleep/react when drawn).
4. Art: the object sheets named in `art` (declare them in `art/sprites_custom.json`: canvas, frames, pivot, footprint, anchor)
   and, for crops, the overlay sheet. Without art the code-drawn placeholder is used.
5. Check with `tools/check_worksites.tscn`; press F3 to see the object's tiles and stand tile (letter T).
The behaviours that exist are `crops` (the farm plot), `collect` (the hive), `mushrooms` (the log), `campfire` (the two-state fire)
and `coop` (eggs plus animals). A job that works differently needs a new behaviour in `scripts/worksite.gd` once; after that every
job of that kind is data plus art. Two worked examples of more advanced shapes follow below: a worksite with a STATE CHANGE (the
campfire) and a worksite that owns CREATURES (the coop).

## Beekeeping (collect worksite)
`beekeeping` works a `beehive` box (2x2, blocks; behaviour `collect`): it fills over `collect.fill_seconds` of game time (also while the app
was closed, capped at one full box), then the beekeeper walks to a stand tile, tends it with the smoker prop, and takes
`collect.yield` units into the shared stock (one resource, one currency). One box per beekeeper, placed clustered with other hives.

## Gardening and sweeping (service jobs with a target)
Both use `spot` "weed" / "trash": the worker claims the nearest weed or litter nobody else is heading for (`occ.claim`), walks
there, works the cycle (`prop` "shears" / "broom"), then removes it if it is still there. The GARDENER does not stand on the weed: they take the
nearest free ordinary tile BESIDE it (not the dock, building, a tagged tile, a cliff edge, a claimed tile or another weed; `Terrarium.weed_stand_cell`),
face it and SIT with the shears (`work_animation` "sit"); the weed is cut when the cycle ends. A weed with no usable neighbour is skipped.
The sweeper still walks onto the litter. Nothing to do: they stroll
on duty. They never touch crops, worksites, lanterns or decorations (only the `weeds` and `trash` dictionaries are searched).
Offline they do nothing. Appeal: gardener 0.5, sweeper 1.5 (the sweeper is the more useful one).

**Weed target** (`Tuning.WEED_TARGET_FRAC` 10% of free land tiles, at least `WEED_TARGET_MIN` 8): one regrowth timer grows a
weed after a random `WEED_REGROW_MIN..MAX` game seconds while below the target (seedlings count). Offline the same timer catches up.
**Litter**: a leaving visitor drops some with `TRASH_CHANCE`; at most `TRASH_CAP_FRAC` of land tiles (min `TRASH_CAP_MIN`).
Check: `res://tools/check_weeds.tscn`.

## Mushroom grower (mushrooms worksite)
`mushroom_grower` works a `mushroom_log` (2x1 or 1x2, walkable). Each tile of the log grows through 4 stages (0 = bare, 3 = ready)
in game time (`mushrooms.stage_seconds`: 25, 30, 35 s between stages), also while the game is closed: growth is a closed form from
the time the tile was last picked, nothing ticks. When a tile is ready the grower walks to a stand tile, picks with the basket prop
and takes `mushrooms.yield_per_tile` (2) units per ready tile; that tile starts again at stage 0. Nothing ready: they do an
activity. Debug: F10 > Debug > "Mushroom logs to stage 0-3".

## Cook and campfire (a worksite with a STATE CHANGE)
`cooking` works a `campfire` (1x1, BLOCKS walkers, so people go round it). The fire has two states, IDLE and COOKING, and **the
state belongs to the cook, not to time**: it lights when the cook starts a cook task (`Worksite.begin_task`), goes out when the
task ends (`apply_task`, yield `cook.yield` = 3) or is cut short (`cancel_task`: bedtime, moving out, a debug jump). It is never
saved as cooking: a loaded fire is always IDLE. Offline the cook produces like anyone else (`cycle`, `yield`).
How the states are drawn is data: `states.idle` / `states.cooking` in the def; the COOKING state names an `overlay` sheet (the
flames, 16x32, 4 frames, `fps` 8, hidden when the fire is idle, a single frame when Motion is Off). `light` (offset, radius, glow)
is the HOOK for night lighting: `Worksites.light_sources()` returns `{pos, radius, glow, on}` for every fire and nothing draws it
yet. `inputs: {}` is reserved for a future ingredient system (the cook would need items first). `mask_extra` tells the window
shape (see "The click-through window shape") that the flames stick out above the 16x16 body.
To add another multi-state worksite: give the def `states`, add a small branch in `worksite.gd` for how the state changes
(an event: a task starts or ends, dawn, an arrival) and make `WorksiteBody` / `WorksiteOverlay` ask `ws.state` for the picture.
Do NOT add a timer: every state change here is caused by an event.

## Egg collector, coop and chickens (a worksite that owns CREATURES)
`egg_collector` works a `coop` (2x2, blocks, one orientation). The coop's def says which creatures live there:
`"animals": {"chicken": 3}` (at most `Tuning.ANIMALS_MAX_PER_HOME` = 8). They are created when the coop is placed, kept in the
save, and removed with it. `coop.eggs_per_chicken` (2) eggs per chicken are laid at DAWN (`Animals` listens for the dawn event),
never more than `coop.max_eggs` (6) waiting. The collector only works when eggs wait; she takes one unit per egg, as many as she can
carry (`carry_capacity` 8 for Pippa), the rest stay for next time. Offline she brings in one day's laying per game day.
The coop shows three looks: NIGHT (all chickens inside, door shut), DAY_EMPTY, DAY_EGGS_READY (its own frame; no egg overlay).

**Creatures** are defined in `content/creatures/creatures.json` and are NOT residents (no job, name or mood):
`home` (the worksite def they live at), `art` slots (`idle`, `walk`, `peck`, `react`), `speed`, `decide` (seconds between decisions),
`weights` (wander / idle / peck), `wander_radius`, `walk_on` ("land": never the dock, the home plot or a blocked tile),
`stop_on_tagged` (false: they may CROSS interaction-tagged tiles but never stop on one, nor on a worksite),
`sleep` (bed and wake hour with small per-animal offsets; they walk to the coop door and go inside, hidden) and `react_sound`.
Clicking one plays its sound and a little hop.
Cost: one decision per 3-8 s (a cached path lookup), a redraw per frame only while walking; nothing runs while asleep.
The chickens share ONE AStarGrid2D built from the island (rebuilt only when a worksite is placed or removed or the island changes)
and a 256-entry path cache. (Packed arrays are passed by reference in GDScript: copy a cached path before consuming it.)

### HOW TO ADD A CREATURE
1. `creatures.json`: copy `chicken`, new id, set `home` and the art slot ids; tune `speed`, `decide`, `weights`, `sleep`.
2. The home worksite def: `"animals": {"<creature id>": N}`. A new behaviour is only needed if it produces something.
3. Art: declare the sheets in `art/sprites_custom.json` (16x16 frames, pivot (8, 15)); without art a code-drawn placeholder is used.
4. Check with `tools/check_coop.tscn` (copy it): spawn, limits, walking rules, bedtime, save round trip.

## The click-through window shape
The window is transparent and only the island is clickable: ONE polygon (the platform allows no holes): the island's convex hull
(land, headroom, cliff, rock, fishing gear) merged with the dock rectangle and a padded rectangle (`Tuning.MASK_PAD` 4 px) around
the canvas of every upright worksite (`Worksites.mask_rects()`, plus the def's optional `mask_extra: {size, pivot}` for art bigger
than the body, like flames). It is rebuilt only on events: a worksite placed or removed, a layout or hull change, a panel opening
(never per frame). Chickens and people always stay on land, inside the hull.
Debug: F7 (or Debug > Worksites / mask > "Mask outline") draws the polygon in green, the object rectangles in yellow, and a line
with the number of rebuilds, seconds since the last one and the microseconds it took (a few hundred). An empty polygon (red frame)
means the whole window is clickable.

## Debug tools (F10, the Home panel's debug section)
Time of day and clock skips; Bed/Wake/All to bed/All wake per resident, "Force leisure now (hops)" (one or everyone), the animation viewer (sheet, animation, frames, facing, pivot/click area/hand, play hop, prop anchor nudging), visitor sheets (spawn one with a chosen sheet, free-sheet count); Add resident / Add everyone in the pool (places their
worksites); Worksites / mask: "Place missing worksites" (one of every kind), "Make everything ready" (logs ripe, hives full, coops
laid, fires lit), "Mask outline"; Campfires Idle/Cooking; Mushroom logs to stage 0-3; Coop: Lay eggs / + / - chicken / Chickens to
bed / wake; economy (+/- stock, fill, coins, Away 1/4/12 h) with the **flow** line (units in and sold since start, per minute).

## Saves
`Tuning.SAVE_VERSION` is 16 (see the history at the top of `scripts/autoload/save_system.gd`). The save holds the island with its placed objects (buildings, decorations, work objects with their stand tiles), kiosk stock, the workshop queue, residents (Dirk and Markus included) and the hints-seen set. It never holds UI state, bubbles, claims, season or weather; occupancy and claims are rebuilt on load. Resident descriptions and favourites come from data. There is NO migration: a save from an older version is not loaded, the player sees "That save is from
an older version of the game and cannot be loaded, so a new game was started." and the next save replaces the file. A save from
a newer game is archived and ignored. When you change what is saved, bump the version and add one line to the history in
`scripts/autoload/save_system.gd`.

## Profiling (`tools/profile_idle.tscn`)
`godot --headless --path . res://tools/profile_idle.tscn` (about 4 minutes, uses a test save). It prints the script time per real
second in several scenes with Motion Full and Off, then a chicken micro-benchmark. Headless has no renderer, so drawing is not
included, and the frame rate is pinned to 30 fps (the idle game runs far fewer frames). Single rows carry about +-5 ms of noise;
trust the micro-benchmark for per-entity cost.
Baseline (before = the commit before sleep, jobs and chickens; after = this work), ms of script per real second at 30 fps:
| scene | before Full / Off | after Full / Off |
|---|---|---|
| empty island | 22.4 / 24.1 | 17.8 / 16.4 |
| 6 residents awake | 35.4 / 28.1 | 20.6 / 16.2 |
| 6 residents asleep | n/a (no sleeping) | 20.8 / 20.5 |
Per resident asleep vs awake: within noise (+0.04 / +0.7 ms per second at 30 fps, i.e. nothing measurable; asleep residents run
no per-frame code, only one timer). Per chicken: a decision costs about 18 microseconds and a walking step about 8 microseconds
(only while walking), roughly 80 microseconds per real second per awake chicken at 30 fps (under 0.01% of a core) and about zero
asleep, in both motion modes (motion does not change the logic; it only slows or stops the overlay animations).

### Baseline after the character sheets (headless, ms of script per real second at 30 fps; drawing not included)
Rows are noisy (single rows swing by 5-10 ms, which is why "asleep" came out higher than "awake" in Full: ignore differences of that size).

| scene | Motion Full | Motion Off |
|---|---|---|
| empty island (Miso only) | 24.2 | 18.9 |
| 6 residents awake (+ Miso) | 24.1 | 30.7 |
| 6 residents asleep | 33.8 | 17.2 |
| **8 residents hopping non-stop** (worst case: everyone hops again as each hop ends) | 24.2 | 30.0 (no hop plays: Motion Off) |
| **3 visitors (a full bus)** | 24.2 | 26.0 |
| **12 visitors wandering** | 27.2 | 31.4 |
| coop, 0 / 3 / 8 chickens | 20.7 / 15.6 / 18.0 | 15.4 / 14.0 / 21.5 |

Reading it: hopping everyone non-stop costs the same as 8 residents just living (24.2 vs 24.1 in Full): a hop is one tween that repaints only
when the whole-pixel lift or the frame changes (about 5 repaints per 0.36 s hop), and it does not play at all with Motion Off. A full bus
of 3 visitors is within noise of an empty island; 12 visitors add about 3 ms per second. Chicken micro-benchmark unchanged: 16.5 us per
decision, 6.2 us per walking step, about 64 us per chicken per real second.
Run it: `godot --headless --path . res://tools/profile_idle.tscn` (the new rows are "8 residents hopping nonstop", "3 visitors (a full bus)",
"12 visitors wandering").

**Weed types** (`content/weeds/weeds.json`, see ART_GUIDE.md "WEEDS SHEET"): bush, plant, plant2 and mushroom, each small, medium or large.
A new weed is small and grows to large on a timer (`Tuning.WEED_STAGE_SECONDS`). The gardener trims every type at every stage and
has no size preference: it takes the nearest free weed. The mushroom weed is not the mushroom grower's crop. The regrowth timer and
the target above choose a type by its `weight`.


## Favourites, new activities and soft tile claims

- Every resident in `content/residents/residents.json` has `description` (one line, shown on the candidate card and as the tooltip in the resident list), `tags` (stored for later) and `favourites` (three activity ids, in order). The weights are in `Tuning.FAVOURITE_WEIGHTS` (3.0, 2.0, 1.5; everything else `FAVOURITE_BASE` 1.0) and multiply the resident's own `activities` weight, the time-of-day suitability and the mood.
- Activities: `dock_music` (spot `dock_edge`, never the bus stop or the dock approach), `sketching` (`cliff_edge`), `feather_collecting` (spot `feathers`: 2 to 4 open tiles in a row near the cliff edge, a short pause and a feather pop at each) and `chicken_feeding` (`coop_side`; the chickens nearby walk over once). They produce nothing.
- An activity can have `requires` (`dock`, `coop`, `night`). One whose requirements are not met is skipped and the other weights renormalise. `sound` is an optional Sfx hook id.
- HOW TO ADD AN ACTIVITY: add an entry to `content/residents/activities.json` (fields are listed in its `_readme`), give it a `spot` that exists, optionally `requires`, and list its id in some resident's `favourites`. A new kind of spot needs a case in `Person._go_to_spot` (and `_free_spots` if only one person may use it).
- Single-holder spots (`edge`, `cliff_edge`, `dock_edge`, `coop_side`): one person per spot, first come first served. If none is free they do another activity, and failing that they stand about here.
- SOFT TILE CLAIMS (`scripts/soft_claims.gd`, `terrarium.soft`): when a resident or visitor chooses where to "stand around" (wander targets, idle spots, leisure spots, a bus passenger's first stroll) they prefer a tile no one else holds, looking only at the tiles within `Tuning.CLAIM_RADIUS` of their target. Residents have priority: a visitor on a tile a resident wants steps aside after a short random delay (`Tuning.CLAIM_YIELD_DELAY`). Same role: first come, first served, nobody standing is moved. If nothing is free they share the tile (drawn `CLAIM_SHARE_OFFSET` px apart). Work and stand tiles, the serving spot, the door, delivery and bus stop keep their own hard rules. Paths may cross any tile, chickens do not count, nobody indoors holds a tile. Claims are never saved: they are rebuilt from where people stand after a load. Debug (F10 panel): claims overlay, a button that makes a resident and a visitor want the same tile, a claim check (every 5 s while on), and the share and yield counters.


## Placement mode: how to add a decoration (or other placeable)

1. Add an entry to `content/placeables/placeables.json` (the `_readme` lists every field): category, footprint, orientations, blocks, access tiles, canvas, anchor, art (atlas + rect), cost, appeal.
2. Draw the frame into the atlas rect (or add a new atlas under `art/`).
3. Start it with `terrarium.placement.start("<id>")` (the book's Buy button will do this; the F10 panel has Place buttons that cost nothing).
4. Rules are in `IslandMap.can_place_plus`: land, not the dock, no interaction tag, no occupant (weeds are removed), access tiles free and walkable, no path to an entrance or a working spot may be blocked, and anyone standing there must have room to step aside. Characters standing in the footprint step aside after placing (residents first).
5. Placement mode costs nothing while inactive; while active the answer is cached per tile and orientation and re-checked at the click.


## Shopkeeping and building residents (Phase 5)

- A **building resident** is listed under `building_residents` in residents.json (same fields as a pool entry plus `building`, the placeable he works at). He appears when that building is placed and goes when it is removed. He never arrives by bus, is not offered, does not count towards the resident cap, and cannot be asked to leave.
- The job `shopkeeping` (jobs.json, kind `shop`) is a shift at the stall: walk to the stand tile behind the counter, stay for the cycle, then do something else (activities, bed). He only works while a stall exists. While he is away from the post, asleep, or on a restock trip, the stall shows the matching sign and customers cannot buy.
- Restock trip: when the shelf is at or under `Tuning.KIOSK_RESTOCK_FRACTION` of its cap and the store has stock, he finishes any sale in progress, walks to the delivery point, takes the smallest of his carry capacity, the shelf's free space and the store's stock, and walks back. Nothing is checked on a timer: the checks run when stock changes or a sale ends.


## Work objects are placed by the player (Phase 6)

- A resident whose job needs an object (farm plot, beehive, mushroom log, campfire, coop: `worksites` in jobs.json) no longer gets it placed on arrival. They OWE it: `Worksites.owed(archetype)` is derived from who lives here and what stands on the island, so it is never saved.
- The book's Residents page lists every owed object under "Work objects": **Place** starts the ghost (`Placement.start_worksite`, same rules as any placeable; it starts where Auto place would put it, R turns it), **Auto place** puts it where the clustering logic likes it (`Worksites.place`). Until it stands, the resident does activities and now and then shows a bubble with the object's icon (`Tuning.OWED_BUBBLE_REPEAT`).
- An object stays on the island until the player removes it (edit mode, Phase 7). When its owner moves out it becomes a SPARE (owner ""); the next resident with that job takes it over on arrival. The Residents page lists spares too.
- Debug: F10 > "Auto-place work objects" turns the old behaviour on (the worksite checks use it), "Auto place all owed" places everything owed.


## Checklists (Phase 10)

**Add an activity**
1. Add an entry to `content/residents/activities.json` (duration, suitability by time of day, energy, `prop`, `window_pose`, description, tags).
2. List its id in the `activities` preferences of the residents who may do it (`residents.json`); favourites weigh it up.
3. If it has a `prop`, draw `art/props/<prop>.png` (16x16) and register `props.<prop>` in `art/sprites_custom.json` (`tools/make_prop_placeholders.tscn` makes placeholders and never overwrites).
4. Run `check_characters`. Debug: F10 > People > Time: "Force leisure now".

**Add a building (a placeable of category `building`)**
1. Entry in `content/placeables/placeables.json`: footprint, canvas (power of two), anchor, `access` tiles (tags stand, serving, waiting), optional `staff` (a building resident) and `overlays`.
2. Atlas under `art/buildings/`; frame 0 is the building, overlays beside it. Placeholder script in `tools/`.
3. Give it a book chapter in `content/ui/book.json` with a bookmark icon `art/ui/book_icon_<id>.png` (16x16).
4. Hook `Terrarium.place_object` (see the market stall and workshop) if it needs a manager autoload; add its state to the save and bump `Tuning.SAVE_VERSION`.
5. Test with F10 > World: "Build now" and "Place free (ghost)"; F3 shows its asset name, rect, canvas and anchor.

**Add a decoration**
1. Entry in `placeables.json` with category `decoration`, cost, appeal, optional `provides_activity_spot`.
2. Draw its frame into `art/decorations/decor_atlas.png` at the entry's rect.
3. It appears in the workshop catalogue automatically. Test: F10 > World, or hover tiles with F3 to see why a tile refuses it.

**Add a building resident**
1. Entry under `building_residents` in `content/residents/residents.json` with `building` set to the placeable id; sheet `art/characters/spr_<Name>.png` (128x64, 16x16 frames, same map as every sheet), description, tags, job.
2. Set `staff` on the building's placeable entry. He appears when the building is placed and goes when it is removed; he never arrives by bus.
3. If the job is new add it to `jobs.json` (kind `shop`, `builder` or a new one handled in `Person`). Test: F10 > World > Dirk buttons, `check_stall`, `check_workshop`.

## Debug tools: the World tab (Phase 10)
F10 > World: placeable picker with "Place free (ghost)" and "Build now"; "Build stall now" / "Build workshop now"; Dirk restock trip / start shift / end shift; money; hints (show one, replay, clear seen). The F3 overlay shows each placed object's asset, rect, canvas and anchor and, under the mouse, why each placeable is accepted or refused.
