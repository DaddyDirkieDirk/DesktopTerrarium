class_name Tuning
extends RefCounted
## Every tunable number for the game lives here (timers, costs, densities, rates).
## Per-species numbers (water use, light range, growth time) stay in the
## species .tres files so new content needs no code. Later phases add fish
## drop rates and windmill tiers as data files too, with their global knobs here.

# ------------------------------------------------------------------ tile size
## THE size setting. Width in pixels of one tile (the isometric diamond is TILE_SIZE wide and
## half as tall). Everything with a pixel size below derives from it through TILE_SCALE.
const TILE_SIZE := 32
## The game was first tuned with 88 px tiles. Pixel values below are written as those "design
## pixels" times TILE_SCALE, so they scale with TILE_SIZE (TILE_SCALE is exactly 1.0 at 88). Use TILE_SCALE for any new
## number that is a distance or size on screen.
const TILE_SCALE := TILE_SIZE / 88.0

# --------------------------------------------------------------- performance
## Every drawn frame costs real CPU with a transparent window (about 1% of a core
## per frame-per-second on the dev machine), so the cap is low while nothing is
## being touched and rises briefly after mouse or keyboard input.
const IDLE_FPS := 12
const INTERACTIVE_FPS := 30
const INTERACTIVE_HOLD := 2.0  # seconds to stay at INTERACTIVE_FPS after input
const LOW_PROCESSOR_SLEEP_USEC := 33000
## Real seconds between plant / spawner / combination updates.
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
const WIND_GUST_SPEED := 70.0 * TILE_SCALE
const WIND_GUST_WAVELENGTH := 520.0 * TILE_SCALE
## Small fast flutter on top of the breeze (radians per second).
const WIND_FLUTTER_SPEED := 2.2
## Tip offset in local pixels at strength 1.0 for a sway amount of 1.0.
const WIND_SWAY_PIXELS := 22.0 * TILE_SCALE
## Move foliage in whole canvas pixels (true: crisp pixel-art steps) or smoothly in sub-pixel
## amounts (false). Try both: with small 32 px tiles the steps are coarse but never shimmer.
const WIND_SNAP_PIXELS := true
## Sway per kind of decor (the key is the decor kind) or plant shape. `amount`
## scales the sway (0 = still), `height` is the blade height in local px that counts
## as "full tip": a bigger plant needs a bigger value so it does not whip around.
## `push` is how strongly it bends when the cat or a critter walks past (0 = not at all).
## Anything not listed does not sway (rocks, the windmill).
const SWAY := {
	"tuft": {"amount": 1.0, "height": 14.0 * TILE_SCALE, "push": 1.0},
	"flower": {"amount": 0.6, "height": 16.0 * TILE_SCALE, "push": 0.6},
	"moss": {"amount": 0.5, "height": 18.0 * TILE_SCALE, "push": 0.4},
	"vine": {"amount": 0.7, "height": 40.0 * TILE_SCALE, "push": 0.3},
	"fern": {"amount": 0.7, "height": 52.0 * TILE_SCALE, "push": 0.4},
	"mushroom": {"amount": 0.3, "height": 20.0 * TILE_SCALE, "push": 0.0},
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
const PUSH_RADIUS := 75.0 * TILE_SCALE
## How much of the wind direction is added to the push direction.
const PUSH_WIND_BEND := 0.35
## A mover touches the grass on entering a tile, or after walking this far (island px).
const PUSH_STEP_DISTANCE := 28.0 * TILE_SCALE
## Push weight of the cat; critters use CREATURE_PUSH scaled by speed / PUSH_SPEED_REF.
const CAT_PUSH := 1.0
const CREATURE_PUSH := 0.6
const PUSH_SPEED_REF := 40.0 * TILE_SCALE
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
## Windmill sail speed follows the wind: this multiplier at calm and at a gust crest.
const WINDMILL_WIND_MIN := 0.5
const WINDMILL_WIND_MAX := 1.5

# ---------------------------------------------------------------------- time
const DAY_LENGTH := 180.0  # real seconds per in-game day at 1x
const SPEEDS: Array[float] = [1.0, 4.0, 16.0]
const START_DAY_FRACTION := 0.3
## Light the plants get = SUN_WEIGHT * daylight + LAMP_WEIGHT * lamp dial.
const SUN_WEIGHT := 0.4
const LAMP_WEIGHT := 0.6

# ------------------------------------------------------------ island geometry
## The island is an irregular blob of land cells on a GRID x GRID mask (see IslandShape).
const GRID := 16
const TILE := Vector2(TILE_SIZE, TILE_SIZE * 0.5)
## Wanted land tile count per island (the generator retries until it lands in the range).
const LAND_MIN := 60
const LAND_MAX := 120
## Height of the earth/cliff band under the grass, and how far the hanging rock
## underside reaches below that (at the centre).
const THICKNESS := TILE_SIZE * 0.3125  # 10 px at 32
const UNDERSIDE_DEPTH := TILE_SIZE * 0.9375  # 30 px at 32
## Shape generation: how lumpy the coastline is (fraction of the radius), and the noise scale.
const SHAPE_NOISE_AMOUNT := 0.28
const SHAPE_NOISE_FREQ := 0.22
const SHAPE_SMOOTH_PASSES := 2
## IMPORTANT: on Windows the click-through shape also CLIPS DRAWING, so it must cover
## everything visible: plants, the cat, the fishing line and the windmill blades.
## The shape is the convex hull of every land cell plus these allowances (island units):
## headroom above each cell for tall objects (plants, windmill), ...
const OBJECT_PAD := 90.0 * TILE_SCALE
## ... room beside a fishing spot for the rod and line, and the cloud under it.
const MASK_SIDE_PAD := 40.0 * TILE_SCALE
const MASK_LINE_DEPTH := 90.0 * TILE_SCALE
## The island is drawn 1:1 (never scaled), so pixel art stays crisp. BASE window size in game
## pixels; the player picks a whole-number window scale (Settings.window_scale) on top of it.
const WINDOW_SIZE := Vector2(11.0, 9.5) * TILE_SIZE  # 352x304 at 32
const WINDOW_SCALES: Array[int] = [1, 2, 3, 4, 5]
const DEFAULT_WINDOW_SCALE := 3
const WINDOW_MARGIN := 12.0 * TILE_SCALE
## Lowest window y the rock tip may reach (the dock hangs below it).
const TIP_MAX_Y := 9.5 * TILE_SIZE - 140.0 * TILE_SCALE
const WINDOW_CENTER_X := 11.0 * TILE_SIZE * 0.5
## How far the dock overlaps the rock tip so the click-through mask is one shape.
const DOCK_OVERLAP := 10.0 * TILE_SCALE
## Fishing spots: cliff-edge cells where the cat can sit with the line hanging in open sky.
## How many are chosen per island, and how far apart (in cells) at least.
const FISH_SPOT_COUNT := 4
const FISH_SPOT_MIN_GAP := 4

# ----------------------------------------------------------- manual placement
## Player-placed plants/critters and the scoop. Off for the idle game; the code
## stays for later (pots, decorations). M toggles it at runtime for testing.
const ALLOW_MANUAL_PLACEMENT := false
const MAX_CREATURES_MANUAL := 12

# -------------------------------------------------------------------- plants
const WATER_AMOUNT := 0.45  # one watering-can click
## Rain/dew keeps plants watered by themselves up to this level (0..1)...
const AMBIENT_WATER_CAP := 0.6
const AMBIENT_WATER_RATE := 0.02  # per second
## ...and well-watered plants (watering can) grow faster.
const WATER_BONUS_THRESHOLD := 0.7
const WATER_BONUS := 0.5  # +50% growth speed
const NUTRIENT_USE := 0.008
const NUTRIENT_REGEN := 0.004
const WILT_RATE := 0.01
const WILT_RECOVER := 0.05
const COMBO_DECAY := 0.5  # progress lost per second when the pair is apart

# ----------------------------------------------------------- generation/spawn
## Initial content as a fraction of the land tile count.
const INITIAL_PLANTS_MIN_FRAC := 0.22
const INITIAL_PLANTS_MAX_FRAC := 0.30
## Chance of seed / sprout / mature / flowering on a freshly generated island.
const INITIAL_STAGE_WEIGHTS: Array[float] = [0.15, 0.30, 0.35, 0.20]
const INITIAL_ROCKS_FRAC := 0.06
const INITIAL_FLOWER_FRAC := 0.08
const INITIAL_TUFTS_FRAC := 0.20
const INITIAL_CREATURES := 3

## Density cap for plants on the island.
const MAX_PLANTS_FRAC := 0.55  # of the land tile count
## Game seconds between new plants.
const SPAWN_INTERVAL := 60.0
## Chance a new plant grows near a mature plant of its own species.
const SPAWN_SPREAD_CHANCE := 0.7
const SPAWN_SPREAD_RADIUS := 2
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

# -------------------------------------------------------------------- saving
const SAVE_VERSION := 4
const AUTOSAVE_INTERVAL := 30.0

# ----------------------------------------------------------------------- cat
const CAT_NAME := "Miso"
const CAT_SPEED := 48.0 * TILE_SCALE  # pixels per game second
## Game seconds spent in each state (CAT_SIT is one fishing session).
const CAT_IDLE_MIN := 4.0
const CAT_IDLE_MAX := 10.0
const CAT_SIT_MIN := 20.0
const CAT_SIT_MAX := 50.0
const CAT_NAP_MIN := 40.0
const CAT_NAP_MAX := 90.0
const CAT_WANDER_RADIUS := 3
## Relative odds of what the cat does after idling.
const CAT_WEIGHT_WANDER := 0.45
const CAT_WEIGHT_FISH := 0.30
const CAT_WEIGHT_NAP := 0.15
const CAT_WEIGHT_IDLE := 0.10
const CAT_NIGHT_NAP_BOOST := 3.0  # nap odds multiplier at night
## Stamina runs 0..1: walking tires the cat, napping restores it.
const CAT_STAMINA_WALK_DRAIN := 0.004  # per game second walking
const CAT_STAMINA_REST_DRAIN := 0.0005  # per game second sitting or idling
const CAT_STAMINA_NAP_RESTORE := 0.01  # per game second napping
const CAT_TIRED_BELOW := 0.25  # a tired cat goes to nap
## Mood runs 0..1 and drifts back to 0.5; clicks cheer the cat up.
const CAT_MOOD_PER_CLICK := 0.2
const CAT_MOOD_DRIFT := 0.0015  # per game second
const CAT_REACT_SECONDS := 1.2  # real seconds
## Where the rod tip is, relative to the cat's feet (facing right; mirrored for left).
## Phase 3 hangs the fishing line from here.
const CAT_ROD_TIP := Vector2(40, -50) * TILE_SCALE

# ------------------------------------------------------------------- fishing
const FISHING_ENABLED := true
## Game seconds between bites while fishing.
const FISH_WAIT_MIN := 5.0
const FISH_WAIT_MAX := 14.0
## Real seconds the bobber bobs before the catch comes up.
const FISH_BITE_SECONDS := 1.2
## How far the line hangs below the rod tip.
const FISH_LINE_LENGTH := 80.0 * TILE_SCALE
## Rare and better catches get a message (0 common, 1 uncommon, 2 rare, 3 legendary).
const FISH_TOAST_MIN_RARITY := 2
## Offline fishing: the share of away time the cat spends fishing, and a safety cap.
const FISH_OFFLINE_FRACTION := 0.3
const FISH_OFFLINE_MAX_CATCHES := 600

# ------------------------------------------------------------------- windmill
## Tiers (cost, effect, look) are data: content/windmill/tier_N.tres.
## The sails turn in short gusts (cheap), every few seconds of real time.
const WINDMILL_GUST_MIN := 20.0
const WINDMILL_GUST_MAX := 45.0
const WINDMILL_GUST_SECONDS := 4.0
const WINDMILL_SPIN_SPEED := 2.4  # radians per second at full gust
## The windmill stands on a 3x3 footprint and is drawn this much larger than its design size.
const WINDMILL_SCALE := 2.4 * TILE_SCALE
## Headroom and sideways reach the window shape must allow above the windmill (island units).
const WINDMILL_HEIGHT := 250.0 * TILE_SCALE
const WINDMILL_REACH := 100.0 * TILE_SCALE
