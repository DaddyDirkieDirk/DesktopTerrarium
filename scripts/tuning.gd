class_name Tuning
extends RefCounted
## Every tunable number for the game lives here (timers, costs, densities, rates).
## Per-species numbers (water use, light range, growth time) stay in the
## species .tres files so new content needs no code. Later phases add fish
## drop rates and windmill tiers as data files too, with their global knobs here.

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

# ---------------------------------------------------------------------- time
const DAY_LENGTH := 180.0  # real seconds per in-game day at 1x
const SPEEDS: Array[float] = [1.0, 4.0, 16.0]
const START_DAY_FRACTION := 0.3
## Light the plants get = SUN_WEIGHT * daylight + LAMP_WEIGHT * lamp dial.
const SUN_WEIGHT := 0.4
const LAMP_WEIGHT := 0.6

# ------------------------------------------------------------ island geometry
const GRID := 7
const TILE := Vector2(88, 44)
## Height of the earth band under the grass, and how far the rocky
## underside hangs below that.
const THICKNESS := 26.0
const UNDERSIDE_DEPTH := 70.0
## Extra clickable height above the island for tall objects (plants, windmill).
const OBJECT_PAD := 90.0
## Where the island sits in the window.
const ISLAND_ORIGIN := Vector2(350, 116)
## How far the dock overlaps the rock tip so the click-through mask is one shape.
const DOCK_OVERLAP := 10.0
## Cells kept free for later phases (house, windmill).
const HOUSE_CELL := Vector2i(1, 1)
const WINDMILL_CELL := Vector2i(4, 1)
const RESERVED_CELLS: Array[Vector2i] = [HOUSE_CELL, WINDMILL_CELL]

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
const INITIAL_PLANTS_MIN := 9
const INITIAL_PLANTS_MAX := 12
## Chance of seed / sprout / mature / flowering on a freshly generated island.
const INITIAL_STAGE_WEIGHTS: Array[float] = [0.15, 0.30, 0.35, 0.20]
const INITIAL_ROCKS := 4
const INITIAL_FLOWER_PATCHES := 5
const INITIAL_TUFTS := 8
const INITIAL_CREATURES := 2

## Density cap for plants on the island.
const MAX_PLANTS := 18
## Game seconds between new plants.
const SPAWN_INTERVAL := 120.0
## Chance a new plant grows near a mature plant of its own species.
const SPAWN_SPREAD_CHANCE := 0.7
const SPAWN_SPREAD_RADIUS := 2
## Game seconds a critter rests between strolls (walking forces repaints, so keep it calm).
const CREATURE_WAIT_MIN := 10.0
const CREATURE_WAIT_MAX := 30.0
const MAX_WILD_CREATURES := 3
const CREATURE_SPAWN_INTERVAL := 300.0

# ------------------------------------------------------------ offline progress
const OFFLINE_CAP_SECONDS := 8.0 * 3600.0
## Fraction of away time that counts (idle games usually pay less offline).
const OFFLINE_EFFICIENCY := 0.5
const OFFLINE_STEP := 30.0
## Show a "welcome back" message after at least this many seconds away.
const OFFLINE_MIN_NOTICE := 60.0

# -------------------------------------------------------------------- saving
const SAVE_VERSION := 2
const AUTOSAVE_INTERVAL := 30.0
