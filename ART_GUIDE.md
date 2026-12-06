# Art guide

Everything you see in the game can be replaced by a PNG without touching code. Today every PNG
under `art/` is a **placeholder**: the game's old code-drawn look, rendered to image files at the
right sizes. Overwrite a file with your own art of the **same size** and the game uses it.

If a file is missing, has the wrong size or is not listed, the game logs one warning
(`Art: art/cat/walk.png is 100x100 but sprites.json expects 296x114 ...`) and draws the built-in
placeholder for that one asset. It never crashes, and you can replace assets one at a time.

## The pieces

| What | Where |
|---|---|
| The PNGs | `art/<folder>/*.png` (map below) |
| What each PNG is: frame size, frame count, speed, loop, pivot | `art/sprites.json` (one line per sheet, edit by hand) |
| Loader | `scripts/autoload/art.gd` (`Art`) |
| Blank templates to paint on | `art/templates/` |
| Debug overlay | **F3** in game |
| Reload art while the game runs | **F6** in game |
| Re-create all placeholders | `godot --path . res://tools/make_placeholders.tscn` (overwrites every PNG) |

## Folder map

```
art/
  sprites.json          the list of sheets (sizes, frames, fps, pivots)
  tiles/                island tile atlas (tiles_atlas.png)
  plants/               one sheet per plant species (4 growth stages)
  grass/                tufts, flower patches, rocks (variants)
  cat/                  one sheet per cat animation
  creatures/            one sheet per critter species
  fish/                 the fish that hops out of the clouds
  windmill/             ground patch, tower per tier, sails per tier
  effects/              heart, sparkle, water drop, cloud
  icons/                small icons (fish, flour)
  ui/                   the dock/panel background (nine-patch)
  templates/            blank guides to paint on (not used by the game)
```

## Every asset

`Size` is the whole PNG. `Frames` is count x frame size. Frames run left to right. The pivot is
the point of the frame that the game puts on the thing's position, counted in pixels from the
frame's top-left.

