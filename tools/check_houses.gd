extends Node
## Checks the house groundwork: a placeable with `beds` raises the resident cap, `unique` allows one only (also while its order is pending), `placement` "edge" and
## "interior" constrain where it goes, residents sleep at their own house's door (the rest in the main building), the cap is shown by Residents.resident_cap.
## The houses are made up here (content is not touched). Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_houses.tscn

const TEST_SAVE := "user://check_houses_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _house(id: String, beds: int, extra := {}) -> void:
	var e := {"category": "building", "name": id, "footprint": [2, 2], "orientations": [0, 1], "blocks": true,
		"access": [{"offset": [0, 2], "tag": "door"}], "canvas": [32, 32], "anchor": [16, 24], "unique": true, "beds": beds,
		"art": {"atlas": "decorations/decor_atlas.png", "rect": [0, 0, 16, 16], "overlays": []}, "cost": 0, "appeal": 0.0, "provides_activity_spot": []}
	e.merge(extra, true)
	e["id"] = id
	Content.placeables[id] = e


func _spot(id: String) -> Vector2i:
	for c in _t.map.land_cells:
		if _t.map.can_place_plus(Content.placeable_def(id), c, 0, [])["ok"]:
			return c
	return IslandMap.NO_CELL


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Visits.enabled = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_t = main.get_node("Terrarium")
	_t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true
	_house("test_cottage", 2)
	_house("test_hut", 1)
	_house("test_cliff_house", 1, {"placement": "edge"})
	_house("test_inner_house", 1, {"placement": "interior"})

	var base := Residents.resident_cap()
	_expect(base == Home.resident_cap(), "no house: the cap is the main building's")
	var cs := _spot("test_cottage")
	_expect(cs != IslandMap.NO_CELL, "a cottage fits somewhere")
	var po := _t.place_object("test_cottage", cs, 0)
	_expect(po != null and _t.is_placed("test_cottage"), "the cottage stands")
	_expect(Residents.resident_cap() == mini(base + 2, Tuning.MAX_RESIDENTS), "a 2-bed house raises the cap by 2 (%d)" % Residents.resident_cap())
	_expect(_t.house_door(po) != IslandMap.NO_CELL and _t.map.occ.has_tag(_t.house_door(po), Occupancy.Tag.HOUSE_DOOR), "its door tile is tagged")
	var again := _spot("test_cottage")
	var pl := _t.placement
	pl.start("test_cottage")
	_expect(again == IslandMap.NO_CELL or pl.validity(again, 0, true)["reason"] == "already_built", "a second cottage is refused: already built")
	pl.cancel()
	_t.remove_placed(po)
	_expect(Residents.resident_cap() == base and not _t.is_placed("test_cottage"), "removed: the cap drops back and it can be built again")

	# Two residents, one 1-bed house: the first sleeps there, the second in the main building.
	var hs := _spot("test_hut")
	var hut := _t.place_object("test_hut", hs, 0)
	Residents.spawn_person("Ann", 0.2, "barry", _t.map.anchor(_t.map.entrance), "")
	Residents.spawn_person("Bob", 0.6, "bill", _t.map.anchor(_t.map.entrance), "")
	var tenants := 0
	var door := _t.house_door(hut)
	var count := 0
	for p in Residents.people():
		if Residents.is_building_resident(p.archetype):
			continue
		count += 1
		var h := Residents.house_for(p)
		if h == hut:
			tenants += 1
			_expect(Residents.bed_cell(p) == door, "the house's resident goes to its door")
		else:
			_expect(Residents.bed_cell(p) == _t.map.entrance, "everyone else goes to the main building's entrance")
	_expect(count >= 2, "at least two residents live here for the test (%d)" % count)
	_expect(tenants == 1, "one bed: exactly one resident has the hut (%d)" % tenants)
	_t.remove_placed(hut)

	# Placement rules.
	var cl_ok := 0
	var cl_bad := 0
	var inner_ok := 0
	var inner_bad := 0
	for c in _t.map.land_cells:
		var r1 := _t.map.can_place(Content.placeable_def("test_cliff_house"), c, 0)
		if r1["ok"]:
			cl_ok += 1
			_expect(_touches_sky(r1["cells"]), "edge house: an accepted spot really touches the sky")
		elif r1["reason"] == "needs_edge":
			cl_bad += 1
		var r2 := _t.map.can_place(Content.placeable_def("test_inner_house"), c, 0)
		if r2["ok"]:
			inner_ok += 1
		elif r2["reason"] == "too_near_edge":
			inner_bad += 1
	_expect(cl_ok > 0 and cl_bad > 0, "edge rule: some spots allowed, some refused (%d / %d)" % [cl_ok, cl_bad])
	_expect(inner_bad > 0, "interior rule: spots near the edge are refused (%d)" % inner_bad)
	print("interior spots: %d" % inner_ok)
	print("check_houses: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _touches_sky(cells: Array) -> bool:
	for c in cells:
		for d in IslandMap.DIRS4:
			if not _t.map.is_land(c + d):
				return true
	return false
