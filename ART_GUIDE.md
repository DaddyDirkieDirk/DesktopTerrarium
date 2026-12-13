# Art guide

Everything you see in the game can be replaced by a PNG without touching code. Today every PNG
under `art/` is a **placeholder**: the game's code-drawn look, rendered to image files at the
right sizes. Overwrite a file with your own art on a canvas of the **same size** and the game uses it.

If a file is missing, has the wrong size or is not listed, the game logs one warning
(`Art: art/cat/walk.png is 100x100 but sprites.json expects 128x64 ...`) and draws the built-in
placeholder for that one asset. It never crashes, and you can replace assets one at a time.

## The pieces

| What | Where |
|---|---|
| The PNGs | `art/<folder>/*.png` (map below) |
| What each PNG is: canvas, frame count, speed, loop, pivot, footprint, anchor | `art/sprites.json` (one line per sheet, edit by hand) |
| The one tile-size setting | `Tuning.TILE_SIZE` in `scripts/tuning.gd` (16; it was 32 before the tiles were halved, a copy of that art is in `art/old32/`) |
| Loader | `scripts/autoload/art.gd` (`Art`) |
| Blank templates to paint on | `art/templates/` |
| Debug overlay | **F3** in game |
| Reload art while the game runs | **F6** in game |
| Re-create all placeholders (and the size table below) | open `tools/make_placeholders.tscn` in the Godot editor and press F6 ("Run Current Scene"); overwrites every PNG |

## The grid, footprints and canvases (read this first)

Three separate things, never mixed up:

- **Grid.** The island is an isometric grid. One tile is a diamond **16 px wide and 8 px tall**
  (`Tuning.TILE_SIZE` = 16; height is half the width). Movement, blocking, pathfinding and spawning
  all work in whole tiles.
- **Footprint.** How many tiles an object occupies, given in `sprites.json` as `"footprint": [w, h]`
  (tiles). The home building is `[4, 4]` (a 64x32 px diamond); the cat, weeds, grass and critters are
  `[1, 1]` (a 16x8 px diamond). The footprint drives blocking and placement. **It is never read from the
  PNG size.**
- **Canvas.** The size of the image frame. **Width and height must each be a power of two** (16, 32,
  64, 128, 256...); width and height need not match (for example 16x32). Art may be smaller than its
  canvas, with transparent padding. You can redraw an asset on a different canvas by changing
  `"frame"`, `"pivot"` and `"anchor"` in `sprites.json` together with the PNG, with no code change.

How the canvas sits on the footprint (the "alignment convention"):

- The **pivot** is the pixel of the canvas that the game puts on the object's position, which is the
  **centre of its footprint** on the ground. It is stored as `"pivot": [x, y]`, counted from the canvas
  top-left. Generated sheets put it at the horizontal middle of the canvas.
- The **anchor** `"anchor": [x, y]` is the bottom point of the footprint inside the canvas. Its y is the
  **sort line**: characters are drawn in front of an object when they stand below that line, and behind
  it when they stand above. For a 1x1 object the sort line is 8 px below the pivot; for the 4x4
  home building it is 16 px below.
- The footprint is the bottom of the canvas: **the canvas is bottom-aligned to the footprint**, and
  anything taller or wider (a tall tower, a roof overhang, leaves, blades) extends up and sideways into
  the transparent padding.

## Dock

The dock platform is **3 tiles wide (along x) and 5 long (along y)**: on screen a flat parallelogram 64 px wide and 32 px tall. It is one
sheet, `dock.platform`, on a `[64, 64]` canvas with the pivot at the platform's centre, `(32, 32)`; the template
`art/templates/dock_template.png` outlines the footprint in orange. Planks, rails and the posts hanging below can use the transparent
space above and below the outline (16 px each way). Register it in `art/sprites_custom.json` like any sheet
(`"dock.platform": {"file": "art/dock/platform.png", "frame": [64, 64], "pivot": [32, 32]}`, check the key names against another entry);
until it exists the game draws a brown placeholder.

## Home building

All stages of the home building share **one canvas** and the **4x4 footprint** (a 64x32 px diamond). The canvas is `[64, 64]` by default;
its height is set in `content/building/home.json` (`"canvas"`) and can be raised later for taller art (use a power of two: 64, 128).
Pivot (footprint centre) = (32, height-16). The sort line is the pivot line, NOT the bottom of the canvas (see "Drawing order" in DESIGN.md): anyone standing lower on screen than the pivot is drawn in front of the building. `art/templates/home_template.png` shows the current canvas.
Sheet ids: `home.<stage>` is the body (one frame), `home.<stage>.<layer>` an extra layer (`windows`, `smoke`, `beam`; several frames if
animated, left to right), and `home.construction` the scaffold shown while building. Add each to `art/sprites.json` with the same
`frame`, `pivot`, `footprint: [4, 4]` and `anchor` (see any other sheet). Stages and their layers are listed in the data file.

## Bus and visitors

- `bus.body`: canvas **64x32**, one frame, pivot (32, 26) = the middle of its underside (6 px of cloud or hover glow below). The game bobs it
  one pixel up and down and always draws it in front of everything. Template: `art/templates/bus_template.png`.
- `visitors.walker`: canvas **16x32**, **2 frames** side by side (stand, walk), pivot (8, 28) = the feet; drawn facing right and mirrored for
  left. The game tints it by a per-person hue (draw it light/neutral where you want the tint), the one waiting candidate additionally gets
  a "!" bubble drawn in code. Residents and visitors share the sheet for now. Template: `art/templates/visitor_template.png`.
