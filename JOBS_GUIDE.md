# Jobs, activities and residents

Everything here is data in `content/residents/`; adding to it needs no code (except a brand-new kind of *spot*, see the end).

| File | What it holds |
|---|---|
| `activities.json` | ACTIVITIES: things **anyone** can do in free time. They produce nothing. |
| `jobs.json` | JOBS: what a resident does for a living. Each resident has exactly **one**. |
| `residents.json` | The cat, and the **pool** of people who can move in (look, job, preferences, ...). |

## The idea in four lines

- A resident works during their **chronotype** hours (`day`, `night`, `any`); outside them they rest by the door.
- Between tasks they choose **job cycle or activity**: the chance of a job cycle is `Tuning.WORK_SHARE_BASE` x time of day x mood.
- **Activities** are chosen from the resident's own preference weights, times the activity's suitability for the time of day, times mood
  (happy residents lean to lively activities, low ones to calm ones). The player never assigns anything.
- **Jobs** are either **resource** (hand in `yield` units per cycle) or **service** (produce nothing, but add their `appeal` to the hidden
  island appeal while on duty). Service jobs are never held up by a full store; resource jobs will pause when it is full (Phase 3).

Resource jobs fill the ONE stock (see Economy in DESIGN.md), via the carrying rules below. The cat's own code runs her fishing
(She is a fisher like the others, with cliff-edge numbers; see "Fishing" below.)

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

## HOW TO ADD A RESIDENT TO THE POOL

Copy a pool entry in `residents.json` and set: `name`, `look` (one of the people looks in `art/sprites_custom.json`), `job`,
`chronotype`, `speed`, `activities` (id -> weight), `tags`, `description`. `arrival` (optional) holds the requirements the island must meet before they can be offered (the same keys as a stage's `requires` in `home.json`, e.g. `{"residents": 3}`), `weight` (optional, default 1) makes them more or less likely. A pool entry is never offered twice at once: a person who already lives here is not offered again.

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
- The cat follows the same rules (her fishing session ends after the current catch when her hands or the store are full).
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
an activity instead. The cat keeps her own state machine (cliff spots, her own bite timing) but claims her spot the same way.
Residents who were dock fishers (Pip, Odo, Juniper) now have the fishing job with `"spot_preference": "dock"`.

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
- **Walking:** the farm plot and the other worksites so far are walkable (`"blocks": false`). A blocking one would also be
  checked so it never cuts the island in two.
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
The behaviours that exist are `crops` (the farm plot). A job that works differently (collecting from a hive on a timer, say)
needs a new behaviour in `scripts/worksite.gd` once; after that every job of that kind is data plus art.

## Beekeeping (collect worksite)
`beekeeping` works a `beehive` box (behaviour `collect`): it fills over `collect.fill_seconds` of game time (also while the app
was closed, capped at one full box), then the beekeeper walks to a stand tile, tends it with the smoker prop, and takes
`collect.yield` units into the shared stock (one resource, one currency). One box per beekeeper, placed clustered with other hives.

## Gardening and sweeping (service jobs with a target)
Both use `spot` "weed" / "trash": the worker claims the nearest weed or litter nobody else is heading for (`occ.claim`), walks
there, works the cycle (anim "work", `prop` "shears" / "broom"), then removes it if it is still there. Nothing to do: they stroll
on duty. They never touch crops, worksites, lanterns or decorations (only the `weeds` and `trash` dictionaries are searched).
Offline they do nothing. Appeal: gardener 0.5, sweeper 1.5 (the sweeper is the more useful one).

**Weed target** (`Tuning.WEED_TARGET_FRAC` 10% of free land tiles, at least `WEED_TARGET_MIN` 8): one regrowth timer grows a
weed after a random `WEED_REGROW_MIN..MAX` game seconds while below the target (seedlings count). Offline the same timer catches up.
**Litter**: a leaving visitor drops some with `TRASH_CHANCE`; at most `TRASH_CAP_FRAC` of land tiles (min `TRASH_CAP_MIN`).
Check: `res://tools/check_weeds.tscn`.
