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
	load_placeables()
	load_ground()
	load_resources()


const GROUND_PATH := "res://content/world/ground.json"
## Ground type id -> its JSON entry (content/world/ground.json), in file order. "grass" is the default every tile starts as (and is how a tile is put back).
var ground_types := {}


func load_ground(path := GROUND_PATH) -> void:
	ground_types.clear()
	var json := JSON.new()
	if not FileAccess.file_exists(path) or json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		push_warning("Content: %s missing or not valid JSON; the ground cannot be changed." % path)
		return
	var g: Dictionary = json.data.get("ground", {})
	for id in g:
		var e: Dictionary = (g[id] as Dictionary).duplicate(true)
		e["id"] = str(id)
		ground_types[str(id)] = e


## The tile atlas (a sheet id) a ground type is drawn from, "" if it has none (flat colour fill).
func ground_sheet(id: String) -> String:
	return str((ground_types.get(id, {}) as Dictionary).get("sheet", ""))


## How costly a tile of this ground is to cross (1.0 = grass; "" is grass).
func ground_walk_cost(id: String) -> float:
	return clampf(float((ground_types.get(id, {}) as Dictionary).get("walk", 1.0)), 0.1, 4.0)


const PLACEABLES_PATH := "res://content/placeables/placeables.json"
## Placeable id -> its JSON entry (content/placeables/placeables.json): buildings, decorations and work objects the player places.
var placeables := {}


func load_placeables(path := PLACEABLES_PATH) -> void:
	placeables.clear()
	var json := JSON.new()
	if not FileAccess.file_exists(path) or json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		push_warning("Content: %s missing or not valid JSON; nothing can be placed." % path)
		return
	var p: Dictionary = json.data.get("placeables", {})
	for id in p:
		var e: Dictionary = (p[id] as Dictionary).duplicate(true)
		e["id"] = str(id)
		placeables[str(id)] = e


## The can_place definition (Occupancy.def) of a placeable. Empty if the id is unknown.
func placeable_def(id: String) -> Dictionary:
	if not placeables.has(id):
		return {}
	var e: Dictionary = placeables[id]
	var f: Array = e.get("footprint", [1, 1])
	var access := []
	for a in e.get("access", []):
		var off: Array = a.get("offset", [0, 0])
		access.append({"offset": Vector2i(int(off[0]), int(off[1])), "tag": str(a.get("tag", ""))})
	var orient: Array = []
	for o in e.get("orientations", [0]):
		orient.append(int(o))
	var extra := {}
	# LAYOUT: rows of characters, one per footprint row (y), one character per column (x): X = solid (blocks walking), anything else walks.
	var layout: Array = e.get("layout", [])
	if not layout.is_empty():
		var solid: Array[Vector2i] = []
		for y in layout.size():
			var row := str(layout[y])
			for x in row.length():
				if row[x] == "X":
					solid.append(Vector2i(x, y))
		extra["solid"] = solid
	var seats := []
	for s in e.get("seats", []):
		var so: Array = s.get("offset", [0, 0])
		var sd := (s as Dictionary).duplicate()
		sd["offset"] = Vector2i(int(so[0]), int(so[1]))
		seats.append(sd)
	if not seats.is_empty():
		extra["seats"] = seats
	extra.merge({"orientations": orient, "mirror": str(e.get("category", "")) == "building", "blocks": bool(e.get("blocks", true)), "access": access, "displaces_weeds": true, "placement": str(e.get("placement", "land"))}, false)
	return Occupancy.def(id, Occupancy.Occ.PLACED, Vector2i(int(f[0]), int(f[1])), extra)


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


# ------------------------------------------------------------------ resources (fish, produce, goods)

const RESOURCES_PATH := "res://content/world/resources.json"
## Resource id -> {name, icon, price}, and the order they are listed in (content/world/resources.json).
var resources := {}
var resource_order: Array[String] = []
var _resource_sheet: Texture2D
var _resource_frame := 16
var _coin_frame := 3
var _mushroom_frame := 4
var _icons := {}  # frame -> AtlasTexture, made once


func load_resources(path := RESOURCES_PATH) -> void:
	resources.clear()
	resource_order.clear()
	_icons.clear()
	var json := JSON.new()
	if not FileAccess.file_exists(path) or json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		push_warning("Content: %s missing or not valid JSON; falling back to fish only." % path)
		resources = {"fish": {"name": "fish", "icon": 0, "price": Tuning.UNIT_PRICE}}
		resource_order = ["fish"]
		return
	var d: Dictionary = json.data
	_resource_frame = int(d.get("frame", 16))
	_coin_frame = int(d.get("coin_icon", 3))
	_mushroom_frame = int(d.get("mushroom_icon", 4))
	var sheet_path := str(d.get("sheet", "res://art/icons/spr_resources.png"))
	_resource_sheet = load(sheet_path) as Texture2D if ResourceLoader.exists(sheet_path) else null
	var r: Dictionary = d.get("resources", {})
	for id in d.get("order", r.keys()):
		if r.has(id):
			resource_order.append(str(id))
			resources[str(id)] = (r[id] as Dictionary).duplicate(true)


func resource_name(id: String) -> String:
	return str((resources.get(id, {}) as Dictionary).get("name", id))


func resource_price(id: String) -> int:
	return maxi(1, int((resources.get(id, {}) as Dictionary).get("price", Tuning.UNIT_PRICE)))


## The 16x16 icon of a resource (null if the sheet is missing).
func resource_icon(id: String) -> Texture2D:
	return sheet_icon(int((resources.get(id, {}) as Dictionary).get("icon", 0)))


## The lowest price of any resource (a visitor needs at least this much to shop).
func cheapest_price() -> int:
	var best := 0
	for id in resources:
		var p := resource_price(str(id))
		best = p if best == 0 else mini(best, p)
	return maxi(1, best)


func coin_icon() -> Texture2D:
	return sheet_icon(_coin_frame)


func mushroom_icon() -> Texture2D:
	return sheet_icon(_mushroom_frame)


## Frame `i` of the resource icon sheet (shared, cached).
func sheet_icon(i: int) -> Texture2D:
	if _resource_sheet == null:
		return null
	if not _icons.has(i):
		var at := AtlasTexture.new()
		at.atlas = _resource_sheet
		var cols := maxi(1, int(_resource_sheet.get_width()) / _resource_frame)
		at.region = Rect2(float(i % cols * _resource_frame), float(i / cols * _resource_frame), float(_resource_frame), float(_resource_frame))
		_icons[i] = at
	return _icons[i]