- Add both to `art/sprites.json` like any other sheet; with no art the code-drawn placeholders are used.

## Hand-drawn art: `art/sprites_custom.json`

`sprites.json` is rewritten by the placeholder generator, so **hand-drawn art is declared in `art/sprites_custom.json`**, which the
generator never touches and which wins over `sprites.json` for any sheet id listed in both. Same format, plus two keys:

- `"start": N`: the first frame of this animation inside the PNG, counting left to right and then down (`columns` per row). One PNG can
  hold several animations, each its own entry pointing at the same file with a different `start` and `frames`.
- `"scale": N`: draw it N times bigger than the PNG pixels (whole numbers keep it crisp). `frame`, `pivot` and `footprint` stay in PNG pixels.

Press **F6** in the game after editing to reload. Sprites are drawn facing right and mirrored when the character walks left.

## CHARACTER SHEETS (residents, candidates and visitors)

Every person, Miso included, is drawn from ONE sheet in `art/characters/`, named `spr_<Name>.png` (the capital in `Spr_Joy.png` is
fine). A sheet is **128x64**: 16x16 frames, 8 per row, numbered in reading order. There is no per-character setup in
`art/sprites*.json`: the sheet is named in the character's entry in `content/residents/residents.json` (`"sheet": "res://art/characters/spr_Name.png"`)
and loaded once, shared by everyone who wears it (residents, the candidate, visitors, the portraits, the animation viewer). Drawn with
nearest filtering at whole pixels. Click areas are one 16x16 frame (plus the hop height).

**ONE frame map for every sheet** - `content/characters/animations.json` (name, first frame, frame count, fps, loop):

| frames | animation | notes |
|---|---|---|
| 0-3 | `idle` | 4 fps, loops; front view |
| 4-13 | `walk` | 12 fps, loops; drawn **facing right** |
| 14 | `jump_up` | the hop: rising |
| 15 | `fall_down` | the hop: falling |
| 16 | `lie` | asleep outdoors, napping |
| 17-18 | `sit` | loops; the figure is lower. Fishing, gardening, benches |
| 19-23 | `job_idle` | what a job does while working (default) |

Change a number there and every character follows. A single character can override an animation with `"animations": {"sit": {"first": 24,
"count": 3}}` in its `residents.json` entry. A sheet that lacks an animation (a shorter sheet) shows `idle` instead and warns once.

- **Facing:** `faces_right` in the entry (all 24 are `true`: the walk frames face right; the game mirrors them for left, exactly around the pivot).
- **Pivot:** the feet, bottom centre **(8, 16)**; an entry can set `"pivot": [x, y]`.
- **The hop:** one visual jump (frame 14 rising, 15 falling, whole-pixel lift) when a resident finishes a job cycle and goes on to a leisure
  activity. Never for sleep, going inside, delivering, a click interruption or visitors. Which transitions hop is `hop_on` in
  `animations.json`; the height, duration and peak are `Tuning.HOP_*`. Skipped when Motion is Off (`Tuning.HOP_IN_REDUCE_MOTION`).
  A click on a resident plays `Tuning.REACT_HOPS` hops.
- **Work animation:** `work_animation` on a JOB (`jobs.json`, default `job_idle`; fishing and gardening use `sit`), or on one character's entry.
- **Hand anchors (props):** where the sack, shears, basket, bag, rod... is held, per animation, in pixels from the pivot, for a character
  facing right (`hands` in `animations.json`; an entry can override with its own `hands`). The animation viewer (below) aligns them.
- **Portraits:** idle frame 0 at a whole-number zoom (4x on the candidate card, 2x in the Residents list), nearest filter.
- **Visitors** wear the same sheets (see JOBS_GUIDE.md): they are not those characters.

**Adding a character:** draw `spr_<Name>.png` to the frame map, then add one entry to `residents.json` (JOBS_GUIDE.md). Nothing else.

**The animation viewer** (debug panel, F10, near the bottom): pick a sheet and an animation, play or step the frames, flip the facing, show
the pivot, click area and hand anchor, play the hop. Pick a prop and nudge the hand anchor with the arrow buttons (for all characters or
this one): the game uses it at once, and **Copy JSON** gives the line to paste into `animations.json` or the character's entry. Nothing is
written to disk by the tool.

**Props** (small things held in the hand; declare them in `art/sprites_custom.json`, 1 frame, pivot at the bottom centre of the prop):
`props.sack` (what residents carry before handing it in at the door), `props.bag` (the bag a visitor leaves the shop with), `props.shears`,
`props.broom`, `props.smoker`, `props.pan`, `props.basket`. They are drawn at the hand anchor of the current animation (mirrored when facing
left). With no art a small placeholder is drawn. The fishing rod and line are drawn in code from the hand to `Tuning.ROD_TIP`.

**The door** is part of the home building (`home.<stage>` body art): it is on the south-east (right-hand) wall. Its position per stage is in `content/building/home.json` (`layout`; F3 draws it: door red, delivery point yellow). There is NO counter window any more: selling happens at the market stall (see "THE MARKET STALL" below). `art/buildings/spr_shop_01.png` still contains the old counter window: redraw that part of it as plain wall.

## Folder map

