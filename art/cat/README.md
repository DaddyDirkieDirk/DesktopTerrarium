# Cat art

The cat is drawn with placeholder shapes until real art exists. To swap it in, no code changes:

1. In Godot, create a **SpriteFrames** resource and save it as `res://art/cat/cat_frames.tres`.
2. Give it these animations (names must match exactly):

| Animation | When it plays |
|---|---|
| `idle`  | standing around |
| `walk`  | wandering, or walking to a spot |
| `sit`   | sitting at the island edge (before fishing exists) |
| `fish`  | sitting at the edge with a rod. The game draws the line, bobber and hook from `Tuning.CAT_ROD_TIP` (offset from the feet, facing right), so make your rod tip land there |
| `nap`   | sleeping |
| `react` | the cat was clicked |

3. Draw every frame **facing right**; the game flips it for left. Put the character's **feet at the
   bottom-centre** of the frame. If the sprite sits too high or low, adjust `Tuning.CAT_SPRITE_OFFSET`.
4. Any animation that is missing falls back to the placeholder drawing, so you can add them one at a time.

Performance tip: every animation frame that changes forces the whole window to repaint, which is the
costliest thing this game does. Keep `idle`, `sit`, `fish` and `nap` to slow loops (a couple of frames per
second) and set their speed in the SpriteFrames editor accordingly.
