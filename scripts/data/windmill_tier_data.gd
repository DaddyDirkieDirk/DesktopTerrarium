class_name WindmillTierData
extends Resource
## One step of the windmill's repair/upgrade ladder. Add or retune tiers as .tres files in
## res://content/windmill/ - no code changes needed. Tier 0 is the broken starting state.

@export var tier := 0
@export var display_name := ""
@export_multiline var description := ""
## What it costs to reach this tier from the previous one: {"fish": 15, "flour": 5}.
@export var cost := {}
## Effect: multiplies how fast every plant grows (1.0 = no change).
@export var growth_mult := 1.0
## Effect: a slow passive "flour" trickle, in flour per minute of game time.
@export var flour_per_minute := 0.0
## Visuals.
@export_range(0, 6) var blade_count := 4
@export var blade_length := 30.0
@export var tower_color := Color(0.62, 0.5, 0.4)
@export var roof_color := Color(0.65, 0.3, 0.25)
@export var sail_color := Color(0.93, 0.89, 0.8)
## 0 = tidy, 1 = rickety (crooked planks, a dangling sail, no spinning).
@export_range(0.0, 1.0) var damage := 0.0
