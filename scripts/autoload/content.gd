extends Node
## Loads every critter species, combination and weed type from res://content (the economy has no per-item data any more: see Economy).

const SPECIES_DIR := "res://content/species"
const COMBO_DIR := "res://content/combinations"
const WEED_PATH := "res://content/weeds/weeds.json"
## Growth stages of a weed, in order. The frames of a type are listed in the same order.
const WEED_STAGES := ["small", "medium", "large"]

var species := {}  # String id -> SpeciesData
var combinations: Array[CombinationData] = []
## Weed type id -> {id, name, frames: [small, medium, large], sway, weight, tags}. See content/weeds/weeds.json.
var weed_types := {}
## Sprite sheet id of the weed sheet (declared in art/sprites_custom.json).
var weed_sheet := "weeds.sheet"


func _ready() -> void:
	for path in _resource_paths(SPECIES_DIR):
		var sp := load(path) as SpeciesData
		if sp != null and sp.id != "":
			species[sp.id] = sp
	for path in _resource_paths(COMBO_DIR):
		var c := load(path) as CombinationData
		if c != null:
			combinations.append(c)
	load_weed_types()


func load_weed_types(path := WEED_PATH) -> void:
	weed_types.clear()
	if not FileAccess.file_exists(path):
		push_warning("Content: %s not found; there will be no weeds." % path)
		return
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		push_warning("Content: %s is not valid JSON (line %d: %s); there will be no weeds." % [path, json.get_error_line(), json.get_error_message()])
		return
	weed_sheet = str(json.data.get("sheet", weed_sheet))
	var types: Dictionary = json.data.get("types", {})
	for id in types:
		var e: Dictionary = types[id]
		var fr: Array = e.get("frames", [])
		if fr.size() != WEED_STAGES.size():
			push_warning("Content: weed type '%s' needs %d frames (small, medium, large); skipped." % [id, WEED_STAGES.size()])
			continue
		weed_types[str(id)] = {
			"id": str(id), "name": str(e.get("name", str(id).capitalize())),
			"frames": [int(fr[0]), int(fr[1]), int(fr[2])],
			"sway": float(e.get("sway", 0.0)), "weight": float(e.get("weight", 1.0)),
			"tags": e.get("tags", []),
		}


## Weed type ids, sorted (so seeded picks do not depend on dictionary order).
func weed_ids() -> Array[String]:
	var out: Array[String] = []
	for id in weed_types:
		out.append(str(id))
	out.sort()
	return out


## A weed type picked by its spawn weight with `rng` (stable order). "" if none can spawn.
func pick_weed_type(rng: RandomNumberGenerator) -> String:
	var ids := weed_ids()
	var total := 0.0
	for id in ids:
		total += maxf(0.0, float(weed_types[id]["weight"]))
	if total <= 0.0:
		return ""
	var r := rng.randf() * total
	for id in ids:
		r -= maxf(0.0, float(weed_types[id]["weight"]))
		if r <= 0.0:
			return id
	return ids[ids.size() - 1]


## Logs a warning for every listed weed frame that is missing from the sheet or fully transparent (an empty slot).
func check_weed_frames() -> void:
	var sh := Art.sheet(weed_sheet)
	if sh == null:
		return  # Art has already warned once about the sheet
	for id in weed_ids():
		for i in WEED_STAGES.size():
			var f: int = weed_types[id]["frames"][i]
			if f < 0 or f >= sh.count:
				push_warning("Weeds: '%s' %s frame %d is outside the sheet (%d frames)." % [id, WEED_STAGES[i], f, sh.count])
			elif sh.is_blank(f):
				push_warning("Weeds: '%s' %s frame %d is fully transparent (nothing drawn there yet)." % [id, WEED_STAGES[i], f])


func sorted_species() -> Array[SpeciesData]:
	var out: Array[SpeciesData] = []
	for sp in species.values():
		out.append(sp)
	out.sort_custom(func(a: SpeciesData, b: SpeciesData) -> bool:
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
