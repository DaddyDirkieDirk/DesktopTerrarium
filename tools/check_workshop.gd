extends Node
## Checks the workshop (Phase 7): no workshop -> decorations cannot be ordered; placing it brings Markus (a building resident); orders reserve their
## tiles, Markus builds them one by one and the money is spent; cancelling refunds; an order whose spot became invalid is refunded; work objects go
## through Markus too (and are not "owed" while ordered); the save round trip keeps the queue; removing the workshop refunds every order.
## Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_workshop.tscn

const TEST_SAVE := "user://check_workshop_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _until(cond: Callable, limit := 40.0) -> bool:
	var t := 0.0
	while t < limit:
		if cond.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()


## True if `c` is at least 3 tiles from every cell in `avoid` (two decorations side by side can pinch a narrow strip of land shut).
func _far_from(c: Vector2i, avoid: Array) -> bool:
	for a in avoid:
		if absi(c.x - a.x) < 3 and absi(c.y - a.y) < 3:
			return false
	return true


## A free cell where a 1x1 decoration fits, not in `avoid`.
func _free_spot(id: String, avoid: Array = []) -> Vector2i:
	var def := Content.placeable_def(id)
	for y in range(Tuning.GRID):
		for x in range(Tuning.GRID):
			var c := Vector2i(x, y)
			if _far_from(c, avoid) and _t.map.can_place_plus(def, c, 0, _t.people_cells())["ok"]:
				return c
	return IslandMap.NO_CELL


