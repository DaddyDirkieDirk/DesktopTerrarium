class_name Tuning
extends RefCounted
## Every tunable number for the game lives here (timers, costs, densities, rates).
## Per-species numbers (water use, light range, growth time) stay in the
## species .tres files so new content needs no code. Later phases add fish
## drop rates and building stages as data files too, with their global knobs here.

# ------------------------------------------------------------------ tile size
## THE size setting. Width in pixels of one tile (the isometric diamond is TILE_SIZE wide and
## half as tall). Everything with a pixel size below derives from it through TILE_SCALE.
const TILE_SIZE := 16
## The game was first tuned with 88 px tiles. Pixel values below are written as those "design
## pixels" times TILE_SCALE, so they scale with TILE_SIZE (TILE_SCALE is exactly 1.0 at 88). Use TILE_SCALE for any new
## number that is a distance or size on screen.
const TILE_SCALE := TILE_SIZE / 88.0
## The same scale the game had with 32 px tiles. Characters, effects, the window and anything else that did NOT
## shrink when the tiles went from 32 to 16 px keeps its pixel size through this one. (Weeds, sway and the
## building follow TILE_SCALE; people, the cat, wind speed and window allowances use FIXED_SCALE.)
const FIXED_SCALE := 32.0 / 88.0

# --------------------------------------------------------------- performance
## Every drawn frame costs real CPU with a transparent window (about 1% of a core
## per frame-per-second on the dev machine), so the cap is low while nothing is
## being touched and rises briefly after mouse or keyboard input.
const IDLE_FPS := 12
const INTERACTIVE_FPS := 30
const INTERACTIVE_HOLD := 2.0  # seconds to stay at INTERACTIVE_FPS after input
const LOW_PROCESSOR_SLEEP_USEC := 33000
## Real seconds between weed / spawner / combination updates.
const SIM_TICK := 0.5
## Real seconds between day/night tint updates (each one repaints the island).
const TINT_TICK := 2.0
## Real seconds between clock label updates (each one repaints the window).
const CLOCK_TICK := 2.0

# ----------------------------------------------------------------------- wind
## Air moving across the floating island. All sway shaders read the same global
## parameters, set once from these values by the Wind autoload.
## Direction the wind blows towards, degrees in screen space (0 = right, 90 = down).
const WIND_DIRECTION_DEG := 12.0
## Steady breeze, 0..1 of the full sway.
const WIND_BASE_STRENGTH := 0.5
## Extra push at the crest of a gust, 0..1.
const WIND_GUST_STRENGTH := 0.5
## How fast gust crests travel across the island (screen px per second) and the
## distance between crests (px). Longer wavelength = rarer, broader gusts.
const WIND_GUST_SPEED := 70.0 * FIXED_SCALE
const WIND_GUST_WAVELENGTH := 520.0 * FIXED_SCALE
## Small fast flutter on top of the breeze (radians per second).
const WIND_FLUTTER_SPEED := 2.2
## Tip offset in local pixels at strength 1.0 for a sway amount of 1.0.
const WIND_SWAY_PIXELS := 22.0 * TILE_SCALE
## Move foliage in whole canvas pixels (true: crisp pixel-art steps) or smoothly in sub-pixel
## amounts (false). Try both: with small 32 px tiles the steps are coarse but never shimmer.
const WIND_SNAP_PIXELS := true
## Sway per kind of decor (the key is the decor kind); weeds have their own in content/weeds/weeds.json. `amount`
## scales the sway (0 = still), `height` is the blade height in local px that counts
## as "full tip": a bigger weed needs a bigger value so it does not whip around.
## `push` is how strongly it bends when the cat or a critter walks past (0 = not at all).
## Anything not listed does not sway (rocks, buildings).
const SWAY := {
	"flower": {"amount": 0.6, "height": 16.0 * TILE_SCALE, "push": 0.6},
	"crop": {"amount": 0.8, "height": 14.0 * TILE_SCALE, "push": 0.8},
}

