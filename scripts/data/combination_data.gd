class_name CombinationData
extends Resource
## Keeping species A and B next to each other for `required_time` seconds
## unlocks `result_id`. Add new ones as .tres files in res://content/combinations/.

@export var id := ""
@export var species_a := ""
@export var species_b := ""
@export var result_id := ""
@export var required_time := 20.0