| Sheet id | File | Size | Frames | Speed | Pivot |
|---|---|---|---|---|---|
| `cat.fish` | `art/cat/fish.png` | 74x114 | 1 x 74x114 | - | (32, 106) |
| `cat.idle` | `art/cat/idle.png` | 74x114 | 1 x 74x114 | - | (32, 106) |
| `cat.nap` | `art/cat/nap.png` | 74x114 | 1 x 74x114 | - | (32, 106) |
| `cat.react` | `art/cat/react.png` | 296x114 | 4 x 74x114 | 3.3 fps, plays once | (32, 106) |
| `cat.sit` | `art/cat/sit.png` | 74x114 | 1 x 74x114 | - | (32, 106) |
| `cat.walk` | `art/cat/walk.png` | 296x114 | 4 x 74x114 | 6 fps, loops | (32, 106) |
| `creatures.beetle` | `art/creatures/beetle.png` | 108x19 | 4 x 27x19 | - | (12, 15) |
| `creatures.firefly` | `art/creatures/firefly.png` | 96x21 | 4 x 24x21 | - | (12, 43) |
| `creatures.frog` | `art/creatures/frog.png` | 120x24 | 4 x 30x24 | - | (13, 21) |
| `creatures.goldfrog` | `art/creatures/goldfrog.png` | 120x24 | 4 x 30x24 | - | (13, 21) |
| `effects.cloud` | `art/effects/cloud.png` | 49x39 | 1 x 49x39 | - | (25, 17) |
| `effects.drop` | `art/effects/drop.png` | 8x8 | 1 x 8x8 | - | (4, 4) |
| `effects.heart` | `art/effects/heart.png` | 16x15 | 1 x 16x15 | - | (8, 5) |
| `effects.sparkle` | `art/effects/sparkle.png` | 11x11 | 1 x 11x11 | - | (6, 6) |
| `fish.pop` | `art/fish/pop.png` | 26x14 | 1 x 26x14 | - | (16, 7) |
| `grass.flower` | `art/grass/flower.png` | 172x51 | 4 x 43x51 | - | (21, 40) |
| `grass.rock` | `art/grass/rock.png` | 210x35 | 5 x 42x35 | - | (21, 22) |
| `grass.tuft` | `art/grass/tuft.png` | 112x42 | 4 x 28x42 | - | (14, 36) |
| `icons.fish` | `art/icons/fish.png` | 16x16 | 1 x 16x16 | - | (0, 0) |
| `icons.flour` | `art/icons/flour.png` | 16x16 | 1 x 16x16 | - | (0, 0) |
| `plants.fern` | `art/plants/fern.png` | 312x83 | 4 x 78x83 | - | (39, 71) |
| `plants.glowcap` | `art/plants/glowcap.png` | 196x66 | 4 x 49x66 | - | (27, 54) |
| `plants.moss` | `art/plants/moss.png` | 180x52 | 4 x 45x52 | - | (23, 36) |
| `plants.vine` | `art/plants/vine.png` | 212x108 | 4 x 53x108 | - | (26, 96) |
| `tiles.atlas` | `art/tiles/tiles_atlas.png` | 528x350 | 30 cells of 88x70 (6 per row) | - | (44, 22) |
| `ui.panel` | `art/ui/panel.png` | 32x32 | 1 nine-patch, 12 px border | - | - |
| `windmill.ground` | `art/windmill/ground.png` | 228x116 | 1 x 228x116 | - | (114, 58) |
| `windmill.sails_0` | `art/windmill/sails_0.png` | 144x144 | 1 x 144x144 | - | (72, 72) |
| `windmill.sails_1` | `art/windmill/sails_1.png` | 2064x172 | 12 x 172x172 | - | (86, 86) |
| `windmill.sails_2` | `art/windmill/sails_2.png` | 2304x192 | 12 x 192x192 | - | (96, 96) |
| `windmill.sails_3` | `art/windmill/sails_3.png` | 2640x220 | 12 x 220x220 | - | (110, 110) |
| `windmill.tower_0` | `art/windmill/tower_0.png` | 94x222 | 1 x 94x222 | - | (47, 187) |
| `windmill.tower_1` | `art/windmill/tower_1.png` | 94x226 | 1 x 94x226 | - | (47, 191) |
| `windmill.tower_2` | `art/windmill/tower_2.png` | 94x227 | 1 x 94x227 | - | (47, 192) |
| `windmill.tower_3` | `art/windmill/tower_3.png` | 94x227 | 1 x 94x227 | - | (47, 192) |

`icons.*` are ready but not shown anywhere yet (the HUD still prints "Fish: 3  Flour: 1" as text).

These sizes are **only a starting point**. You may use any frame size you like: change the
`"frame"` (and `"pivot"`) in `art/sprites.json` and the PNG together. Only the tile atlas must
keep the 88x44 diamond (see below).

## Rules that apply to everything

- **Pixel art, drawn 1:1.** One image pixel is one screen pixel at 1x window scale. The game
  never rescales sprites to "fit"; the window is 1x, 2x or 3x (the "Window" button) and the
  whole picture is enlarged by that whole number.
- **Pivot = where the thing stands.** Plants, grass, rocks, the cat, critters and the windmill
  tower: the pivot is the middle of the base, on the ground. Draw the shadow under it if you want one
  (not for critters, see below).
- **Facing.** Draw the cat, critters and the fish facing **right**. The game mirrors them for left.
- **Plants and grass sway** in the wind: the top of the picture moves, the base stays put.
  So: base at the bottom, pivot on the base, and **leave about 14 empty pixel rows above the
  tallest point** (the generated sheets already do). Anything that touches the top edge of
  the frame will be cut off when it sways. Rocks, tiles and the windmill do not sway.
- **Transparent background.** Use a straight-alpha PNG. Semi-transparent shadows are fine.
- **Same size for every frame of a sheet.** Frames sit side by side, no gaps. A sheet wider than
  `columns` x frame width wraps to the next row.

### Pixel-art import settings

Handled in `project.godot` already, so a new PNG needs nothing: textures are filtered
**Nearest**, no mipmaps, no compression (lossless), sprites snap to whole pixels, and the window
stretches by whole numbers only. If you open a PNG in the Godot editor's Import dock, keep:
`Compress > Mode = Lossless`, `Mipmaps > Generate = off`, `Process > Fix Alpha Border = on`.
(The game also reads changed PNGs straight from disk, so F6 shows an edit without re-importing.)