# ------------------------------------------------------- walk-through reaction
## Foliage bends away from the cat and critters as they pass and springs back with a damped
## wobble. The shader computes the wobble from the time of the touch: nothing runs per frame.
## Overall strength knob (1.0 = default, 0 = no reaction).
const PUSH_STRENGTH := 1.0
## Peak bend in local pixels at strength 1.0 (the first swing peaks near 70% of this).
const PUSH_PIXELS := 20.0 * TILE_SCALE
## Wobble frequency (Hz) and how fast it dies away (1/s); the effect ends after PUSH_DURATION.
const PUSH_FREQ := 2.2
const PUSH_DAMPING := 3.5
const PUSH_DURATION := 1.6
## Foliage within this many island pixels of the mover bends, fading smoothly with distance
## (so neighbouring tiles blend instead of stepping). About 0.85 of a tile width.
const PUSH_RADIUS := 75.0 * FIXED_SCALE
## How much of the wind direction is added to the push direction.
const PUSH_WIND_BEND := 0.35
## A mover touches the grass on entering a tile, or after walking this far (island px).
const PUSH_STEP_DISTANCE := 28.0 * FIXED_SCALE
## Push weight of a critter, scaled by speed / PUSH_SPEED_REF.
const CREATURE_PUSH := 0.6
const PUSH_SPEED_REF := 40.0 * FIXED_SCALE
## "Reduce motion" levels, cycled by the Motion button. `amount` scales wind sway and the
## walk-through push; `fps` is the idle frame cap while the wind blows. Off stops the ambient
## animation completely (no wind, no push), so the window goes back to near-zero idle redraws.
const MOTION_LEVELS := [
	{"name": "Full", "amount": 1.0, "fps": 24},
	{"name": "Calm", "amount": 0.5, "fps": 15},
	{"name": "Off", "amount": 0.0, "fps": 0},
]
## Frame cap while the window is minimised (nothing is visible, so almost nothing is drawn).
const HIDDEN_FPS := 2

# ---------------------------------------------------------------------- time
## How long a day lasts, and the real-clock option. A mode with "minutes": 0 follows the computer's clock.
const CLOCK_MODES := [
	{"name": "10-minute day", "minutes": 10},
	{"name": "20-minute day", "minutes": 20},
	{"name": "40-minute day", "minutes": 40},
	{"name": "1-hour day", "minutes": 60},
	{"name": "Real clock", "minutes": 0},
]
const DEFAULT_CLOCK_MODE := 1  # the 20-minute day
## Day length (minutes) used to step the clock forward offline when the real clock is on (it re-syncs after).
const OFFLINE_DAY_MINUTES := 20
const SPEEDS: Array[float] = [1.0, 4.0, 16.0]
const START_DAY_FRACTION := 0.3
## Light the weeds get = SUN_WEIGHT * daylight + LAMP_WEIGHT * lamp dial.
const SUN_WEIGHT := 0.4
const LAMP_WEIGHT := 0.6

