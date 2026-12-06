# Desktop Terrarium - design notes

A small transparent, always-on-top desktop "sticker" idle game (Godot 4.7, GL Compatibility,
GDScript). A floating isometric island mostly runs itself; the player checks in, waters things,
and upgrades over time. Pillars: calm (no timers to beat, no losing), discovery (journal of
species unlocked by pairings), charm (everything reacts to touch, light and time of day).

## Code map

| Area | Files |
|---|---|
| Tunables | `scripts/tuning.gd` - every global number (timers, densities, rates, costs, FPS). Per-species numbers live in the species `.tres` files. |
| Data | `scripts/data/` (`SpeciesData`, `CombinationData`) and `content/species/*.tres`, `content/combinations/*.tres`. Add content by adding files; no code changes. |
| Autoloads | `Content` (loads data), `TimeSystem` (day/night, speed, light dial), `Journal` (discovered species), `SaveSystem` (versioned JSON save). |
| Island | `scripts/terrarium.gd` (`Terrarium`): drawing (cliff edges, hanging rock), slow simulation tick, spawner, combinations, input, save state. `island_shape.gd` generates the land mask from a seed; `island_map.gd` (`IslandMap`) holds everything derived from it: land queries, edge pieces, the obstacle layer, pathfinding, fishing spots, windmill site and the window outline; `island_generator.gd` fills a new island with plants and decor. |
| Things on the island | `plant.gd`, `creature.gd`, `decor.gd`, `fx.gd`. |
| Art | `scripts/autoload/art.gd` (`Art`) loads every sprite by name from `art/sprites.json`; `island_placeholder.gd` is the code-drawn tile look; `debug_overlay.gd` is the F3 overlay; `tools/make_placeholders.gd` renders the placeholders to PNG. See `ART_GUIDE.md` and "Art pipeline" below. |
| UI | `scripts/ui/hud.gd` - one dock under the island, plus the journal overlay. |
| Window | `scripts/desktop_mode.gd` - transparent/borderless/always-on-top window, click-through mask, move and quit, remembered position. F9 toggles a normal window. |

## How the island runs

- **Slow tick, not per-frame.** `Terrarium` runs a `Timer` every `Tuning.SIM_TICK` seconds that
  advances plants, spawning and combinations. Plants only repaint when something visible changed;
  creatures only run per frame while walking; the "watered" wobble runs for under a second.
- **Seeded island.** A new save picks a seed, stored in the save file. `IslandGenerator` uses it for the
  starting plants (mixed growth stages), rocks, flower patches and tufts. Later spawns use one RNG
  stream per spawn event (seed + spawn counter), so they do not depend on frame timing.
- **Spawning.** Every `SPAWN_INTERVAL` game seconds a plant of a discovered species appears
  (usually near a mature plant of its own kind) until `MAX_PLANTS`. Species opt in via `spawn_weight`.
- **Water.** Plants are topped up by ambient rain to `AMBIENT_WATER_CAP`; watering by hand gives a
  growth bonus while above `WATER_BONUS_THRESHOLD`.
- **Manual placement** (drag from a palette, scoop tool) is kept behind
  `Tuning.ALLOW_MANUAL_PLACEMENT` / `Terrarium.allow_manual_placement` (M toggles it for testing).
- **Offline progress.** On launch the island simulates `min(time away, 8h) * OFFLINE_EFFICIENCY`
  in `OFFLINE_STEP` chunks (plant growth, spawning, day/night). Critters just stay put.

## The cat

`scripts/cat.gd` (`Cat`) is a humanoid cat driven by a state machine: IDLE, WANDER, WALK_TO_SPOT (then FISH or NAP),
and REACT (a click, which resumes whatever it was doing). Stamina (walking tires, napping restores) and mood (clicks
cheer it up, drifts back to neutral) are minimal. Timed states use a `Timer`; the cat only runs per frame while walking
or reacting. All its numbers are in `Tuning` (`CAT_*`).

- **Art slots:** each animation (`idle`, `walk`, `sit`, `fish`, `nap`, `react`) is a sheet `cat.<name>` in `art/sprites.json`
  (PNGs in `art/cat/`); missing ones fall back to the placeholder drawing. See `ART_GUIDE.md`.
- **Sound hooks:** `Sfx.play("id")` plays `res://audio/sfx/<id>.ogg|wav|mp3` if present, else nothing (`audio/sfx/README.md`).
- **Spots:** fishing happens at cliff-edge cells chosen per island (`IslandMap.fish_spots`): land cells with open sky on the side
  she faces, where the whole line hangs over empty cells, reachable by path. Napping happens in an open cell beside the windmill.
  Fishing spots and the windmill footprint are reserved from plant spawning.
- **Walking:** the cat and the critters follow grid paths (`AStarGrid2D`, `IslandMap.find_path`) that treat sky and obstacle-layer cells as solid.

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

## Wind and foliage reaction