func _placed_count(id: String) -> int:
	var n := 0
	for po in _t.placed:
		if po.def_id == id:
			n += 1
	return n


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
	TimeSystem.speed_index = 2
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(12.0)
	Economy.add_money(500)
	_expect(not Workshop.exists() and not Workshop.handles("potted_plant"), "no workshop: decorations cannot be ordered")
	_expect(Workshop.state() == "none", "no workshop: state none")
	await _build()
	print("build done")
	await _orders()
	print("orders done")
	await _leisure_interrupted()
	print("leisure done")
	await _cancel_and_invalid()
	print("cancel done")
	await _worksite_order()
	print("worksite done")
	await _edit()
	print("edit done")
	_save_round_trip()
	_removal()
	print("check_workshop: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _build() -> void:
	var def := Content.placeable_def("workshop")
	var made := false
	for y in range(Tuning.GRID):
		for x in range(Tuning.GRID):
			if not made and _t.map.can_place_plus(def, Vector2i(x, y), 0, _t.people_cells())["ok"]:
				_t.place_object("workshop", Vector2i(x, y), 0)
				made = true
	_expect(made and Workshop.exists(), "the workshop fits and is placed")
	_expect(Workshop.keeper != null and Residents.is_building_resident(Workshop.keeper.archetype), "Markus is a building resident")
	_expect(not Residents.can_leave(Workshop.keeper), "Markus cannot be asked to leave")
	_expect(Workshop.handles("potted_plant") and not Workshop.handles("market_stall"), "only decorations are ordered")
	_expect(Workshop.post_cell() != IslandMap.NO_CELL, "the workshop has a post tile")
	_expect(await _until(func() -> bool: return Workshop.at_post), "Markus walks to his post")


func _orders() -> void:
	var money := Economy.money
	var a := _free_spot("potted_plant")
	var cost := int(Content.placeables["potted_plant"]["cost"])
	Economy.spend(cost)
	Workshop.queue_place("potted_plant", a, 0, cost)
	_expect(_t.map.occ.occupant_type(a) == Occupancy.Occ.PENDING, "the ordered tile is reserved")
	var again := _t.map.can_place_plus(Content.placeable_def("potted_plant"), a, 0, [])
	_expect(not again["ok"], "nothing else can be placed on a reserved tile")
	var b := _free_spot("signpost", [a])
	Economy.spend(int(Content.placeables["signpost"]["cost"]))
	Workshop.queue_place("signpost", b, 0, int(Content.placeables["signpost"]["cost"]))
	_expect(Workshop.jobs.size() == 2, "two orders waiting")
	_expect(await _until(func() -> bool: return Workshop.on_trip), "Markus heads out")
	_expect(await _until(func() -> bool: return _placed_count("potted_plant") == 1), "the first order is built")
	_expect(_placed_count("signpost") == 0 or Workshop.jobs.is_empty(), "one spot at a time")
	_expect(await _until(func() -> bool: return _placed_count("signpost") == 1), "the second order is built")
	_expect(_t.map.occ.occupant_type(a) == Occupancy.Occ.PLACED, "the finished object occupies its tile")
	_expect(Economy.money == money - cost - int(Content.placeables["signpost"]["cost"]), "the price was paid once")
	_expect(await _until(func() -> bool: return Workshop.at_post and not Workshop.on_trip), "Markus returns to his post")
	_expect(Workshop.built_total >= 2, "built count")


func _leisure_interrupted() -> void:
	var m: Person = Workshop.keeper
	m._leave_builder_post()
	m._start_activity(m._pick_activity(), false)
	_expect(not Workshop.at_post and not Workshop.on_trip, "Markus is off wandering")
	var a := _free_spot("potted_plant")
	var cost := int(Content.placeables["potted_plant"]["cost"])
	Economy.spend(cost)
	var before := _placed_count("potted_plant")
	Workshop.queue_place("potted_plant", a, 0, cost)
	_expect(await _until(func() -> bool: return _placed_count("potted_plant") == before + 1), "an order while he wanders: he drops it and builds")
	await _until(func() -> bool: return Workshop.at_post and not Workshop.on_trip)


func _cancel_and_invalid() -> void:
	var money := Economy.money
	var c := _free_spot("stone_cairn")
	var cost := int(Content.placeables["stone_cairn"]["cost"])
	Economy.spend(cost)
	# Markus is asleep for this part so the order stays in the queue.
	Residents.debug_bed(Workshop.keeper)
	await _until(func() -> bool: return Workshop.state() == "asleep")
	var j := Workshop.queue_place("stone_cairn", c, 0, cost)
	_expect(Workshop.has_job(j), "the order is queued")
	Workshop.cancel_job(j)
	_expect(Economy.money == money, "cancelling refunds in full")
	_expect(_t.map.occ.occupant_type(c) != Occupancy.Occ.PENDING, "the reservation is released")
	Economy.spend(cost)
	var j2 := Workshop.queue_place("stone_cairn", c, 0, cost)
	_t.map.occ.clear_occupant(c)
	_t.map.occ.set_occupant(c, Occupancy.Occ.OTHER, null)  # something took the spot meanwhile
	_expect(not Workshop.finish(j2), "an order whose spot is taken is refused")
	_expect(Economy.money == money, "and refunded")
	_t.map.occ.clear_occupant(c)
	Residents.debug_wake(Workshop.keeper)
	await _until(func() -> bool: return Workshop.state() != "asleep")


func _worksite_order() -> void:
	Worksites.auto_place_on_move_in = false
	var before := Worksites.instances.size()
	Residents.debug_add("barry")
	await get_tree().process_frame
	_expect(Worksites.owed("barry").size() >= 1, "the farmer is owed a plot")
	var s := Worksites.suggest("farm_plot")
	_expect(not s.is_empty(), "there is room for a plot")
	Workshop.queue_worksite("farm_plot", "barry", s["tile"], int(s["o"]))
	_expect(Worksites.owed("barry").is_empty(), "an ordered plot is no longer owed")
	_expect(await _until(func() -> bool: return Worksites.instances.size() == before + 1), "Markus builds the plot")
	_expect(Worksites.for_owner("barry") != null, "the plot belongs to the farmer")
	await _until(func() -> bool: return Workshop.at_post and not Workshop.on_trip)


func _po(id: String) -> PlacedObject:
	for po in _t.placed:
		if po.def_id == id:
			return po
	return null


func _edit() -> void:

	var sign := _po("signpost")
	var to := _free_spot("signpost", [sign.tile])
	var money := Economy.money
	Workshop.queue_move(sign, to, 0)
	_expect(await _until(func() -> bool: return _po("signpost") != null and _po("signpost").tile == to), "Markus moves the signpost")
	_expect(_placed_count("signpost") == 1 and Economy.money == money, "a move costs nothing")
	await _until(func() -> bool: return Workshop.at_post and not Workshop.on_trip)


func _save_round_trip() -> void:
	Residents.debug_bed(Workshop.keeper)
	var c := _free_spot("bench")
	var cost := int(Content.placeables["bench"]["cost"])
	Economy.spend(cost)
	Workshop.queue_place("bench", c, 0, cost)
	var st := _t.get_state()
	var ws := Workshop.get_state()
	var rs := Residents.get_state()
	_t.set_state(st)
	Residents.set_state(rs)
	Workshop.set_state(ws)
	Workshop.after_load()
	_expect(Workshop.exists(), "the workshop survives a save and load")
	_expect(Workshop.jobs.size() == 1, "the queue survives (%d)" % Workshop.jobs.size())
	_expect(_t.map.occ.occupant_type(c) == Occupancy.Occ.PENDING, "the reservation is back")
	var keepers := 0
	for p in Residents.people():
		if Residents.is_building_resident(p.archetype):
			keepers += 1
	_expect(keepers == 1, "exactly one keeper after loading (%d)" % keepers)


func _removal() -> void:
	var money := Economy.money
	var cost := int(Content.placeables["bench"]["cost"])
	_t.remove_placed(Workshop.building)
	_expect(not Workshop.exists() and Workshop.keeper == null, "removed: no workshop and no Markus")
	_expect(Workshop.jobs.is_empty(), "removed: the queue is gone")
	_expect(Economy.money == money + cost, "removed: the pending order was refunded")