# ------------------------------------------------------------ island geometry
## The island is an irregular blob of land cells on a GRID x GRID mask (see IslandShape).
const GRID := 32
const TILE := Vector2(TILE_SIZE, TILE_SIZE * 0.5)
## Wanted land tile count per island (the generator retries until it lands in the range).
const LAND_MIN := 320
const LAND_MAX := 520
## ---- The two reserved plots every island has (see IslandPlots). Cells are grid cells.
## HOME PLOT: the cat's home building stands on the back (north-east) rim of the island. Every
## stage uses the same footprint (HOME_PLOT_W along x, HOME_PLOT_D along y), so upgrades never
## move or overlap anything. Two walkable strips stay clear of everything around it, so the L-shaped
## border is reserved at the LARGEST stage: HOME_ENTRANCE_ROWS rows along the south-west (+y) face, where
## the SHOP WINDOW and its queue are, and HOME_ENTRANCE_COLS columns along the south-east (+x) face, where
## the DOOR and the delivery point are. The exact tiles (door, counter, serving spot, waiting spots,
## delivery point) are data per stage in content/building/home.json; this is the default.
const HOME_PLOT_W := 4
const HOME_PLOT_D := 4
const HOME_ENTRANCE_ROWS := 1
const HOME_ENTRANCE_COLS := 1
## Cell offsets from the plot's smallest-x, smallest-y corner. door and counter are footprint cells (the
## building's walls, on the +x and +y faces); serving, waiting and delivery are walkable strip cells.
const HOME_LAYOUT_DEFAULT := {
	"door": [3, 2],
	"delivery": [4, 2],
}
## DOCK (code name "pier", to keep it apart from the HUD dock): a walkable platform of PIER_SIZE
## cells (PIER_W along x, PIER_D along y) built out over open sky from a straight south-west cliff.
const PIER_W := 3  # odd: the platform is centred on its middle approach cell
const PIER_D := 5
const PIER_THICKNESS := 3.0  # px of plank edge below the platform
const PIER_HEADROOM := 20.0  # px of post/railing above the platform the window shape must include
## Minimum distance in cells between the home plot and the dock (and its approach).
const PLOT_GAP := 6
## Height of the earth/cliff band under the grass, and how far the hanging rock
## underside reaches below that (at the centre).
const THICKNESS := TILE_SIZE * 0.3125  # 10 px at 32
const UNDERSIDE_DEPTH := TILE_SIZE * 0.9375  # 30 px at 32
## Shape generation: how lumpy the coastline is (fraction of the radius), and the noise scale.
const SHAPE_NOISE_AMOUNT := 0.28
const SHAPE_NOISE_FREQ := 0.11
const SHAPE_SMOOTH_PASSES := 4
## IMPORTANT: on Windows the click-through shape also CLIPS DRAWING, so it must cover
## everything visible: weeds, the cat, the fishing line, the home building and the dock.
## The shape is the convex hull of every land cell plus these allowances (island units):
## headroom above each cell for tall objects (weeds; the home building has its own: Home.canvas, from content/building/home.json), ...
const OBJECT_PAD := 90.0 * FIXED_SCALE
## ... room beside a fishing spot for the rod and line, and the cloud under it.
const MASK_SIDE_PAD := 40.0 * FIXED_SCALE
const MASK_LINE_DEPTH := 90.0 * FIXED_SCALE
## The island is drawn 1:1 (never scaled), so pixel art stays crisp. BASE window size in game
## pixels; the player picks a whole-number window scale (Settings.window_scale) on top of it.
const WINDOW_SIZE := Vector2(25.0, 21.0) * TILE_SIZE  # 400x336 at 16
const WINDOW_SCALES: Array[int] = [1, 2, 3, 4, 5, 6]
const DEFAULT_WINDOW_SCALE := 3
## First launch only: the biggest window scale whose height stays within this share of the usable screen height
## (768p and 900p -> 1x, 1080p and 1440p -> 2x, 4K -> 4x).
const FIRST_LAUNCH_HEIGHT_SHARE := 0.67

# Building lights (game-clock hours). Each building starts or stops up to LIGHTS_STAGGER later than these.
const LIGHTS_EVENING_ON := 18.75
const LIGHTS_EVENING_OFF := 22.0
const LIGHTS_MORNING_ON := 4.5
const LIGHTS_MORNING_OFF := 6.25
const LIGHTS_STAGGER := 1.0
## Within one building each window follows up to this much later again, so they do not switch together.
const LIGHTS_WINDOW_STAGGER := 0.5
## Late at night: the chance per building per game hour that one window goes on, and for how long (game hours, below 1).
const LIGHTS_LATE_CHANCE := 0.08
const LIGHTS_LATE_MIN_HOURS := 0.25
const LIGHTS_LATE_MAX_HOURS := 0.6
const WINDOW_MARGIN := 12.0 * FIXED_SCALE
## Lowest window y the rock tip may reach (the dock hangs below it).
const TIP_MAX_Y := 21.0 * TILE_SIZE - 140.0 * FIXED_SCALE
const WINDOW_CENTER_X := 25.0 * TILE_SIZE * 0.5
## How far the dock overlaps the rock tip so the click-through mask is one shape.
const DOCK_OVERLAP := 10.0 * FIXED_SCALE
## Fishing spots: cliff-edge cells where the cat can sit with the line hanging in open sky.
## How many are chosen per island, and how far apart (in cells) at least.
const FISH_SPOT_COUNT := 4
const FISH_SPOT_MIN_GAP := 8
## A fisher stands this many px further in from a diagonal cliff edge than the old cat did: a person's body is about 4 px wide on each side of the
## feet, and it must not hang over the sky.
const FISH_BODY_INSET := 3.5

