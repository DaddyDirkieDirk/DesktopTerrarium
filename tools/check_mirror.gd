extends Node
## Checks mirrored placement of buildings (Phase 2): the shared offset helper (isometric map: a screen mirror swaps the grid axes and turns the footprint), access/serving/waiting/stand tiles
## of the market stall and the workshop in both states, can_place on the mirrored footprint, the sprite flip around the anchor, layer positions and the
## per-layer mirror flag, the coin position, the bench still turning (swap), and the save round trip of the flag. Never touches your save.
## Run: godot --headless --path . res://tools/check_mirror.tscn

const TEST_SAVE := "user://check_mirror_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _spot(id: String, o: int) -> Vector2i:
	var def := Content.placeable_def(id)
	for y in range(Tuning.GRID):
		for x in range(Tuning.GRID):
			var c := Vector2i(x, y)
			if _t.map.can_place_plus(def, c, o, _t.people_cells())["ok"]:
				return c
	return IslandMap.NO_CELL


func _tagged(def: Dictionary, tile: Vector2i, o: int, tag: String) -> Array:
	var out := []
	for a in Occupancy.access_cells(def, tile, o):
		if str(a["tag"]) == tag:
			out.append(a["cell"])
	return out


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Visits.enabled = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_t = main.get_node("Terrarium")
	_t.new_island(4242)
	await get_tree().process_frame

	# --- the helper and the defs
	var stall := Content.placeable_def("market_stall")
	var shop := Content.placeable_def("workshop")
	var bench := Content.placeable_def("bench")
	_expect(bool(stall["mirror"]) and bool(shop["mirror"]) and not bool(bench["mirror"]), "buildings mirror, the bench does not")
	_expect(Occupancy.turned_offset(stall, Vector2i(0, 1), 1) == Vector2i(1, 0), "stall offset (0,1) swaps to (1,0): the map is isometric, so a screen mirror swaps the grid axes")
	_expect(Occupancy.turned_offset(stall, Vector2i(1, -1), 1) == Vector2i(-1, 1), "Dirk's post (1,-1) moves to (-1,1)")
	_expect(Occupancy.turned_offset(stall, Vector2i(0, 1), 0) == Vector2i(0, 1), "orientation 0 changes nothing")
	_expect(Occupancy.turned_offset(bench, Vector2i(1, 0), 1) == Vector2i(0, 1), "a bench still swaps x and y")
	_expect(Occupancy.size_of(stall, 1) == Vector2i(1, 3) and Occupancy.size_of(shop, 1) == Vector2i(4, 4), "a mirrored building turns its footprint (w x h becomes h x w; the 4x4 workshop stays 4x4)")
	var t0 := Vector2i(10, 10)
	var w1 := _tagged(stall, t0, 1, "waiting")
	_expect(w1.has(Vector2i(11, 10)) and w1.has(Vector2i(11, 12)) and w1.has(Vector2i(12, 11)) and w1.size() == 3, "waiting tiles follow the mirrored footprint")
	_expect(_tagged(stall, t0, 1, "serving") == [Vector2i(11, 11)] and _tagged(stall, t0, 1, "stand") == [Vector2i(9, 11)], "serving stays, the stand tile goes to the other side")

	# --- a placed, mirrored stall and workshop
	var st := _spot("market_stall", 1)
	_expect(st != IslandMap.NO_CELL, "a spot for a mirrored stall exists")
	var po := _t.place_object("market_stall", st, 1)
	_expect(po != null and po.mirrored and po.flip_h and po.orientation == 1, "the stall is mirrored and its sprite flipped")
	var an: Array = Content.placeables["market_stall"]["anchor"]
	_expect(is_equal_approx(po.offset.x, -(64.0 - float(an[0]))), "the flipped canvas extends the other way around the anchor")
	_expect(_k().serving_cell() == st + Vector2i(1, 1) and _k().post_cell() == st + Vector2i(-1, 1), "serving cell and Dirk's post found for the mirrored stall")
	_expect(_t.map.occ.has_tag(st + Vector2i(1, 0), Occupancy.Tag.WAITING) and _t.map.occ.has_tag(st + Vector2i(1, 2), Occupancy.Tag.WAITING) and po.cells.size() == 3 and po.cells[0] == st and po.cells[2] == st + Vector2i(0, 2), "waiting tags set, footprint 1x3")
	_expect((po.get_state() as Dictionary)["o"] == 1, "the mirror flag is saved with the building")
	var coin_n: Vector2 = _k().coin_pos() - po.position
	_expect(coin_n.x == -float(Content.placeables["market_stall"]["art"]["coin_at"][0]), "the coin popup mirrors")
	# layers: moved to the mirrored position, flipped unless the layer says no
	var s1 := Sprite2D.new()
	po._mirror_layer(s1, {"id": "x"}, [4, -20], [0, 0, 8, 8])
	var s2 := Sprite2D.new()
	po._mirror_layer(s2, {"id": "sign", "mirror": false}, [4, -20], [0, 0, 8, 8])
	_expect(s1.position == Vector2(-12, -20) and s1.flip_h, "a layer moves to -(x + w) and flips")
	_expect(s2.position == Vector2(-12, -20) and not s2.flip_h, "a layer with mirror false moves but does not flip")
	s1.free()
	s2.free()
	_t.remove_placed(po)

	var wk := _spot("workshop", 1)
	var wo := _t.place_object("workshop", wk, 1)
	_expect(wo != null and wo.mirrored and Workshop.post_cell() == wk + Vector2i(4, 1), "Markus's stand tile (1,4) mirrors to (4,1)")
	_t.remove_placed(wo)

	# --- save round trip
	var po2 := _t.place_object("market_stall", st, 1)
	SaveSystem.save_game()
	var saved := _t.get_state()
	var found := false
	for e in saved.get("placed", []):
		if str(e["id"]) == "market_stall" and int(e["o"]) == 1:
			found = true
	_expect(found, "the terrarium state carries the mirrored stall with o = 1")
	_t.remove_placed(po2)
	var back := _t.restore_placed("market_stall", st, 1)
	_expect(back != null and back.mirrored and back.flip_h, "restoring a mirrored stall flips it again")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("check_mirror: %d failures" % _bad)
	get_tree().quit()


func _k() -> Stall:
	return Kiosk.by_id("market_stall")