```
art/
  sprites.json          the list of sheets (canvas, frames, fps, pivot, footprint, anchor)
  sprites_custom.json   your hand-drawn sheets: same format, wins over sprites.json, never rewritten by the generator
  tiles/                island tile atlas (tiles_atlas.png)
  weeds/                spr_weeds.png: ONE sheet for every weed type (see WEEDS SHEET)
  grass/                flower patches and rocks (variants)
  objects/              placed objects: lantern (more later: farm plot, beehive ...)
  characters/           the character sheets spr_<Name>.png (see CHARACTER SHEETS), named in content/residents/residents.json
  creatures/            one sheet per critter species
  fish/                 the fish that hops out of the clouds
  effects/              heart, sparkle, water drop, cloud
  icons/                small icons (fish)
  ui/                   the dock/panel background (nine-patch)
  templates/            blank guides to paint on (not used by the game)
```

## Every asset: sizes in pixels and in tiles

`Sheet px` is the whole PNG. `Canvas px` is one frame. `Canvas in tiles` is the canvas divided by the
16 px tile width. Frames run left to right and wrap after 4 per row; the sheet is padded with blank cells
so the whole image is a power of two. A sheet may be larger than its frames need.

This table is **rewritten by the placeholder generator** from `sprites.json` each time it runs.