# ----------------------------------------------------------- manual placement
## Player-placed weeds/critters and the scoop. Off for the idle game; the code
## stays for later (pots, decorations). M toggles it at runtime for testing.
const ALLOW_MANUAL_PLACEMENT := false
const MAX_CREATURES_MANUAL := 12

# -------------------------------------------------------------------- weeds
## Game seconds a weed spends as small, then as medium, before it becomes large (the final stage). A weed's own time in a stage
## is random within this range (seeded per weed), so a patch does not grow up in lockstep.
const WEED_STAGE_SECONDS: Array[Vector2] = [Vector2(40.0, 70.0), Vector2(60.0, 100.0)]
## Wind: the height (local px above the base) that counts as a full tip for every weed. Sprites are 16 px tall, so a large weed
## swings fully and a small one about half. Per-type strength is `sway` in content/weeds/weeds.json.
const WEED_SWAY_HEIGHT := 12.0
## How strongly weeds bend when someone walks past (0..1; a type with sway 0 has no material and does not bend).
const WEED_PUSH := 0.5
## How far (in cells) a partner may be for a combination (see Terrarium._update_combos): one tile at 32 px, so two at 16 px.
const COMBO_RADIUS := 2
const COMBO_DECAY := 0.5  # progress lost per second when the pair is apart

# ----------------------------------------------------------- generation/spawn
## Initial content as a fraction of the land tile count.
## (Includes the grass tufts, which used to be separate decor at 5%; the weed TARGET replaces this in a later phase.)
const INITIAL_WEEDS_MIN_FRAC := 0.10
const INITIAL_WEEDS_MAX_FRAC := 0.12
## Chance of small / medium / large on a freshly generated island.
const INITIAL_STAGE_WEIGHTS: Array[float] = [0.25, 0.40, 0.35]

## Worksite placement (see Worksites): a new object sharing an edge with one of its kind is best; otherwise the nearest
## within this many cells; the first of its kind prefers this many cells of margin from the building, the dock and the cliff edge.
const PLACE_CLUSTER_RADIUS := 3
const PLACE_MARGIN := 3
const INITIAL_CREATURES := 3

## Weeds: the island aims for this fraction of its free land tiles (at least WEED_TARGET_MIN); one timer grows a new one
## (seedlings count) after a random number of game seconds in [WEED_REGROW_MIN, WEED_REGROW_MAX] while below the target.
const WEED_TARGET_FRAC := 0.10
const WEED_TARGET_MIN := 8
const WEED_REGROW_MIN := 40.0
const WEED_REGROW_MAX := 90.0
## Litter: a leaving visitor drops some with this chance; at most TRASH_CAP_FRAC of the land tiles (at least TRASH_CAP_MIN).
const TRASH_CHANCE := 0.35
const TRASH_CAP_FRAC := 0.03
const TRASH_CAP_MIN := 3
## Chance a new weed grows near a mature weed of its own species.
const SPAWN_SPREAD_CHANCE := 0.7
const SPAWN_SPREAD_RADIUS := 4
## Critter walking speed: the species speeds (30-50) were tuned for 88 px tiles; this scales them to the current tile size and slows them.
const CREATURE_SPEED_SCALE := TILE_SCALE * 1.5
## Radius of a critter's ground shadow, px (an ellipse twice as wide as tall).
const CREATURE_SHADOW_RADIUS := 3.0
## The firefly's glow: centre (px above its pivot, the middle of the 16x16 sprite) and outer radius. The inner halo is half of it.
const FIREFLY_GLOW_Y := -4.0
const FIREFLY_GLOW_RADIUS := 6.0
## Game seconds a critter rests between strolls (walking forces repaints, so keep it calm).
const CREATURE_WAIT_MIN := 10.0
const CREATURE_WAIT_MAX := 30.0
const MAX_WILD_CREATURES := 5
const CREATURE_SPAWN_INTERVAL := 200.0

