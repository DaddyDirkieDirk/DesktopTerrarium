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
| Island | `scripts/terrarium.gd` (`Terrarium`): grid math, drawing, slow simulation tick, spawner, combinations, input, save state. `island_generator.gd` builds a new island from a seed. |
| Things on the island | `plant.gd`, `creature.gd`, `decor.gd`, `fx.gd`. |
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

## Idle CPU

Drawing a frame in a transparent window is the expensive part (about 1% of a core per frame per
second on the dev machine), so the game draws as few frames as possible: the engine's low-processor
mode skips frames where nothing changed, the frame cap is `IDLE_FPS` unless there was mouse or
keyboard input in the last `INTERACTIVE_HOLD` seconds, critters rest 10-30 game seconds between
strolls, and the clock and day/night tint refresh every couple of seconds.

## Save file

`user://terrarium_save.json`, `version` = `Tuning.SAVE_VERSION` (currently 2). Version 2 stores the
island seed, spawn counters, plants/critters, decorations, journal, clock, window position and a
`saved_at` timestamp. A version 1 save keeps its journal and clock, the island is regenerated, and the
old file is archived as `terrarium_save.v1.bak.json`. Unreadable or newer saves are archived the same
way and a new island is started, with a message shown to the player.

## Roadmap (this is the current plan)

1. Auto-populated island, placement behind a flag - done.
2. Cat character with a state machine and swappable art slots.
3. Fishing off the island edge and a fish resource (fish types as data).
4. House, then a broken windmill with data-defined upgrade tiers.
