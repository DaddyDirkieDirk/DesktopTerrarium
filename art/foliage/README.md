# Swaying foliage art slots

Drop images here and they replace the placeholder drawings. Missing files fall back to the
placeholders, so you can swap them one at a time. PNG or WebP.

| File | Used for |
|---|---|
| `tuft_0` .. `tuft_3` | the four grass tuft variants (picked by the tuft's variant number) |
| `flower_0` .. `flower_3` | the four flower patch variants |

## Anchoring (this matters for the sway)

The wind shader bends each vertex by its **height above the node's origin**, with no UV or
texture involved. So:

- The **bottom-centre of the image sits on the origin** (the game draws the image with that
  anchor for you). Anything below the plant's base, such as a shadow, will not sway if it is
  drawn semi-transparent (vertices with alpha under 0.5 stay fixed) - but the simplest is to leave
  the shadow out of the image; the game draws the ground shadow itself.
- The plant grows **upwards** from the bottom edge. Trim the image so the base is on the bottom row.
- A tuft is about 24 x 16 px; a flower patch about 40 x 24 px (island units, before the island is scaled down).
- A quad sprite only has four corners, so the whole top edge shifts together (a lean, not a curve).
  If you want a curve, cut the art into a few horizontal strips or ask for a mesh version.

How much each kind sways is set in `Tuning.SWAY` (scripts/tuning.gd): `amount` (0 = still) and
`height` (the blade height that counts as a full tip).
