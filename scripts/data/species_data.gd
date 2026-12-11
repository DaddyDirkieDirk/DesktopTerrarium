class_name SpeciesData
extends Resource
## One critter species. Create new ones as .tres files in res://content/species/ - no code changes needed.
## (Weeds are not species any more: they are data entries in content/weeds/weeds.json, see Weed.)

enum Kind { CREATURE }

@export var id := ""
@export var display_name := ""
@export_multiline var description := ""
## Shown in the journal while the species is still undiscovered.
@export_multiline var hint := ""
@export var kind := Kind.CREATURE
## Placeholder art style: beetle, frog, firefly
@export var shape := ""
@export var color := Color.WHITE
@export var accent := Color.WHITE
## Starters are available (and in the journal) from the beginning.
@export var starter := true
@export var sort_order := 0
## How likely this species is to appear on its own (0 = never spawns naturally).
## Starters appear on new islands; others spawn only after being discovered.
@export var spawn_weight := 1.0

@export_group("Creature")
@export var speed := 40.0
@export var night_active := false
## Species id this creature likes to hang around. Empty = none.
@export var attracted_to := ""
