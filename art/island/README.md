# Island art slots

The island is drawn from code placeholders. To use real art, drop PNG (or WebP) files here with
these names; any that are missing keep the placeholder. Images are drawn **unscaled** (the whole
island node is scaled to fit the window).

## Tiles: `tile_<piece>.png`

- Size: 88 px wide (`Tuning.TILE.x`). The top surface is the 88 x 44 diamond at the **top** of the
  image; for pieces with a cliff face, the face hangs below it (`Tuning.THICKNESS` = 26 px), so those
  images are 88 x 70.
- The image is placed with its top-left at (cell centre - (44, 22)).
- Piece names (the neighbours that are open sky; SE and SW are the two visible front sides):

| Piece | Meaning |
|---|---|
| `interior` | all neighbours are land |
| `edge_se`, `edge_sw` | front cliff edge, with a cliff face on that side |
| `edge_nw`, `edge_ne` | back edge (no visible face, only a rim) |
| `corner_s` | front corner: both SE and SW are open |
| `corner_e`, `corner_w`, `corner_n` | right, left and back corners |
| `strip_a`, `strip_b` | a narrow neck (two opposite sides open) |
| `peninsula_se`, `_sw`, `_nw`, `_ne` | only that side is land |
| `islet` | a single tile |
| `inner_s`, `inner_e`, `inner_w`, `inner_n` | inner corner: all sides land, only the diagonal beyond is sky |

## Underside: `underside.png`

The hanging rock, dirt and roots. It is drawn centred on the underside apex (the lowest point
of the island), instead of the placeholder cone. Make it about as wide as your island.
