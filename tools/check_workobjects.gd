extends Node
## Checks player-placed work objects (Phase 6): a new resident owes their object and nothing is placed for them; the Residents page lists it
## with Place and Auto place; Place uses the ghost (valid and refused spots, the owner takes it); Auto place puts it where the clustering logic
## would; owed residents show a bubble (rate limited) and do activities instead; a resident who moves out leaves the object standing, unowned,
## and the next one with that job takes it over; objects stay when their owner leaves; the save round trip keeps owners. Never touches your save.
## Run: godot --headless --path . res://tools/check_workobjects.tscn

const TEST_SAVE := "user://check_workobjects_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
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
	_owed()
	await _place_with_ghost()
	_auto_place()
	await _bubble()
	_leave_and_take_over()
	_save_round_trip()
	print("check_workobjects: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _person(arch: String) -> Person:
	for p in Residents.people():
		if p.archetype == arch:
			return p
	return null


func _owed() -> void:
	_expect(not Worksites.auto_place_on_move_in, "nothing is placed automatically by default")
	var before := Worksites.instances.size()
	Residents.debug_add("barry")
	_expect(Worksites.instances.size() == before, "a farmer moving in gets NO plot placed for them")
	_expect(Worksites.owed("barry") == ["farm_plot"], "the farmer owes a farm plot")
	_expect(Worksites.owed_all().size() == 1, "one object is owed on the island")
	_expect(Worksites.spares().is_empty(), "no spares")
	_expect(Worksites.no_space_note("barry") == "", "there is room, no note")


func _place_with_ghost() -> void:
	var pl := _t.placement
	_expect(pl.start_worksite("farm_plot", "barry"), "the ghost starts for a work object")
	_expect(pl.is_worksite and pl.active, "placement is in work-object mode")
	_expect(pl.validity()["ok"], "the suggested spot is valid (the ghost starts where Auto place would)")
	var shore := Vector2i(-5, -5)
	_expect(not pl.validity(shore, 0, true)["ok"], "a spot off the island is refused")
	pl.confirm()
	_expect(not pl.active, "confirming ends the placement")
	var ws := Worksites.for_owner("barry")
	_expect(ws != null, "the placed plot belongs to the farmer")
	_expect(Worksites.owed("barry").is_empty(), "nothing is owed any more")
	_expect(_t.map.occ.occupant_type(ws.cells[0]) == Occupancy.Occ.WORKSITE, "occupancy updated")
	# Cancelling places nothing and costs nothing.
	Residents.debug_add("debby")
	var n := Worksites.instances.size()
	_t.placement.start_worksite("farm_plot", "debby")
	_t.placement.cancel()
	_expect(Worksites.instances.size() == n and Worksites.owed("debby").size() == 1, "cancel leaves it owed")


func _auto_place() -> void:
	var failed := Worksites.auto_place_for("debby")
	_expect(failed == 0 and Worksites.for_owner("debby") != null, "Auto place puts the second plot down")
	var a := Worksites.for_owner("barry")
	var b := Worksites.for_owner("debby")
	var touching := false
	for ca in a.cells:
		for cb in b.cells:
			var d: Vector2i = (ca - cb).abs()
			if d.x + d.y == 1:
				touching = true
	_expect(touching, "Auto place clusters it beside the first")
	_expect(Worksites.owed_all().is_empty(), "nothing is owed")


func _bubble() -> void:
	Residents.debug_add("bill")  # a beekeeper, no hive yet
	var bill := _person("bill")
	var n := _t.bubbles.active_count()
	bill._start_worksite_cycle()
	_expect(_t.bubbles.active_count() == n + 1, "a resident without their object shows a bubble")
	_expect(bill._activity != "job" or bill._status != "Tending the hive", "and does something else")
	var shown := _t.bubbles.active_count()
	bill._start_worksite_cycle()
	_expect(_t.bubbles.active_count() == shown, "the bubble is rate limited")
	_expect(_t.bubbles.get_child_count() <= Tuning.BUBBLE_CAP + 1, "the pool stays within its cap")
	Worksites.auto_place_for("bill")


func _leave_and_take_over() -> void:
	var hive := Worksites.for_owner("bill")
	var tile := hive.tile
	Residents.release(_person("bill"))
	_expect(Worksites.for_owner("bill") == null, "the leaving beekeeper no longer owns the hive")
	_expect(Worksites.instances.has(hive) and hive.tile == tile, "the hive stays on the island")
	_expect(Worksites.spares().size() == 1, "it is a spare")
	Residents.debug_add("bill")
	_expect(Worksites.for_owner("bill") == hive, "a new beekeeper takes over the spare hive")
	_expect(Worksites.owed("bill").is_empty() and Worksites.spares().is_empty(), "nothing owed, no spares")


func _save_round_trip() -> void:
	var n := Worksites.instances.size()
	var st := _t.get_state()
	var rs := Residents.get_state()
	_t.set_state(st)
	Residents.set_state(rs)
	_expect(Worksites.instances.size() == n, "the objects survive a save and load (%d vs %d)" % [Worksites.instances.size(), n])
	_expect(Worksites.for_owner("barry") != null and Worksites.for_owner("debby") != null and Worksites.for_owner("bill") != null, "owners survive")
	_expect(Worksites.owed_all().is_empty(), "nothing owed after loading")