## Island tiles (`tiles_atlas.png`)

An atlas of cells, **88 wide x 70 tall** (the 88x44 grass diamond on top, and a 26 px band below
it for the cliff face). 6 cells per row, in this order (row by row):

```
interior_0   interior_1   interior_2   edge_se      edge_sw      edge_nw
edge_ne      corner_s     corner_e     corner_w     corner_n     strip_a
strip_b      peninsula_se peninsula_sw peninsula_nw peninsula_ne islet
inner_s      inner_e      inner_w      inner_n      diag_s       diag_n
diag_e       diag_w       spare_0      spare_1      spare_2      spare_3
```

The diamond's centre is the pivot, (44, 22): that point lands on the tile's centre.
`art/templates/tile_atlas_template.png` has every cell labelled, the diamond outlined and a faint
pixel grid. Paint over it (and turn the template layer off) to make `tiles_atlas.png`.

- `interior_0` / `interior_1` are the two checkerboard greens, used on alternating tiles.
  `interior_2` is an optional rare variant (about 1 tile in 8); leave it **fully transparent** to
  not use it. `spare_*` are free slots, unused.
- Edge names say which side(s) of the tile are open sky. `se` = lower right, `sw` = lower left,
  `nw` = upper left, `ne` = upper right. `edge_se` has sky on its lower right: a cliff face drops
  from that side. `corner_s` has sky on `se` and `sw` (a point facing the viewer), `corner_e` on
  `se` and `ne`, `corner_w` on `sw` and `nw`, `corner_n` on `nw` and `ne`. `strip_a` has sky on `se`
  and `nw`; `strip_b` on `sw` and `ne`. `peninsula_X` is closed on side X only. `islet` is open on all
  four. `inner_*` are full tiles with sky only diagonally beyond one corner (they get a small
  shadow notch).
- `diag_s`, `diag_n`, `diag_e`, `diag_w` are the 45-degree pieces: the half of the diamond that is
  land. `diag_s` is the top half (a flat cliff facing the viewer, with the cliff band below),
  `diag_n` the bottom half, `diag_e` the left half, `diag_w` the right half. The cut-away half must
  be **transparent**: nothing can stand there.
- A cell left fully transparent falls back to the placeholder for that piece only.

Leave the diamond shape alone (88x44, do not change it): walking, spawning and the click-through
shape use it. The cliff band can be any height up to the 26 px in the cell.

**Not in the atlas: the hanging rock under the island.** Its shape depends on the island's outline,
so it is still drawn by code. If you want one fixed image for it, add to `sprites.json`:
`"tiles.underside": {"file": "tiles/underside.png", "frame": [W, H], "frames": 1, "pivot": [W/2, H]}`
(pivot = the bottom tip of the rock, which the game puts under the island's lowest point).
Be aware that one image cannot follow every island's outline.

## Plants

`plants/<species id>.png`: 4 frames: `seed`, `sprout`, `mature`, `flowering` (growth stage 0 to 3).
A wilting plant is tinted brownish by the game; a freshly watered plant leans for a moment.
Glowcap's night glow is added by the game in code. A new plant species needs a sheet named
`plants.<its id>` in `sprites.json` (otherwise it is drawn with the code placeholder).

## Grass, flowers, rocks

`grass/tuft.png` (4 variants), `grass/flower.png` (4), `grass/rock.png` (5). The island picks a
variant per patch. The game wraps variants around, so you can use more or fewer frames: change
`"frames"` in `sprites.json`. Tufts and flowers sway; rocks do not.

## Cat

One sheet per animation, all with the same frame size and pivot (the feet): `idle`, `walk`, `sit`,
`fish` (the rod is part of the picture, ending at the rod tip, `Tuning.CAT_ROD_TIP` = (40, -50)
from the feet; the line and bobber are drawn by the game from there), `nap`, `react`.

Give a still animation more frames and a `"fps"` in `sprites.json` and it will play (and the cat
then updates each frame while in that pose; with "Motion: Off" it holds frame 1). `walk` loops;
`react` plays once, spread over its 1.2 seconds.

## Critters

`creatures/<species id>.png`: 4 frames: `rest`, `move_a`, `move_b` (the two walking frames, shown
alternately), `sleep`. The hop, the ground shadow and the "z z" while asleep are added by the game,
so **do not draw a shadow** into these. The firefly's night glow is also added in code.

## Windmill

- `ground.png`: the worn patch under it, centred on the base.
- `tower_<tier>.png` (tiers 0 to 3): the tower and roof, no sails, pivot at the middle of the base.
  Drawn at its real size (the design is 2.4x the old drawing).
- `sails_<tier>.png`: the sails with the hub in the middle of every frame, the pivot is the frame's centre.
  12 frames cover **one blade's share of a turn** (360 / `symmetry` degrees; `symmetry` is the blade count in
  `sprites.json`, 3 or 4), so frame 1 and frame 13 would look the same. The sails turn through the frames
  during a gust. Tier 0 is the broken windmill: one static frame, never turns.
  The hub position follows the tower's lean (`Windmill.hub_offset()`), so a damaged tower's hub is a little
  off to the right.