<!-- sizes:start -->
| Sheet id | Sheet px | Canvas px (one frame) | Canvas in tiles | Frames | Footprint (tiles / px) | Pivot | Sort line y | Speed |
|---|---|---|---|---|---|---|---|---|
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `%s` | %dx%d | %dx%d | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |
| `home.cabin` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.cabin.windows` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.cottage` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.cottage.windows` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.cottage.smoke` † | 512x128 | 128x128 | %.2gx%.2g | 4 (suggested) | 4x4 / 128x64 | (64, 96) | 96 | %g fps |
| `home.fishing_hut` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.fishing_hut.windows` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.lighthouse` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.lighthouse.beam` † | 512x128 | 128x128 | %.2gx%.2g | 4 (suggested) | 4x4 / 128x64 | (64, 96) | 96 | %g fps |
| `home.tent` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.workshop` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.workshop.windows` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `home.workshop.smoke` † | 512x128 | 128x128 | %.2gx%.2g | 4 (suggested) | 4x4 / 128x64 | (64, 96) | 96 | %g fps |
| `home.construction` † | 128x128 | 128x128 | %.2gx%.2g | 1 | 4x4 / 128x64 | (64, 96) | 96 | - |
| `bus.body` † | 64x32 | 64x32 | 2x1 | 1 | - | (32, 26) | - | - |
| `visitors.walker` † | 32x32 | 16x32 | 0.5x1 | 2 (stand, walk) | - | (8, 28) | - | - |

† Not generated yet: drawn in code until real art exists. Sizes are what the game expects. The home sort line is the pivot line (see DESIGN.md, Drawing order).
<!-- sizes:end -->

`icons.*` and `ui.panel` are the HUD's own artwork and stay at their native size: the HUD is drawn in real
screen pixels, not scaled with the game canvas.

### Fit notes: written for 32 px tiles (the landscape art is now half those sizes; the people and the cat are unchanged)

- **Cat (32x64, the old cat; no longer used).** About 27 px wide and 41 px tall as drawn. Fine for a chunky cat; the rod sticks out to the right
  (`Tuning.CAT_ROD_TIP` = (15, -18) px from the feet at this size), so keep the rod inside the canvas.
- **Weeds (grass tufts included).** 16x32 (tufts, flowers) and 32x32 to 32x64 (weeds) leave only about 6 empty rows on top for
  sway. A tall vine or fern at 64 px has room; a tuft at 32 px has about 6 px. If you want a larger sway, make the
  canvas taller (64), it costs nothing at run time.
- **Critters (16x16).** Frog, goldfrog and beetle are small; the firefly canvas is 16x32 because it hovers.
  Hopping is added in code (a few pixels).
- **Fish pop (16x16), heart, drop, sparkle.** Very little room for detail: 3 to 8 px shapes. Treat them as icons.
- **Tiles (32x32 cells).** The 32x16 diamond leaves a 10 px cliff band under it (16 px at most in the cell).
  Strata, stones and a bright lip get only a pixel or two each. The 45-degree pieces have 16x8 px of land.

## Rules that apply to everything

- **Pixel art, drawn 1:1.** One image pixel is one pixel of the game canvas. The window is a whole-number
  multiple of the canvas (1x to 6x, the "Window" button; default 3x), so each art pixel is shown as an N x N
  block and the picture is never resampled unevenly. Nearest-neighbour filtering and pixel snapping are on.
- **Pivot = where the thing stands.** Weeds, grass, rocks, the cat, critters and the home building: the
  pivot is the middle of the footprint on the ground. For a 1x1 object the base sits at the pivot and the
  sort line is 8 px lower.
- **Facing.** Draw the cat, critters and the fish facing **right**. The game mirrors them for left.
- **Weeds and grass sway** in the wind: the top of the picture moves, the base stays put. The base is at the
  **bottom of the footprint (the pivot)**; the shader treats the pivot as the base of the weed and moves
  pixels more the higher they are above it. **Leave empty canvas rows at the top** (the generated sheets
  keep at least 6). Anything that touches the top edge when it sways is cut off. Rocks, tiles and the
  other solid objects do not sway.
- **Transparent background.** Use a straight-alpha PNG. Semi-transparent shadows are fine.
- **Same canvas size for every frame of a sheet.** Frames sit side by side with no gaps and no padding
  between them (nearest-neighbour filtering would otherwise bleed one frame into the next).
- **Whole-pixel positions only.** Pivots, anchors and frame sizes are integers.

### Wind sway requirements (for the shader)

`shaders/sway.gdshader` moves vertices of the sprite quad: the weight of a point is its height above the
node origin (the pivot) divided by `sway_height` (`Tuning.SWAY`, in canvas px, scaled with the tile size).

- The pivot must be at the base of the weed, with the weed growing up (negative y).
- Sway amplitude is `Tuning.WIND_SWAY_PIXELS` (8 px at full strength and `amount` 1.0), times the per-kind
  `amount`, and it can be a few pixels at the tip; empty canvas above the art must be at least that tall.
- Offsets are rounded to whole canvas pixels (`Tuning.WIND_SNAP_PIXELS = true`), so the weed moves in crisp
  one-pixel steps instead of smearing. Set it to `false` for smooth sub-pixel motion and compare.
- Pixels with alpha below 0.5 in the vertex colour do not move (ground shadows).

### Pixel-art import settings

Handled in `project.godot` already, so a new PNG needs nothing: textures are filtered
**Nearest**, no mipmaps, no compression (lossless), sprites snap to whole pixels, and the window
stretches by whole numbers only. If you open a PNG in the Godot editor's Import dock, keep:
`Compress > Mode = Lossless`, `Mipmaps > Generate = off`, `Process > Fix Alpha Border = on`.
(The game also reads changed PNGs straight from disk, so F6 shows an edit without re-importing.)

## Island tiles (`tiles_atlas.png`)

An atlas of cells, **16 wide x 16 tall** (the 16x8 grass diamond on top, and a 5 px band below it for the
cliff face, which leaves 3 spare rows). **8 cells per row, 4 rows: a 128x64 sheet.** Cells in this order
(row by row):

```
interior_0   interior_1   interior_2   edge_se      edge_sw      edge_nw      edge_ne      corner_s
corner_e     corner_w     corner_n     strip_a      strip_b      peninsula_se peninsula_sw peninsula_nw
peninsula_ne islet        inner_s      inner_e      inner_w      inner_n      diag_s       diag_n
diag_e       diag_w       spare_0      spare_1      spare_2      spare_3      (unused)     (unused)
```

The diamond's centre is the pivot, (16, 8): that point lands on the tile's centre. The anchor (16, 16) is the
diamond's bottom point. `art/templates/tile_atlas_template.png` has the diamond outlined in orange in every
cell, the cliff band shaded, the pivot marked and a faint 8 px grid (no labels: use the order above). Paint
over it (and turn the template layer off) to make `tiles_atlas.png`.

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

Leave the diamond shape alone (16x8, do not change it): walking, spawning and the click-through
shape use it. The cliff band can be any height up to 8 px in the cell.

**Not in the atlas: the hanging rock under the island.** Its shape depends on the island's outline,
so it is still drawn by code. If you want one fixed image for it, add to `sprites.json`:
`"tiles.underside": {"file": "tiles/underside.png", "frame": [W, H], "frames": 1, "pivot": [W/2, H]}`
(W and H powers of two; pivot = the bottom tip of the rock, which the game puts under the island's
lowest point). Be aware that one image cannot follow every island's outline.

## WEEDS SHEET

All weeds share ONE sheet: `art/weeds/spr_weeds.png` (declared as `weeds.sheet` in `art/sprites_custom.json`).

- **Frames:** 16x16, **8 per row**, numbered from 0 left to right, then top to bottom (the sheet is 128x64 = 32 slots). Frame
  `n` is at column `n % 8`, row `n / 8`.
- **Pivot and sort line: bottom centre of the frame** (`pivot [8,16]`, `anchor [8,16]`): that point sits on the middle of the
  tile and is the y-sort line. Draw the plant standing on the bottom of its frame, growing up. No ground tile in the frames (the
  island draws the ground).
- **Small, medium and large are GROWTH STAGES** of the same weed (a new weed is small, grows to medium, then to large, and
  stays large). They are not looks.
- Pixel art, nearest filtering, no mipmaps, lossless. Never resized or padded by the game.

| Weed type | Small | Medium | Large |
| --- | --- | --- | --- |
| bush | 0 | 1 | 2 |
| plant | 8 | 9 | 10 |
| plant2 | 16 | 17 | 18 |
| mushroom | 24 | 25 | 26 |

The table lives in data (`content/weeds/weeds.json`), not in code. **Free frames:** every frame not in the table (the rest of
rows 0-3: 3-7, 11-15, 19-23, 27-31). The game logs a warning if a listed frame is fully transparent.

The mushroom WEED is not the mushroom grower's crop (a worksite object): weeds, crops, worksite objects and decorations are
separate classes.

### HOW TO ADD A WEED TYPE
1. Draw three frames (small, medium, large) in a free spot of the sheet, ideally the next free row (frames 32+ need the sheet
   made taller: then also raise `"frames"` for `weeds.sheet` in `art/sprites_custom.json`).
2. Add one entry to `content/weeds/weeds.json`: `id`, `name`, `frames` `[small, medium, large]`, `sway` (0 = still), `weight`
   (spawn weight) and `tags` (`[]`). Nothing else changes; press **F6** to reload art.

Wind: `sway` scales the wind sway of the whole type (types with the same value share one material, so they batch). The sway is
the same shader as before; the full-tip height is `Tuning.WEED_SWAY_HEIGHT`, so a large weed swings more than a small one.
Growth times are `Tuning.WEED_STAGE_SECONDS`.

## Flowers, rocks (decorations)

`grass/flower.png` (4 variants) and `grass/rock.png` (5). The island picks a variant per patch. The game wraps
variants around, so you can use more or fewer frames: change `"frames"` in `sprites.json`. Flowers sway; rocks do not.
Decorations are one occupant per tile and are never displaced; weeds are.

## Lantern

`objects/lantern.png`, sheet `objects.lantern`: 2 frames, `unlit` (0) and `lit` (1). 1x1 footprint, canvas 16x32,
pivot (8, 28), anchor (8, 32) (a tall thin post). Walkable. Without art a code-drawn placeholder is used. A lamplighter
lights it at dusk or night and it goes out at dawn.

## Miso (the cat)

Miso is an ordinary character: `spr_Miso.png` on the shared frame map (see CHARACTER SHEETS). He fishes sitting (`sit`), the rod and line are
drawn by the game from his hand to `Tuning.ROD_TIP` and hang straight down off the cliff edge or dock.

## Critters

`creatures/<species id>.png`: 4 frames: `rest`, `move_a`, `move_b` (the two walking frames, shown
alternately), `sleep`. The hop, the ground shadow and the "z z" while asleep are added by the game,
so **do not draw a shadow** into these. The firefly's night glow is also added in code.


## Effects, fish, icons, panel

- `effects/heart.png`, `sparkle.png`, `drop.png`: the game moves and fades them. Pivot = their centre/anchor.
- `effects/cloud.png`: the cloud puff under a fishing spot. Drawn for the left side; mirrored for the right.
- `fish/pop.png`: the fish that hops out, **in white/grey**, facing right; the game tints it with the
  caught fish's colour.
- `ui/panel.png`: nine-patch background for the dock and panels. Corners of 12 px (`"margin"` in `sprites.json`)
  stay unstretched, the middle stretches.

## Templates

Every template in `art/templates/` is drawn **1:1 with the real canvas** (one template pixel = one art pixel),
so you can use it as a locked bottom layer in your pixel editor. No text is drawn on them; the legend:

| Mark | Meaning |
|---|---|
| white border | the canvas (the whole frame: art must stay inside) |
| orange diamond | the footprint on the grid (for the 4x4 home building it is as wide as its 128 px canvas) |
| green line | the sort line (bottom of the footprint) |
| magenta cross | the pivot (where the object stands) |
| blue band at the top | rows kept empty for wind sway (weeds and grass only) |
| faint lines | an 8 px pixel grid |

Files: `tile_atlas_template.png`, `weed_template.png` (also usable for any 32x64 weed), `grass_template.png`,
`cat_template.png`, `creature_template.png`, `home_template.png`, `dock_template.png`, `bus_template.png`, `visitor_template.png`, 

## Preview in Godot

1. Open the project in Godot 4.7 and press **F5** (or run `godot --path .`).
2. Replace PNGs on disk, then press **F6** in the game: the manifest and all images reload at once.
3. Press **F3**: tile outlines (white), 45-degree cuts (yellow), walkable cells (green dots), blocked
   cells (red crosses), and for every sprite its canvas (cyan), footprint (orange), sort line (green) and
   pivot (pink +). Use it to check that pivots sit on the ground and nothing overlaps a cliff.
4. The "Window" button switches 1x to 5x (only the sizes that fit your screen are offered).
   Check your art at 3x, the default, and at 2x.

## Adding or changing a sheet (`sprites.json`)

```json
"creatures.frog.walk": {"file": "creatures/frog_walk.png", "fps": 6, "frame": [32, 64], "frames": 4, "columns": 4, "loop": true,
             "pivot": [16, 56], "footprint": [1, 1], "anchor": [16, 64]}
