class_name FishData
extends Resource
## One kind of fish the cat can catch. Add new ones as .tres files in
## res://content/fish/ - no code changes needed.

enum Rarity { COMMON, UNCOMMON, RARE, LEGENDARY }

const RARITY_NAMES := ["common", "uncommon", "rare", "legendary"]

@export var id := ""
@export var display_name := ""
@export_multiline var description := ""
@export var rarity := Rarity.COMMON
## Relative drop chance among all fish (bigger = more often).
@export var weight := 10.0
## Multiplies `weight` at night, so some fish only really bite after dark.
@export var night_weight_mult := 1.0
## How much "fish" this catch adds to the player's total.
@export var value := 1
@export var color := Color(0.6, 0.8, 1.0)


func rarity_name() -> String:
	return RARITY_NAMES[rarity]