# ------------------------------------------------------------ offline progress
const OFFLINE_CAP_SECONDS := 8.0 * 3600.0
## Fraction of away time that counts (idle games usually pay less offline).
const OFFLINE_EFFICIENCY := 0.5
const OFFLINE_STEP := 30.0
## Show a "welcome back" message after at least this many seconds away.
const OFFLINE_MIN_NOTICE := 60.0
## Offline production (Residents.offline_rate): the share of time a resident spends on their job cycles, the walking
## overhead added to each cycle (game seconds), and the share of the day each chronotype is up.
const OFFLINE_WORK_FRACTION := 0.3
const OFFLINE_CYCLE_OVERHEAD := 8.0
## (The share of the day each chronotype is up now comes from SLEEP_SCHEDULE: Schedule.active_share.)

# -------------------------------------------------------------------- sleep schedule
## Bedtime and wake time per chronotype, in clock hours (0-24). A resident's own times are these plus a stored offset
## (rolled once, +-SLEEP_BED_OFFSET / +-SLEEP_WAKE_OFFSET clock minutes) plus an optional daily jitter. "any" = flexible.
const SLEEP_SCHEDULE := {
	"day": {"bed": 22.0, "wake": 6.5},
	"night": {"bed": 5.5, "wake": 17.0},
	"any": {"bed": 1.5, "wake": 9.0},
}
const SLEEP_BED_OFFSET := 45.0
const SLEEP_WAKE_OFFSET := 30.0
## Daily jitter, +- clock minutes, rolled once per day from the island seed (0 = off).
const SLEEP_DAILY_JITTER := 10.0
## The windows count as lit at night (and dusk and dawn) while someone is awake inside: daylight below this.
const WINDOW_LIT_MAX_DAYLIGHT := 0.7
## Hard maximum of animals (chickens ...) one home object (a coop) may ever hold, whatever its data says.
const ANIMALS_MAX_PER_HOME := 8
## A waiting candidate wanders the island and gives up on the first evening bus this many days after arriving.
const CANDIDATE_STAY_DAYS := 3.0

# -------------------------------------------------------------------- saving
const MASK_PAD := 4.0  # px added around each upright object's canvas in the click-through window shape
const SAVE_VERSION := 19  # 19: several market stalls (`kiosk.stalls`, a shelf per stall id); 18: the store holds fish, produce and goods separately (`economy.stock` is a dictionary); 17: the decoration inventory (removed or bought but unplaced decorations) is part of the workshop state; 16: the hints-seen set lives in the save (not settings.cfg); 15: the workshop, its build queue and Markus; 14: work objects are placed by the player and may be unowned; 13: kiosk stock and the market stall's keeper; 12: placed objects (decorations, later buildings and work objects); 11: weeds are data-driven types with 3 growth stages (small, medium, large); 10: Miso is a normal resident; 9: animals, sleep offsets, worksite state
const AUTOSAVE_INTERVAL := 30.0

# ----------------------------------------------------------------------- characters: fishing rod and the hop
## Where the rod tip is, relative to the feet of a seated character (facing right; mirrored for left). The fishing line hangs from
## here, and the cliff-edge fishing spots (IslandMap) are placed so this point is over open sky. 16x16 characters.
const ROD_TIP := Vector2(13, -12)
## THE HOP: one little jump when a resident finishes work and moves on to a leisure activity (jump_up frame, then fall_down).
const HOP_HEIGHT := 4.0  # px the sprite rises (a purely visual offset; the logical position never moves)
const HOP_SECONDS := 0.36  # total duration
const HOP_PEAK := 0.5  # fraction of the duration at which the sprite switches from jump_up to fall_down
const HOP_VARIATION := 0.12  # +- fraction of random variation in the duration, per hop
## Skip the hop when Motion is Off ("reduce motion"). Set to true to keep it there too.
const HOP_IN_REDUCE_MOTION := false
## A click makes the character hop this many times (the react animation).
const REACT_HOPS := 2

