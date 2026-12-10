class_name SpeciesData
extends Resource
## One weed or creature species. Create new ones as .tres files in
## res://content/species/ - no code changes needed.

enum Kind { WEED, CREATURE }

@export var id := ""
@export var display_name := ""
@export_multiline var description := ""
## Shown in the journal while the species is still undiscovered.
@export_multiline var hint := ""
@export var kind := Kind.WEED
## Placeholder art style: fern, moss, vine, mushroom, tuft, beetle, frog, firefly
@export var shape := ""
## Frames in the art sheet that are different LOOKS of the same plant (picked per tile), not growth
## stages. 1 = the sheet has one frame per growth stage (4 frames).
@export var art_variants := 1
@export var color := Color.WHITE
@export var accent := Color.WHITE
## Starters are available (and in the journal) from the beginning.
@export var starter := true
@export var sort_order := 0
## How likely this species is to appear on its own (0 = never spawns naturally).
## Starters appear on new islands; others spawn only after being discovered.
@export var spawn_weight := 1.0

@export_group("Weed needs")
## Water lost per second (water runs 0..1).
@export var water_use := 0.01
## Comfortable light range (0..1). See TimeSystem.light_level().
@export var light_min := 0.0
@export var light_max := 1.0
@export var nutrient_min := 0.2
## Seconds (at 1x speed, ideal conditions) to advance one growth stage.
@export var stage_time := 30.0

@export_group("Creature")
@export var speed := 40.0
@export var night_active := false
## Species id this creature likes to hang around. Empty = none.
@export var attracted_to := ""
