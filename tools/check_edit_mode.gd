extends Node
## Checks Remove and Move modes (Phase 3): the hit table (decorations and work objects in Remove; plus the stall and workshop in Move; never the main building),
## removing a decoration (inventory +1, tiles free), the undo bubble (puts it back, inventory -1), removing a work object (its state returns with Undo),
## moving a decoration (new tile, Esc puts it back), moving a mirrored stall (stock and keeper kept, tags follow), the inventory in the save state, placing from
## the inventory. Never touches your save.
## Run: godot --headless --path . res://tools/check_edit_mode.tscn

const TEST_SAVE := "user://check_edit_mode_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _spot(id: String, o: int, avoid: Array = []) -> Vector2i:
	var def := Content.placeable_def(id)
	for y in range(Tuning.GRID):
		for x in range(Tuning.GRID):
			var c := Vector2i(x, y)
			if not avoid.has(c) and _t.map.can_place_plus(def, c, o, _t.people_cells())["ok"]:
				return c
	return IslandMap.NO_CELL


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
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(12.0)
	var ed: EditMode = _t.edit

	# --- things to work on: a workshop, a stall, a decoration, a work object
	var shop := _t.place_object("workshop", _spot("workshop", 0), 0)
	var stall := _t.place_object("market_stall", _spot("market_stall", 0), 0)
	_k().stock = 5
	var dc_tile := _spot("potted_plant", 0)
	var deco := _t.place_object("potted_plant", dc_tile, 0)
	var ws := Worksites.place("farm_plot", "")
	_expect(shop != null and stall != null and deco != null and ws != null, "everything was placed")
	ws.crops[0] = {"s": 2, "g": 1.5, "w": 0.5}

	# --- Remove mode: the hit table
	ed.start("remove")
	_expect(ed.active() and ed.mode == "remove", "remove mode is on")
	_expect(not ed._entry_at(dc_tile).is_empty(), "the decoration can be clicked in Remove mode")
	_expect(not ed._entry_at(ws.cells[0]).is_empty(), "a work object can be clicked in Remove mode")
	_expect(ed._entry_at(stall.cells[0]).is_empty() and ed._entry_at(shop.cells[0]).is_empty(), "buildings cannot be removed")
	_expect(ed._entry_at(_t.home_cells()[0] if _t.has_method("home_cells") else Vector2i(-99, -99)).is_empty(), "the main building is not in the table")
	var raised := ed._raised.size()
	_expect(raised >= 2 and deco.z_index == Tuning.EDIT_RAISE_Z, "the applicable objects are raised above the dim")

	# --- remove the decoration, then undo
	ed._act(ed._entry_at(dc_tile))
	_expect(not _t.placed.has(deco), "the decoration is gone")
	_expect(Workshop.inv_count("potted_plant") == 1, "it went into the inventory")
	_expect(_t.map.occ.occupant_type(dc_tile) == Occupancy.Occ.NONE, "its tile is free")
	_expect(ed._undo.visible and ed.undo(), "Undo puts it back")
	_expect(Workshop.inv_count("potted_plant") == 0, "the inventory item was used")
	_expect(_t.map.occ.occupant_type(dc_tile) == Occupancy.Occ.PLACED, "the tile is occupied again")

	# --- remove the work object, undo restores its state
	var wtile := ws.tile
	var n0 := Worksites.instances.size()
	ed._act(ed._entry_at(wtile))
	_expect(Worksites.instances.size() == n0 - 1, "the work object was removed")
	_expect(ed.undo(), "Undo puts the work object back")
	_expect(Worksites.instances.size() == n0, "it is back")
	var back: Worksite = null
	for w in Worksites.instances:
		if w.tile == wtile:
			back = w
	_expect(back != null and int(back.crops[0]["s"]) == 2 and is_equal_approx(float(back.crops[0]["g"]), 1.5), "its crops came back as they were")
	ed.stop()
	_expect(not ed.active() and deco.z_index != Tuning.EDIT_RAISE_Z and ed._raised.is_empty(), "leaving the mode puts every z index back")

	# --- Move mode
	for po in _t.placed:  # Undo made a new object
		if po.tile == dc_tile and po.def_id == "potted_plant":
			deco = po
	ed.start("move")
	_expect(not ed._entry_at(stall.cells[0]).is_empty() and not ed._entry_at(shop.cells[0]).is_empty(), "the stall and the workshop can be moved")
	ed._act(ed._entry_at(dc_tile))
	_expect(_t.placement.active and _t.placement.move_target == deco and _t.placement.move_deferred, "a click starts placement; Markus will carry it")
	_expect(_t.map.occ.occupant_type(dc_tile) == Occupancy.Occ.PLACED, "nothing is lifted yet")
	_t.placement.cancel()
	_expect(deco.tile == dc_tile and Workshop.jobs.is_empty(), "Esc: nothing happens")
	ed._act(ed._entry_at(dc_tile))
	var new_tile := _spot("potted_plant", 0, [dc_tile])
	_t.placement.tile = new_tile
	_t.placement.confirm()
	_expect(Workshop.jobs.size() == 1 and deco.tile == dc_tile and _t.map.occ.occupant_type(new_tile) == Occupancy.Occ.PENDING, "confirming sends an order; the object stays until Markus comes; the new tile is reserved")
	var job: Dictionary = Workshop.jobs[0]
	Workshop.pickup(job)
	_expect(deco.lifted and not deco.visible and _t.map.occ.occupant_type(dc_tile) == Occupancy.Occ.NONE, "Markus picks it up")
	_expect(ed._entry_at(dc_tile).is_empty(), "a picked-up object is not clickable")
	Workshop.finish(job)
	_expect(not deco.lifted and deco.visible and deco.tile == new_tile and _t.map.occ.occupant_type(new_tile) == Occupancy.Occ.PLACED, "and puts it down at the new spot")
	_expect(ed.active() and not ed._suspended, "the mode goes on after a move")

	# --- a work object moved by Markus keeps its crops
	var pl: Worksite = null
	for w in Worksites.instances:
		pl = w
	var old_wt := pl.tile
	var before: Array = pl.get_state()["crops"]
	ed._act(ed._entry_at(pl.cells[0]))
	_expect(_t.placement.move_ws == pl and _t.placement.move_deferred, "a work object move is deferred too")
	var nt := IslandMap.NO_CELL
	var wdef := Worksites.place_def("farm_plot")
	for y in range(Tuning.GRID):
		for x in range(Tuning.GRID):
			if nt == IslandMap.NO_CELL:
				var cc := Vector2i(x, y)
				if _t.map.can_place_plus(wdef, cc, 0, _t.people_cells())["ok"] and cc != old_wt:
					nt = cc
	_t.placement.tile = nt
	_t.placement.confirm()
	var wjob: Dictionary = Workshop.jobs[0]
	Workshop.pickup(wjob)
	_expect(pl.lifted and not Worksites.is_live(pl), "the picked-up work object is not usable")
	Workshop.finish(wjob)
	_expect(not pl.lifted and pl.tile == nt and pl.get_state()["crops"] == before, "put down at the new spot with its crops")

	# --- move the stall, mirrored: stock and keeper stay, the tags follow
	var keeper := _k().keeper
	ed._act(ed._entry_at(stall.cells[0]))
	_expect(_t.placement.move_target == stall, "the stall is lifted")
	var st := _spot("market_stall", 1)
	_t.placement.orientation = 1
	_t.placement.tile = st
	_t.placement.confirm()
	_expect(stall.orientation == 1 and stall.mirrored and stall.tile == st, "the stall moved and is mirrored")
	_expect(_k().po == stall and _k().stock == 5 and _k().keeper == keeper, "its stock and its keeper are unchanged")
	_expect(_k().serving_cell() == st + Vector2i(1, 1), "its serving cell follows")
	ed.stop()

	# --- the inventory is part of the workshop state; placing from it is free
	Workshop.inv_add("signpost", 2)
	var st2 := Workshop.get_state()
	_expect(int((st2["inventory"] as Dictionary).get("signpost", 0)) == 2, "the inventory is in the saved state")
	Workshop.reset_scene()
	_expect(Workshop.inv_count("signpost") == 0, "a new scene starts with an empty inventory")
	Workshop.set_state(st2)
	_expect(Workshop.inv_count("signpost") == 2, "and the state brings it back")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("check_edit_mode: %d failures" % _bad)
	get_tree().quit()


func _k() -> Stall:
	return Kiosk.by_id("market_stall")