# ------------------------------------------------------------------- fishing
const FISHING_ENABLED := true
## Game seconds between bites while fishing.
const FISH_WAIT_MIN := 5.0
const FISH_WAIT_MAX := 14.0
## Real seconds the bobber bobs before the catch comes up.
const FISH_BITE_SECONDS := 1.2
## How far the line hangs below the rod tip.
const FISH_LINE_LENGTH := 80.0 * FIXED_SCALE


# ------------------------------------------------------------------ bus, visitors and new residents
# All times are REAL seconds of play (not scaled by the game-speed button, never counted while the game
# is closed). The island should fill up slowly: few buses, few candidates.

## The timetable, as a fraction of the game day (0 = midnight, 0.5 = noon): the morning bus drops guests off, the evening
## bus picks them up. Dawn is 0.25 and dusk 0.75 (see TimeSystem.EVENTS).
const BUS_MORNING_FRACTION := 0.32
const BUS_EVENING_FRACTION := 0.78
## The evening bus waits at most this long for its visitors; then it calls them back (and 30 s later leaves anyway).
const VISIT_DWELL_CAP := 150.0
const VISIT_DWELL_FORCE := 30.0
## Passengers per bus (1 to this), and the chance that the first one is a would-be resident when no
## candidate is waiting yet. Only ONE candidate ever waits; everyone else is a plain visitor.
const BUS_PASSENGERS_MAX := 3
const CANDIDATE_CHANCE := 0.4
## The most residents the island can ever hold (the cat included, building keepers not); the main building's stage and the resident spots of
## other buildings (`spots` in placeables.json) add up to the cap, never above this.
const MAX_RESIDENTS := 10
## A declined candidate (or a resident asked to leave) can be offered again after this many buses.
const CANDIDATE_RETURN_BUSES := 3
## Bus canvas (px, power-of-two friendly 64x32), how far past the platform's end it hovers (cells),
## and how long it takes to arrive and leave.
const BUS_SIZE := Vector2(64, 32)
const BUS_STOP_CELLS := 4.8
const BUS_TRAVEL := 2.5
## Seconds between passengers stepping off the bus.
const BUS_UNLOAD_GAP := 1.2
## Person walking speed (island px per game second) and body size for the placeholder.
const VISITOR_SPEED := 22.0


# ------------------------------------------------------------------ resident jobs, activities and appeal
## Between cycles a working resident chooses job or activity: chance of a job cycle = WORK_SHARE_BASE
## x WORK_SHARE_PERIOD[time of day: night, dawn, day, dusk] x a mood factor (0.7 sad .. 1.3 happy), 0.1..0.9.
const WORK_SHARE_BASE := 0.6
const WORK_SHARE_PERIOD: Array[float] = [1.0, 0.7, 1.0, 0.7]
## A resident's mood runs 0..1, drifts back to 0.5 (per real second) and a click cheers them up.
const PERSON_MOOD_PER_CLICK := 0.2
const PERSON_MOOD_DRIFT := 0.003
## How strongly mood tilts activity choice: happy residents prefer lively activities, low ones calm ones.
const MOOD_ACTIVITY_EFFECT := 0.8
## Seconds the hand-off at the door takes when a resident goes indoors or comes out (fade in / out).
const INDOOR_FADE := 0.35
## ISLAND APPEAL (hidden): the sum of the 'appeal' of every service worker currently on duty, divided by
## APPEAL_FULL and capped at 1. It makes visitors buy more (Phase 4): the chance that a visitor who has
## budget buys is purchase_chance(appeal) = BASE x (1 + BONUS x appeal), at most MAX.
const APPEAL_FULL := 3.0
const APPEAL_PURCHASE_BONUS := 0.5
const PURCHASE_CHANCE_BASE := 0.6
const PURCHASE_CHANCE_MAX := 0.95


