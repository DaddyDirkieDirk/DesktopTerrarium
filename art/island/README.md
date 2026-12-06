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
| `diag_s`, `diag_n` | 45-degree cut: the cell is cut along its own E-W diagonal. `diag_s` keeps the **north** half (a flat cliff face faces the viewer, so it is 88 x 70 like the edges); `diag_n` keeps the **south** half (back edge, no face) |
| `diag_e`, `diag_w` | 45-degree cut along the N-S diagonal. `diag_e` keeps the **west** half, `diag_w` the **east** half. The cut is edge-on in this view: just a lip, no face |

### Diagonal pieces

A diagonal piece is the 88 x 44 diamond with half of it missing (a triangle: 88 wide at the cut,
22 tall for the flat cuts, 44 tall for the vertical ones). Leave the cut-away half **transparent**.
They appear where the coast steps along a diagonal (two or more neighbouring corner cells in a
row); a lone corner keeps its square `corner_*` piece. Which piece goes where is the lookup table
`IslandMap.DIAGONALS` in `scripts/island_map.gd`.

## Underside: `underside.png`

The hanging rock, dirt and roots. It is drawn centred on the underside apex (the lowest point
of the island), instead of the placeholder cone. Make it about as wide as your island.