- `Wind` (autoload) publishes the wind as global shader parameters (`wind_dir`, `wind_time`,
  `wind_base`, `wind_gust`, ...), all from `Tuning`. The gust wave and per-plant phase are computed in
  `shaders/sway.gdshader`, so no script runs per plant.
- The shader weights each vertex by its height above the node origin (`-VERTEX.y`); vertices with
  alpha under 0.5 (shadows) stay put. Real sprites need their origin at the plant's base.
- Which kinds sway, how much, and how much they react to walkers: `Tuning.SWAY` (key = decor kind or
  plant shape). `Wind.material_for(key)` shares one material per distinct setting, so batching holds.
- Walk-through reaction: 2D has no per-instance shader parameters (tested on 4.7.2), so movers call
  `Wind.touch()` when they enter a tile or walk `PUSH_STEP_DISTANCE`. That writes a 32x16 float data
  texture (`push_map`) for the 3x3 tiles around them; the shader reads its tile's touch time, direction
  and mover position and computes the damped wobble from `wind_time`.
- Motion level scales `wind_sway_pixels` and `push_pixels`; at Off, `Wind.touch` does nothing.

## Fishing

At a side corner the cat sits with a rod; the line and bobber hang below the island in open air. While in the FISH state
a bite timer fires after a random wait (`FISH_WAIT_MIN/MAX`, game seconds), a short tug animation plays, and a fish is
drawn from `Content.pick_fish` (weighted by rarity; some fish are more common at night). A catch calls
`Inventory.record_catch` (adds the fish's `value` to the "fish" resource and bumps the catch log), pops a fish effect and
plays the `fish_catch` sound hook. Rare catches also show a toast. Offline, fishing is simulated at
`FISH_OFFLINE_FRACTION` of the counted time, capped by `FISH_OFFLINE_MAX_CATCHES`. Fish types are `.tres` files in
`content/fish/`. The cat's state, position and timers are saved and restored on launch.

`Inventory` (autoload) holds resources and the catch log; `can_afford` / `spend` are for upgrade costs in Phase 4.

**Window mask note:** on Windows the click-through mask is a window region, which clips drawing as well as input.
Everything visible (cat, rod, line, future windmill blades) must fit inside `Terrarium.mask_polygon()`; tune `MASK_*` in `Tuning`.

## Windmill

`scripts/windmill.gd` stands on a **3x3 footprint** that `IslandShape.find_site` picks during island generation: the most central
spot with a full 5x5 block of land, so a ring of land surrounds it and it never touches a cliff. The 9 footprint cells are
reserved and put on the obstacle layer (`IslandMap.blocked`), so the cat and the critters path around it and nothing spawns inside.
The 16 ring cells (`IslandMap.keep_clear`) never get rocks or flower patches, and no obstacle may cut the walkable island in two
(`IslandMap.can_block`), so she can always walk around it. She naps on the ring. It is drawn `Tuning.WINDMILL_SCALE` times its design
size and y-sorted by its centre, so she appears behind it to the north and in front of it to the south. The window shape gets
`WINDMILL_HEIGHT` / `WINDMILL_REACH` of extra room above it so the sails are never clipped.

It starts **broken** (tier 0: crooked planks, one ragged sail, no spinning). Click it to open a small panel, placed beside it,
with the next tier's effect and cost and a Repair/Upgrade button; the cost is paid from `Inventory`.

Tiers are data: `content/windmill/tier_N.tres` (`WindmillTierData`) set the cost, the effects (`growth_mult` for all plants, and
`flour_per_minute`, a slow passive resource), and the look (sail count and length, colours, damage). Add a tier by adding a file.
The growth boost is passed into `Plant.simulate`, and flour is produced in the island tick, so offline catch-up covers both.
The saved tier is `terrarium.windmill`. The sails turn in short gusts (`WINDMILL_GUST_*`) so the window only repaints now and then.

Later obstacles (plant pots, decorations) go through `IslandMap.can_block` and `set_blocked`, and are avoided the same way.

Tiers are data: `content/windmill/tier_N.tres` (`WindmillTierData`) set the cost, the effects (`growth_mult` for all plants, and
`flour_per_minute`, a slow passive resource), and the look (sail count and length, colours, damage). Add a tier by adding a file.
The growth boost is passed into `Plant.simulate`, and flour is produced in the island tick, so offline catch-up covers both.
The saved tier is `terrarium.windmill`. The sails turn in short gusts (`WINDMILL_GUST_*`) so the window only repaints now and then.

## Island shape

The island is a blob of land cells on a `Tuning.GRID` x `Tuning.GRID` (16) mask, `1` = land, `0` = open sky.
`IslandShape.generate(seed)` builds it: an ellipse of the wanted area, a noisy coastline, a few cellular-automata smoothing passes,
only the largest connected region kept, holes filled. It retries until the land count is within `Tuning.LAND_MIN..LAND_MAX` and a
5x5 block of land exists for the windmill. The mask is stored in the save (`terrarium.land`), so later tuning changes cannot reshape
an existing island; a save without one regenerates the mask from its seed.

Everything asks `Terrarium.is_land(c)` (or `map.is_walkable(c)`: land and not blocked). Nothing spawns on sky, reserved or blocked cells.
`IslandMap.blocked` is the shared obstacle layer (rocks use it; the windmill, pots and decorations can too) via `set_blocked`.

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
  and spawning, wandering and fishing all use the same two functions. New plants and obstacles are
  not put on diagonal cells (`is_free_for_plant`, `can_block`); plants already saved there are drawn
  at the anchor.
- **Fishing:** a vertical diagonal cliff is fishable facing outward (diag_e faces right, diag_w
  left). A flat diagonal is tried too, but the line test usually rejects it (neighbouring land is in
  the way), so it is rare. The line must hang over empty sky on every sample.
- **Underside:** the hanging rock is drawn from `IslandMap.front_edges`, the outline of the union of
  the true cell shapes, so it follows diagonals, steps and straight cliffs with no gaps.
- **Generator:** `IslandShape.tidy` removes one-cell spikes and fills one-cell gaps and channels.
- **Windmill:** its 5 x 5 all-land block never contains a diagonal in its 3 x 3 footprint.

## Art pipeline

All sprites are PNG sheets under `art/<folder>/`, listed in `art/sprites.json` (id -> file, frame size, frame count,
columns, fps, loop, pivot, optional names/symmetry/margin). `Art.sheet(id)` returns the sheet or `null`; every drawing
site does `if not Art.draw(...): <placeholder code>`, so a missing file, a wrong size (one logged warning, `Art:`),
or an unlisted sheet falls back to the built-in drawing for that asset only. `Art` reads the PNG straight from disk
when it can (F6 reloads manifest and images while the game runs) and through the importer otherwise (exports).

- Sheets: `tiles.atlas`, `plants.<species>`, `grass.tuft|flower|rock`, `cat.<anim>`, `creatures.<species>`, `windmill.ground|tower_N|sails_N`,
  `effects.heart|sparkle|drop|cloud`, `fish.pop`, `icons.*` (not shown yet), `ui.panel` (nine-patch). `tiles.underside` is optional.
- Placeholders are the old code drawing, rendered by `tools/make_placeholders.gd` (frame size and pivot are measured from the drawing).
  `Plant.bare`, `Creature.bare` and `Cat.bare` exist only for that tool (no night glow, no ground shadow, no brain).
- What stays in code even with art: plant wilt tint and the watered lean, mushroom/firefly night glow, creature hop, shadow and "z z",
  the fishing line, effect fade and motion, the cat's react timing (frame follows progress).
- Sway: the wind shader works on any art. The vertex origin is the node origin, so the pivot must be the base. A sprite
  is a 4-vertex quad, so it leans as one piece (the code-drawn placeholders bend at more points).
- Pixel settings: nearest filter, no mipmaps, lossless import, `snap_2d_*` on, stretch mode `canvas_items` with
  `scale_mode = integer`, base window 960x820, window scale 1x/2x/3x (`Settings.window_scale`, only sizes that fit the screen).
- F3 (`DebugOverlay`): tile outlines, diagonal cuts, walkable and blocked cells, sprite pivots, windmill 3x3 footprint.
- Not done by design: the hanging rock stays procedural unless `tiles.underside` is listed (one image cannot follow every
  island's outline); edge tiles are one image per piece, so the per-cell checker shade of placeholder edge tiles is gone.

## Save file

`user://terrarium_save.json`, `version` = `Tuning.SAVE_VERSION` (currently 4). It stores the island seed **and the land mask**,
spawn counters, plants/critters, decorations, the windmill tier, the cat's state, journal, resources, clock, window position and a
`saved_at` timestamp. The version history is at the top of `scripts/autoload/save_system.gd`.

**Migration** (`SaveSystem._migrate`, `Terrarium.migrate_state`): the old file is archived next to the save as
`terrarium_save.vN.bak.json`.
- Versions 2 and 3 (square islands): the island is regenerated from the saved seed in the new shape. Plants and critters keep their
  species and growth and move to the nearest free land to where they were (around the middle of the new island); the windmill tier,
  journal, resources, clock and spawn timers carry over; rocks, flowers and grass are scattered afresh; the cat is placed anew.
  A message says how many plants moved.
- Version 3 saves that already contain a land mask were written by this island format before the version bump and load as they are.
- Version 1 has no seed: journal, resources and clock carry over and a new island is made.
- Unreadable saves and saves from a newer game are archived, ignored, and a new island starts, with a message.

To change the format later: bump `SAVE_VERSION`, add a note to the history, and add a branch in `_migrate`.

## Roadmap (this is the current plan)

1. Auto-populated island, placement behind a flag - done.
2. Cat character with a state machine and swappable art slots - done.
3. Fishing off the island edge and a fish resource (fish types as data) - done.
4. A broken windmill with data-defined upgrade tiers - done (the house was removed again in the island rework).
