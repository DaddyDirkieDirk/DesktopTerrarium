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
(`"driver": "cat"` in `jobs.json`).

## HOW TO ADD AN ACTIVITY

1. Open `activities.json` and copy an entry, for example `cloud_watching`. Give it a new id (`"pond_staring": {...}`).
2. Fill in:
   - `name`, `status`: the text shown in the Residents list.
   - `place`: `"outdoor"`, or `"indoor"` (the resident walks to the door, fades out, is gone for the duration, then comes out).
   - `spot` (outdoor): `anywhere`, `here`, `edge` (a cliff-edge fishing spot, facing out), `door`, `dock`, `plant`.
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
   - `spot`: where the work is done (`plant`, `dock`, `edge`, `door`, `anywhere`).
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