```

`file` is relative to `art/`. `frame` = one frame's canvas width and height (powers of two). `frames` = how many.
`columns` = frames per row (default: all in one row). `fps` (0 = a still image), `loop`, `pivot` (from the
canvas top-left), `footprint` (tiles, grid objects only), `anchor` (the bottom point of the footprint, canvas
px), `names` (optional frame names, the tile atlas uses them), `symmetry` (sails only), `margin` (nine-patch
only). The PNG must be at least `columns x frame width` by `rows x frame height`, and a whole number of frames
wide and tall.

## Replace checklist

1. Open the template for the asset (`art/templates/`) or the placeholder PNG, keep it as the bottom layer.
2. Keep the **canvas size** (or change `sprites.json` to match, powers of two only), the **frame count**, the
   **pivot**, the **footprint** and the **anchor**.
3. Weeds/grass: base on the pivot, empty rows above for sway. Characters/critters/fish: facing right.
4. Transparent background, nearest-neighbour friendly: no blurry edges, no anti-aliasing against a colour.
5. Save over the same file name in the same folder.
6. In the game press **F6**; look for `Art:` warnings in the Godot output (wrong size, missing file, canvas not a
   power of two).
7. Press **F3** and check canvas, footprint, sort line and pivots; step through the day, click a resident.
8. Check at **Window: 3x** and **2x** too.

## Resetting a placeholder

Open `tools/make_placeholders.tscn` in the Godot editor and press **F6** (Run Current Scene), or run
`godot --path . res://tools/make_placeholders.tscn` (it needs a window, so not `--headless`). It overwrites **all**
PNGs, `sprites.json`, the templates and the size table above. Back up art you have drawn first.