The click area and the 3x3 cell footprint of the windmill are unchanged by art; use the **F3** overlay to
check yours.

## Effects, fish, icons, panel

- `effects/heart.png`, `sparkle.png`, `drop.png`: the game moves and fades them. Pivot = their centre/anchor.
- `effects/cloud.png`: the cloud puff under a fishing spot. Drawn for the left side; mirrored for the right.
- `fish/pop.png`: the fish that hops out, **in white/grey**, facing right; the game tints it with the
  caught fish's colour.
- `ui/panel.png`: nine-patch background for the dock and panels. Corners of 12 px (`"margin"` in `sprites.json`)
  stay unstretched, the middle stretches.

## Preview in Godot

1. Open the project in Godot 4.7 and press **F5** (or run `godot --path .`).
2. Replace PNGs on disk, then press **F6** in the game: the manifest and all images reload at once.
3. Press **F3**: tile outlines (white), 45-degree cuts (yellow), walkable cells (green dots), blocked
   cells (red crosses), every sprite's pivot (pink +), the windmill's 3x3 footprint (orange).
   Use it to check that pivots sit on the ground and nothing overlaps a cliff.
4. The "Window" button switches 1x/2x/3x (only the sizes that fit your screen are offered).
   Check your art at 2x to see the pixels.

## Adding or changing a sheet (`sprites.json`)

```json
"cat.walk": {"file": "cat/walk.png", "fps": 6, "frame": [74, 114], "frames": 4, "loop": true, "pivot": [32, 106]}
```

`file` is relative to `art/`. `frame` = one frame's width and height. `frames` = how many. `columns` (optional) =
frames per row if the sheet wraps (default: all in one row). `fps` (0 = a still image), `loop`, `pivot`
(from the frame's top-left), `names` (optional frame names, the tile atlas uses them), `symmetry` (sails only),
`margin` (nine-patch only). Frame sizes can change freely: the PNG must then be exactly
`columns x frame width` by `rows x frame height`.

## Replace checklist

1. Open the template for the asset (`art/templates/`) or the placeholder PNG, keep it as the bottom layer.
2. Keep the **frame size** (or change `sprites.json` to match), the **frame count**, and the **pivot**.
3. Plants/grass: base on the pivot, 14 empty rows above, facing no particular way.
   Cat/critters/fish: facing right.
4. Transparent background, nearest-neighbour friendly: no blurry edges, no anti-aliasing against a colour.
5. Save over the same file name in the same folder.
6. In the game press **F6**; look for `Art:` warnings in the Godot output (wrong size, missing file).
7. Press **F3** and check the pivots; step through the day, press the cat, water a plant.
8. Check at **Window: 2x** too.

## Resetting a placeholder

`godot --path . res://tools/make_placeholders.tscn` re-renders every placeholder (it needs a window, so not
`--headless`). It overwrites **all** PNGs, `sprites.json` and the templates. Back up art you have drawn first.