static func purchase_chance(appeal: float) -> float:
	return minf(PURCHASE_CHANCE_MAX, PURCHASE_CHANCE_BASE * (1.0 + APPEAL_PURCHASE_BONUS * clampf(appeal, 0.0, 1.0)))


# ------------------------------------------------------------------ economy (see Economy)
## The names the player sees. The ONLY place they are written: rename them here.
const UNIT_NAME := "fish"
const CURRENCY_NAME := "coins"
## Store size when a building stage does not say (`storage_cap` in home.json), and the cap nothing can exceed.
const STORAGE_CAP_DEFAULT := 20
const STOCK_HARD_MAX := 200
## Fill levels for a future pallet (or any stock display): `Economy.stock_fill_changed` reports how many of
## these thresholds (fractions of the cap) the stock has reached: 0 = empty, 4 = full.
const STOCK_LEVELS: Array[float] = [0.25, 0.5, 0.75, 1.0]
## Once full, resource jobs resume only when the stock falls below this share of the cap (no flip-flopping).
const STORE_RESUME_FRACTION := 0.9


# ------------------------------------------------------------------ carrying and delivery
## What a resident can carry before handing it in at the door (a pool entry can override it with
## `carry_capacity`). A resource job cycle that would not fit is preceded by a delivery.
const CARRY_CAPACITY_DEFAULT := 5
## Game seconds the hand-off at the door takes (the resident stands there; nobody goes inside).
const DELIVERY_SECONDS := 0.6
## Where the carry prop (a sack; art id "props.sack", placeholder drawn in code) sits relative to the
## carrier's feet when facing right (mirrored when facing left).
const CARRY_PROP_OFFSET := Vector2(5, -4)


# ------------------------------------------------------------------ the shop window and visitors buying
## ONE fixed price per unit (coins), and how many units a buying visitor takes (1 to N, limited by their
## budget and the stock). Money is earned only like this.
const UNIT_PRICE := 2
const BUY_UNITS_MIN := 1
const BUY_UNITS_MAX := 3
## Game seconds a visitor spends at the counter (the buy animation), and a shrug when the shelf is empty.
const BUY_SECONDS := 1.2
const SHRUG_SECONDS := 1.0
## A visitor who finds every waiting spot taken wanders for this many game seconds and tries again, at most
## SHOP_RETRIES times, then gives up and just wanders.
const SHOP_RETRY_WAIT := 15.0
const SHOP_RETRIES := 1

## The most a resident can ever carry, whatever a pool entry and the building's perk add up to.
const CARRY_HARD_MAX := 12
## Total units sold at the shop window that set the special flag "busy_shop" (see home.json flags).
const BUSY_SHOP_UNITS := 20

## The market stall (Phase 5). The kiosk's capacity is the placeable's `stock_cap`; the keeper fetches more when it falls to RESTOCK_FRACTION of it.
const KIOSK_RESTOCK_FRACTION := 0.3
## A customer waits in line at most this long (game seconds) for the keeper to restock, then wanders off unhappy.
const SHOP_PATIENCE := 40.0
## Pooled speech bubbles (purchase / closed / sold out ...): at most this many at once, each shown for BUBBLE_SECONDS.
const BUBBLE_CAP := 6
const BUBBLE_SECONDS := 2.5
## A resident who lacks their work object shows a bubble at most this often (real seconds).
const OWED_BUBBLE_REPEAT := 45.0
## No stall yet: a buying visitor shows a purchase bubble this often (game seconds), at most NOSTALL_BUBBLE_COUNT times a visit.
const NOSTALL_BUBBLE_REPEAT := 30.0
const NOSTALL_BUBBLE_COUNT := 2


# ------------------------------------------------------------------ soft tile claims (characters prefer free tiles)
## Candidate tiles are looked at within this many tiles (Chebyshev) of the chosen target: at most (2r+1)^2 tiles, so the cost is flat.
const CLAIM_RADIUS := 3
## A visitor asked to give way to a resident waits this long (real seconds, random in the range) before stepping aside.
const CLAIM_YIELD_DELAY := Vector2(0.4, 1.6)
## Characters sharing one tile are drawn this many whole pixels apart (visual only).
const CLAIM_SHARE_OFFSET := 4
## Debug only: how often (real seconds) the claim map is checked against the characters.
const CLAIM_SANITY_SECONDS := 5.0

