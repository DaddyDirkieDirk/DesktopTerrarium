extends Node
## Checks the ground layer (the Groundskeeper's tiles): painting costs money per tile (all or nothing), paved ground refuses weeds and pulls up the weed
## on it, walkers prefer cheap ground, the layer survives a save round trip, a new island starts as plain grass, sky / dock / building tiles refuse.
## Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_ground.tscn

const TEST_SAVE := "user://check_ground_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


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
	_expect(Content.ground_types.has("stone") and Content.ground_types.has("grass"), "ground types are loaded")
	_expect(not _t.map.ground.is_empty() and _t.map.ground.values().all(func(g): return str(g) == "dirt"), "a new island has dirt patches and nothing else")
	_t.map.ground.clear()

	var free := _t.free_weed_cells()
	_expect(free.size() > 6, "free tiles to paint")
	var cells: Array = free.slice(0, 4)
	var w_cell: Vector2i = cells[0]
	# A weed on a tile that is about to be paved is pulled up.
	_t.add_weed(Content.weed_types.keys()[0], w_cell, 0, 0.0, false)
	_expect(_t.weeds.has(w_cell), "a weed grows on the tile")

	Economy.add_money(-Economy.money)
	var cost := int(Content.ground_types["stone"]["cost"])
	var r := _t.paint_ground(cells, "stone")
	_expect(not r["ok"] and r["reason"] == "not_enough_money" and r["painted"] == 0 and _t.map.ground.is_empty(), "no money: nothing is painted")
	Economy.add_money(cost * cells.size() - 1)
	r = _t.paint_ground(cells, "stone")
	_expect(not r["ok"] and _t.map.ground.is_empty(), "one coin short: all or nothing")
	Economy.add_money(1)
	r = _t.paint_ground(cells, "stone")
	_expect(r["ok"] and r["painted"] == cells.size() and r["cost"] == cost * cells.size(), "painted %d tiles for %d" % [r["painted"], r["cost"]])
	_expect(Economy.money == 0, "exactly the price was paid (%d left)" % Economy.money)
	_expect(not _t.weeds.has(w_cell), "the weed on the paved tile is gone")
	_expect(_t.map.ground_id(w_cell) == "stone" and not _t.is_free_for_weed(w_cell), "weeds no longer grow on stone")
	_expect(_t.map.can_place(Content.placeable_def("potted_plant"), w_cell)["ok"], "a decoration can still go on stone")
	r = _t.paint_ground(cells, "stone")
	_expect(not r["ok"] and r["painted"] == 0, "painting the same ground again does nothing")

	# Walking: a paved route is preferred (cost < 1 weight).
	_expect(Content.ground_walk_cost("stone") < 1.0 and Content.ground_walk_cost("") == 1.0, "stone is cheaper to cross than grass")

	# Save round trip.
	var state := _t.get_state()
	_expect(state.has("ground") and (state["ground"] as Dictionary).has("stone"), "the save lists the stone tiles")
	_t.set_state(state)
	_expect(_t.map.ground.size() == cells.size() and _t.map.ground_id(w_cell) == "stone", "the ground survives a save round trip")
	# Putting back grass.
	r = _t.paint_ground([w_cell], "grass", false)
	_expect(r["ok"] and _t.map.ground_id(w_cell) == "" and _t.is_free_for_weed(w_cell), "grass puts the tile back, weeds may grow again")
	# Refusals.
	var sky := Vector2i(0, 0)
	while _t.map.is_land(sky):
		sky += Vector2i(1, 0)
	_expect(_t.ground_problem(sky, "stone") == "sky", "sky takes no ground")
	_expect(_t.ground_problem(_t.map.home_cell, "stone") == "building", "the main building's tiles take none")
	_expect(_t.ground_problem(w_cell, "nonsense") == "unknown_ground", "an unknown type is refused")
	# A new island forgets the ground.
	_t.new_island(99)
	await get_tree().process_frame
	_expect(_t.map.ground.values().all(func(g): return str(g) == "dirt"), "a new island forgets the painted stone (only generated dirt patches)")
	print("check_ground: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)
