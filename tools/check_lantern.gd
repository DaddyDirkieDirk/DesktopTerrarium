extends Node
## Checks lanterns as workshop decorations: none spawn on a new island (and no rocks or flower patches), a placed lantern is lit by the lamplighter's
## pick, survives a save round trip with its lit state, goes away when removed, and an old save's own lamp posts become lantern objects.
## Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_lantern.tscn

const TEST_SAVE := "user://check_lantern_save.json"
var _bad := 0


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
	var t: Terrarium = main.get_node("Terrarium")
	t.new_island(777)
	await get_tree().process_frame
	_expect(t.lanterns.is_empty(), "a new island has no lanterns")
	_expect(t.decor_nodes.is_empty(), "a new island has no rocks or flower patches")
	var cell := IslandMap.NO_CELL
	for c in t.map.land_cells:
		if t.map.can_place(Content.placeable_def("lantern"), c)["ok"]:
			cell = c
			break
	_expect(cell != IslandMap.NO_CELL, "a free tile exists for a lantern")
	var po := t.place_object("lantern", cell, 0)
	_expect(po != null and po.lantern != null and t.lanterns.size() == 1, "placing a lantern makes one lamp")
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(22.0)
	_expect(t.pick_unlit_lantern() == po.lantern, "at night the lamplighter finds it")
	po.lantern.lit = true
	_expect(t.pick_unlit_lantern() == null, "a lit lantern is not picked again")
	var state := t.get_state()
	_expect(not state.has("lanterns") and not state.has("decor"), "the save no longer has lamp post or decor lists")
	t.set_state(state)
	_expect(t.lanterns.size() == 1 and t.lanterns[0].lit and t.lanterns[0].cell == cell, "the lantern and its lit state survive a save round trip")
	t.remove_placed(t.placed[0])
	_expect(t.lanterns.is_empty(), "removing the lantern removes the lamp")
	# An old save: its own lamp posts and rocks.
	state["placed"] = []
	state["lanterns"] = [{"c": [cell.x, cell.y], "lit": false}]
	state["decor"] = [{"k": "rock", "c": [cell.x + 1, cell.y], "v": 0}]
	t.set_state(state)
	_expect(t.lanterns.size() == 1 and t.placed.size() == 1 and t.placed[0].def_id == "lantern", "an old save's lamp post becomes a lantern object")
	_expect(t.decor_nodes.is_empty(), "an old save's rocks are dropped")
	print("check_lantern: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)
