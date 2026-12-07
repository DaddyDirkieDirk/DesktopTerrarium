extends Node
## Loads every species and combination resource from res://content.

const SPECIES_DIR := "res://content/species"
const COMBO_DIR := "res://content/combinations"
const FISH_DIR := "res://content/fish"
const WINDMILL_DIR := "res://content/windmill"

var species := {}  # String id -> SpeciesData
var combinations: Array[CombinationData] = []
var fish := {}  # String id -> FishData
var windmill_tiers: Array[WindmillTierData] = []
var _sorted_fish: Array[FishData] = []


func _ready() -> void:
	for path in _resource_paths(SPECIES_DIR):
		var sp := load(path) as SpeciesData
		if sp != null and sp.id != "":
			species[sp.id] = sp
	for path in _resource_paths(COMBO_DIR):
		var c := load(path) as CombinationData
		if c != null:
			combinations.append(c)
	for path in _resource_paths(FISH_DIR):
		var fd := load(path) as FishData
		if fd != null and fd.id != "":
			fish[fd.id] = fd
	for path in _resource_paths(WINDMILL_DIR):
		var wt := load(path) as WindmillTierData
		if wt != null:
			windmill_tiers.append(wt)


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
		var name := f.trim_suffix(".remap")
		if name.ends_with(".tres"):
			out.append(dir.path_join(name))
	return out


## Fish ordered by rarity, then name (for the catch log). Built once; the fish set does not change.
func sorted_fish() -> Array[FishData]:
	if _sorted_fish.is_empty():
		for fd in fish.values():
			_sorted_fish.append(fd)
		_sorted_fish.sort_custom(func(a: FishData, b: FishData) -> bool:
			if a.rarity != b.rarity:
				return a.rarity < b.rarity
			return a.display_name < b.display_name)
	return _sorted_fish


## Weighted random fish; night-loving fish get a bigger share after dark.
func pick_fish(rng: RandomNumberGenerator, night: bool) -> FishData:
	var list := sorted_fish()
	var total := 0.0
	for fd in list:
		total += fd.weight * (fd.night_weight_mult if night else 1.0)
	var r := rng.randf() * total
	for fd in list:
		r -= fd.weight * (fd.night_weight_mult if night else 1.0)
		if r <= 0.0:
			return fd
	return list.back()


func sorted_windmill_tiers() -> Array[WindmillTierData]:
	var out := windmill_tiers.duplicate()
	out.sort_custom(func(a: WindmillTierData, b: WindmillTierData) -> bool: return a.tier < b.tier)
	return out
