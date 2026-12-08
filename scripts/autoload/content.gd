extends Node
## Loads every species and combination resource from res://content (the economy has no per-item data any more: see Economy).

const SPECIES_DIR := "res://content/species"
const COMBO_DIR := "res://content/combinations"

var species := {}  # String id -> SpeciesData
var combinations: Array[CombinationData] = []


func _ready() -> void:
	for path in _resource_paths(SPECIES_DIR):
		var sp := load(path) as SpeciesData
		if sp != null and sp.id != "":
			species[sp.id] = sp
	for path in _resource_paths(COMBO_DIR):
		var c := load(path) as CombinationData
		if c != null:
			combinations.append(c)


func sorted_species() -> Array[SpeciesData]:
	var out: Array[SpeciesData] = []
	for sp in species.values():
		out.append(sp)
	out.sort_custom(func(a: SpeciesData, b: SpeciesData) -> bool:
		if a.kind != b.kind:
			return a.kind < b.kind
		if a.sort_order != b.sort_order:
			return a.sort_order < b.sort_order
		return a.display_name < b.display_name)
	return out


func _resource_paths(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		# Exported builds list resources as "name.tres.remap".
		var file_name := f.trim_suffix(".remap")
		if file_name.ends_with(".tres"):
			out.append(dir.path_join(file_name))
	return out