## Worksite objects (farm plot, beehive box)

Defined in `content/worksites/worksites.json` (footprint, canvas, pivot, anchor and stand tiles live THERE, never read from the
PNG). Sheets go in `art/worksites/` and are declared in `art/sprites_custom.json`. All canvases are power-of-two.
- `worksites.farm_plot.h` (horizontal, footprint 2x1) and `worksites.farm_plot.v` (vertical, 1x2): **32x32**, 1 frame each, the
  ground plate. Pivot (16, 26) = the footprint's centre on the ground, anchor (16, 32) = the sort line. A 2-tile diamond is
  only 24x12 px, so the plate fits with room around it. Separate sprites per orientation: the game never rotates art.
  The plate is drawn with the island tiles, so characters walk in front of it (the plot is walkable).
- `worksites.farm_plot.crop`: **16x32**, 4 frames (seed, sprout, mature, ripe), pivot (8, 28) at the base, drawn once on each of
  the plot's two tiles and swaying in the wind like a weed (`Tuning.SWAY["crop"]`).
- Appear effect: for now the existing sparkle (`effects.sparkle`) at the object's centre.
Without art, the plate (brown soil, furrows once tilled) and the crops (blades, golden when ripe) are drawn in code.

### Beehive box and beekeeper (placeholders in `art/worksites/`, `art/characters/beekeeper/`, `art/props/`)
- `worksites.beehive`: **16x16**, 2 frames (0 = normal, 1 = honey ready), pivot (8, 12), anchor (8, 16). Footprint 1x1, walkable.
  Drawn by `WorksiteBody`, its own y-sorted node (so people walk in front of and behind it).
- `worksites.beehive.bees`: **16x16**, 4 frames at 6 fps, same pivot as the body. An overlay: hidden at night, a single still
  frame when Motion is Off, half speed on Calm. Without art, a few code-drawn bees bob.
- `props.smoker`: **16x16**, 1 frame, pivot (8, 15): held in the beekeeper's hand while tending a hive.
- The beekeepers wear the standard character sheets (see CHARACTER SHEETS above).
- Reserved for later (data only, not implemented): `bonus` in the beehive def, a faster fill when flowering weeds are near.

### Gardener, sweeper, litter (no art yet: code-drawn fallbacks)
- `props.shears`, `props.broom`: **16x16**, 1 frame, pivot (8, 15), held while working (the `prop` of the job).
- `props.trash`: **16x16**, 1 frame, pivot (8, 12): a bit of litter on one tile (walkable).
- The gardener stands on a free tile BESIDE the weed, faces it and sits (`work_animation` "sit") with the shears; the weed is cut when the cycle ends.

### Mushroom log, mushroom grower (placeholders: `tools/make_mushroom_placeholders.tscn`)
- `worksites.mushroom_log.h` / `.v`: **32x32**, 1 frame each, the log for each orientation (footprint 2x1 / 1x2), pivot (16, 26) =
  the footprint centre on the ground, anchor (16, 32). The game never rotates art. Walkable, drawn y-sorted like the hive.
- `worksites.mushroom_log.stages`: **16x16**, 4 frames (stage 0 bare ... 3 ready), drawn once per log tile on top of the log. Each
  tile shows its own stage. Without art the stages are drawn in code.
- `props.basket`: **16x16**, pivot (8, 15), carried while picking (also used by the egg collector).
- The mushroom growers wear the standard character sheets.

### Cook, campfire (placeholders: `tools/make_cook_placeholders.tscn`)
- `worksites.campfire`: **16x16**, 1 frame, the base (stone ring, logs), pivot (8, 12), anchor (8, 16). Footprint 1x1, BLOCKS walkers.
- `worksites.campfire.flames`: **16x32**, 4 frames at 8 fps, pivot (8, 28) (the foot of the flame sits just above the pivot). Drawn
  only in the COOKING state; one still frame when Motion is Off, half speed on Calm. It is taller than the body: the def's
  `mask_extra` (size [16, 32], pivot [8, 28]) keeps it inside the clickable window shape; update it if your flames change size.
- Glow slot (reserved): a **32x32** soft light for night lighting, to be listed under the def's `light.glow`. Not drawn yet; see
  `Worksites.light_sources()`.
- `props.pan`: **16x16**, pivot (8, 15). The cooks wear the standard character sheets.

### Coop, chickens, egg collector (placeholders: `tools/make_coop_placeholders.tscn`)
- `worksites.coop`: **96x32** = 3 frames of **32x32**: 0 NIGHT (door shut, everyone inside), 1 DAY_EMPTY (door open), 2
  DAY_EGGS_READY. Pivot (16, 24), anchor (16, 32). Footprint 2x2, one orientation, BLOCKS walkers. The walls need not be exactly
  the 2x2 diamond (32x16 px); the 4 px padded canvas is what the window shape protects.
- `worksites.coop.eggs`: **48x16** = 3 frames of **16x16**: one, two or three groups of eggs (a third of the maximum each), drawn at the
  def's `egg_offset` (px from the footprint centre; default [0, 10]) while eggs wait and it is not night.
- `creatures.chicken.idle` / `.walk` / `.peck` / `.react`: **16x16** frames (the placeholder sheet is **128x32**, 8 columns:
  idle 0-1, walk 2-5, peck 6-7, react 8-9), pivot (8, 15) = the feet. Chickens face left or right by mirroring. A creature with only
  `idle` and `walk` works: peck falls back to idle, react to idle.