# ------------------------------------------------------------------ favourite activities
## Preference multiplier for a resident's first, second and third favourite activity; everything else uses FAVOURITE_BASE.
## Multiplied with the resident's own `activities` weight, the time of day and mood (Person._pick_activity).
const FAVOURITE_WEIGHTS: Array[float] = [3.0, 2.0, 1.5]
const FAVOURITE_BASE := 1.0

# ------------------------------------------------------------------ the newer activities
## Feather collecting: how many tiles in a row they visit, how long they pause at each (game seconds) and how far from the cliff edge.
const FEATHER_STOPS := Vector2i(2, 4)
const FEATHER_PAUSE := 1.5
const FEATHER_EDGE_RADIUS := 2
## Feeding the chickens: chickens within this many tiles of the feeder walk over once, when the feeder arrives.
const CHICKEN_FEED_RADIUS := 4


# ------------------------------------------------------------------ placement mode
## How see-through the ghost is while placing (0..1).
const GHOST_ALPHA := 0.5
## The workshop (Phase 7): the builder works this long (game seconds) at each spot, and a put-away or moved object refunds this share of its price.
const BUILD_SECONDS := 6.0

## SEATS (scripts/autoload/seats.gd): how long a diner sits, how
## many visitors who shop try the restaurant first, and how often a wandering visitor sits on a decoration seat for a while (and for how long).
const MEAL_SECONDS := 10.0
const DINE_CHANCE := 0.5
const WALKIN_DINE_CHANCE := 0.25  # a visitor who did not come to shop is hungry
const DINE_AFTER_CHANCE := 0.35  # a visitor who has finished at a stall sits down for a meal
const SIT_CHANCE := 0.3
const SIT_SECONDS := [6.0, 14.0]
const GROUND_SECONDS := 1.5  # the Groundskeeper works this long on each ordered tile (game seconds), then hops
## Building keepers (Markus, Gunther, the stall keepers ...) work this much faster per upgrade level of their building: level II = x1.15,
## level III = x1.30. Their timed work (building, laying a tile, serving at the counter) is divided by it; walking speed does not change.
const KEEPER_SPEED_PER_LEVEL := 0.15
const REFUND_FRACTION := 0.5
## Remove mode (Phase 3): how long the "Undo" bubble stays next to the tile of the thing you just removed, in real seconds.
const UNDO_SECONDS := 6.0
## Edit modes: the dim sits at this z, the objects you can click are raised just above it, the highlight above them (all absolute).
const EDIT_DIM_Z := 144
const EDIT_RAISE_Z := 145
const EDIT_HIGHLIGHT_Z := 146
## Onboarding hints (Phase 8): one at a time, on screen this long (real seconds), then this long before the next one.
const HINT_SECONDS := 8.0
const HINT_COOLDOWN := 20.0
## Seasons and weather (Phase 9): a block of real time keeps one weather; the tint crossfades over WEATHER_FADE seconds; at most this many rain/snow particles.
const WEATHER_BLOCK_HOURS := 3.0
const WEATHER_FADE := 2.0
const WEATHER_MAX_PARTICLES := 64
## How often the season and weather are re-evaluated (real seconds); they also run at launch.
const SEASON_CHECK_SECONDS := 3600.0
## Cosmetic cloud shadows (scripts/cloud_shadow.gd): noise scrolling over the land at all times. How much cloud and how dark
## depends on the weather ("clouds" in content/world/seasons.json). Z is below speech bubbles (20); scale = pixels per noise tile;
## bands = soft edge in this many steps (0 = smooth).
## Paint mode (scripts/ground_paint.gd): how visible buildings and objects stay (0 = invisible) so the tiles behind them show.
const PAINT_FADE_ALPHA := 0.3
const CLOUD_SHADOW_Z := 10
const CLOUD_SCALE := 1000.0
const CLOUD_BANDS := 4
