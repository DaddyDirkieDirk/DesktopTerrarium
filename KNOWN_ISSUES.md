# Known issues

- **Tower house has no picture.** Frame 3 of `art/buildings/spr_mainbuilding.png` is empty; `tools/check_upgrade.tscn` fails on it until it is drawn.
- **`DESIGN.md` is partly out of date** (it describes earlier phases, e.g. a single stock). `PROGRESS_NOTES.md` is the current record.

## Running the checks

Each `tools/check_*.tscn` runs with `godot --headless --path . res://tools/<name>.tscn`. `check_generation` takes a few minutes.