- The egg collectors wear the standard character sheets.

### Debug draws
- **F3**: tiles, stand tiles and occupancy (existing). **F7**: the click-through window shape (green polygon, yellow object
  rectangles, rebuild count, age and cost in microseconds). Use it after changing a canvas size: if art reaches outside the green
  line it will be cut off and not clickable on the desktop (see JOBS_GUIDE.md, "The click-through window shape").


## UI: THE BOOK (placeholder art)

The only player-facing panel is the book. It is drawn in GAME pixels (the window is always 400x336 game pixels, magnified by a whole number), nearest-neighbour, so every file below is pixel-exact. Size and content are data: `content/ui/book.json`. Placeholders are drawn by `tools/make_ui_placeholders.gd`; replace any file with your own art of the SAME size and nothing else changes.

| File (res://art/ui) | Size | Notes |
| --- | --- | --- |
| `book_panel.png` | 48x48 | 9-slice, 8 px corners; the book is 248x200 game pixels |
| `book_button.png`, `book_button_pressed.png` | 24x16 | 9-slice, 4 px corners |
| `bookmark_tab.png` | 24x16 | one tab per built building, down the left edge |
| `book_icon_<building>.png` | 16x16 | the icon on that tab (`book_icon_main.png` exists) |
| `book_arrow_left.png`, `book_arrow_right.png` | 8x8 | page turning |
| `coin.png` | 8x8 | beside the money number |

Font: Pixelify Sans (SIL Open Font License, copy in `art/ui/fonts/OFL.txt`), 12 game pixels (`font_size` in book.json; the book size is `panel`). The money number sits in the book header as a placeholder: `money.slot` in book.json moves it (`header_right` or `footer_left`).


## PLACEABLES AND DECORATIONS (placement mode)

Everything the player places (buildings, decorations, work objects) is one entry in `content/placeables/placeables.json`, with footprint, canvas, anchor and pivot kept SEPARATE: `footprint` is tiles on the grid, `canvas` is the frame size (a power of two), `anchor` is the point of the canvas that sits on the middle of the footprint (its feet and y-sort line), `art.rect` is where the frame lives in its atlas. Decorations share ONE atlas, `art/decorations/decor_atlas.png` (placeholder drawn by `tools/make_decoration_placeholders.gd`):

| Frame | Rect in the atlas | Canvas | Footprint |
| --- | --- | --- | --- |
| potted_plant | 0,0 16x32 | 16x32 | 1x1 |
| signpost | 16,0 16x32 | 16x32 | 1x1 |
| stone_cairn | 32,0 16x16 | 16x16 | 1x1 |
| bench | 48,0 32x32 | 32x32 | 2x1 (turns to 1x2) |

Redraw any frame inside its rect and nothing else changes. The ghost uses the same frame, tinted green or red at 50% (`Tuning.GHOST_ALPHA`).


## THE MARKET STALL, THE SHOPKEEPER AND THE BUBBLES

The stall is a placeable (`market_stall` in `content/placeables/placeables.json`): footprint 3x1 tiles, canvas 64x64, anchor 32,50. Its art lives in ONE atlas, `art/buildings/market_stall.png` (128x64, placeholder drawn by `tools/make_stall_placeholders.gd`, which never overwrites a file that exists):

| Frame | Rect | Notes |
| --- | --- | --- |
| the stall | 0,0 64x64 | counter, awning, goods; the keeper stands BEHIND it (stand tile) and customers in FRONT (serving + 3 waiting tiles) |
| closed sign | 64,0 16x16 | shown while the keeper is away or asleep |
| back-soon sign | 80,0 16x16 | shown while he fetches stock |
| sold-out sign | 96,0 16x16 | shown when shelf and store are empty |

The signs sit at `art.overlays[].at` (offset from the anchor; change it in the data). Nothing is drawn while the stall is open. `art.coin_at` is where the "+n" coin popup appears. The tiles (serving, waiting, stand) are the `access` offsets of the entry, so a new stall design can move them without code.

Shopkeeper: Dirk, a BUILDING RESIDENT (`building_residents` in `content/residents/residents.json`): sheet `art/characters/spr_Dirk.png` (placeholder = a copy of spr_Barry.png; same 16x16 frame map as every sheet), description and tags are placeholder text.

Bubbles: ONE atlas `art/ui/bubble_icons.png`, 16x16 frames in this order: purchase (0), closed (1), sold out (2), back soon (3). At most `Tuning.BUBBLE_CAP` exist at once (pooled). The stall's bookmark icon is `art/ui/book_icon_market_stall.png` (16x16).


Work-object bubble icons (Phase 6): `art/ui/bubble_icons.png` is now 160x16: frames 4-8 are the icons a resident shows while their object is not placed yet (farm plot, beehive, mushroom log, campfire, coop) and frame 9 is the generic "needs an object". The ghost of a work object is only an outline (footprint, stand tiles) for now.

## Stall art and the stock overlay (current)
The market stall body is `art/buildings/spr_stall.png` (32x32, frame 0; the anchor is in `placeables.json`). The goods on the shelf are `art/buildings/spr_stall_overlay.png`: 128x32, four 32x32 frames drawn ON TOP of the body with the same canvas and anchor: 0 empty (nothing drawn), 1 about 25%, 2 about 50%, 3 about 75% and more. The frame follows the shelf: under 37.5% of the cap is 1 (any stock at all shows at least 1), 37.5 to 62.5% is 2, above that 3. It is set in `art.stock_overlay` of the stall entry. The status signs sheet `art/buildings/spr_building_signs.png` (green, yellow, red 16x16) is not used by the stall now: add entries to `art.overlays` (each may name its own `atlas`) to bring them back. `art/buildings/market_stall.png` is no longer used.

## Props for activities
 and builders (Phase 10)
16x16 each, pivot 8,15, in `art/props/`, registered as `props.<id>` in `art/sprites_custom.json`: instrument, sketchbook, seed_bucket and hammer are PLACEHOLDERS from `tools/make_prop_placeholders.tscn` (never overwrites; delete a file to regenerate it). Missing art for book, broom, kite and shears: nothing is drawn. The hammer is not wired to Markus yet. Fit notes: the instrument, sketchbook and hammer have only a few pixels of detail at 16 px.

## Checking art against the game
F3 (debug overlay) writes for every placed building and decoration: placeable id, atlas file, frame rect and anchor, with its canvas outlined in cyan. For sprites it draws canvas, footprint, sort line and pivot.

## Seasons (Phase 9)
Seasons and weather are purely cosmetic and every hook works WITHOUT new art, so draw them whenever you like. What exists and where art can plug in:

| Slot | What to draw | Fallback (what you see now) |
|---|---|---|
| Ground | (planned) a winter, autumn... copy of `art/tiles/tiles_atlas.png` with the SAME layout, swapped once when the season changes | the palette swap below |
| Palette swap | per season in `content/world/seasons.json`: `ramp`, four colours dark to light | every green-dominant pixel of the ground and of the weeds/grass (the sway shader) is replaced by the ramp colour of its brightness step: stepped, never blended, pixel-crisp. Spring and summer have `ramp: []` (no swap). Flowers, stone and cliffs keep their colours because they are not green-dominant |
| Weeds | optional season frames in free rows of `spr_weeds.png`, listed in the weed data | the same palette swap |
| Buildings, stall, workshop, decorations | an overlay frame in the placeable's `art.overlays` with `"season": "winter"`, `rect` and `at` (a snow cap on the roof). It is shown only in that season | nothing is shown |
| Main building | a layer in the stage's `layers` with `"when": "winter"` (or spring, summer, autumn) | nothing is shown |
| Work objects (coop ...) | same idea as the main building layers (not wired yet for worksites; draw the frames, tell me, and I wire them) | nothing |
| Rain and snow | `art/effects/weather_particles.png`: ONE small texture (for example 2x4) used for rain AND snow; the colour and size come from `particles` in the data | a generated 1x3 / 2x2 pixel |
| Characters | nothing | unchanged |

Layout rules: seasonal overlays use the same canvas and anchor as the base art; keep nearest-neighbour filtering and no blending between palette colours. Suggested order: the winter ground atlas, then snow overlays for the main building, market stall, workshop and coop.


## UI: icons, the resident grid, scrolling and mirroring (overhaul, Phases 2-6)

**Icon sizes (game pixels, nearest filter, whole-number scale only):**

| Size | Used for | Where |
| --- | --- | --- |
| 16x16 | standard icons: items and buildings (`icons/icon_<id>.png`), remove / move, job and activity icons (`residents/job_<id>.png`, `act_<id>.png`) | `art/ui/`, `art/ui/icons/`, `art/ui/residents/` |
| 8x8 | small icons: coin, flip, lock, tick, badges (`badge_work`, `badge_new`), scroll indicator | `art/ui/`, `art/ui/residents/` |
| 32x32 | portraits (a 16x16 idle frame 0 shown at zoom 2; zoom 4 on the card) | drawn from the character sheets |
| 36x36 | resident slot frames: `slot_frame`, `slot_empty` (silhouette), `slot_candidate` (waiting arrival) | `art/ui/residents/` |

Placeholders are written by `tools/make_ui_icons_placeholders.gd`, `tools/make_item_icon_placeholders.gd` and `tools/make_resident_ui_placeholders.gd`; they never overwrite a file that exists, so replace any PNG with art of the SAME size.

**Resident grid (Main building, Residents page):** 4 columns x 2 rows of 36 px slots (about 150x74 px; the same at every window scale because the book is drawn in game pixels). Building residents (Dirk, Markus) are not shown. Free places up to the cap are silhouettes. A waiting arrival takes a slot with the candidate frame. At most two badges per slot: needs a work object, new arrival.

**Detail card:** opens inside the same panel with a "< Back" button: large portrait, name, job icon and name, three favourite activity icons (names on hover), description, then Place (only once the workshop exists), Find and Ask to leave (with a Sure? step). An arrival's card has Invite and Decline.

**Scroll rules:** a page may be up to about 1.5 panel heights. It scrolls with the wheel and by dragging empty space; the thin bar shows only when the content is taller than the panel. Nothing runs per frame.

**Mirroring (market stall, workshop):** buildings are normal or mirrored only (`orientations [0, 1]`, saved as `"o"`). On the isometric grid a left-right screen mirror is the grid axis swap (x, y) -> (y, x) with the footprint w x h -> h x w, not x -> w-1-x (`Occupancy.turned_offset`). Draw buildings **facing south** (the normal view). Put any **text or sign in its own layer with `"mirror": false`**: the layer moves with the mirrored building but is not flipped, so lettering stays readable. Layers without the flag are flipped with the sprite around the anchor.
