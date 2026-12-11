extends Node
## Checks the egg collector, the coop and the chickens: a blocking 2x2 object, chickens that spawn (and respect the limit), walk only
## on land and never stop on tagged tiles, hens that go in at night, eggs laid at dawn (capped), the collector's room limit, the
## coop's look, the save round trip and the offline rate.
## Uses a test save path, never your save. Run: godot --path . res://tools/check_coop.tscn

const TEST_SAVE := "user://check_coop_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Visits.enabled = false
	Worksites.auto_place_on_move_in = true  # these checks cover the worksite logic: residents get their objects placed on arrival
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(12.0)
	for seed_value in [4242, 7, 123]:
		t.new_island(seed_value)
		_check(t)
	await _walk(t)
	print("check_coop: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _check(t: Terrarium) -> void:
	Residents.debug_add("bird")
	var ws := Worksites.for_owner("bird")
	_expect(ws != null, "bird got a coop")
	if ws == null:
		return
	var m := t.map
	_expect(ws.cells.size() == 4 and ws.behaviour() == "coop" and ws.layer() == "object", "2x2, coop behaviour, object layer")
	for c in ws.cells:
		_expect(m.blocked.has(c), "the coop blocks %s" % c)
	_expect(m.occ.has_tag(ws.stand, Occupancy.Tag.STAND) and not ws.cells.has(ws.stand) and m.is_walkable(ws.stand), "a walkable stand tile")
	_expect(Animals.count_at(ws) == 3, "3 chickens spawned")
	_expect(Animals.spawn(ws, "chicken") != null and Animals.spawn(ws, "chicken") != null, "can add up to the limit")
	for i in 20:
		Animals.spawn(ws, "chicken")
	_expect(Animals.count_at(ws) == Tuning.ANIMALS_MAX_PER_HOME, "limited to ANIMALS_MAX_PER_HOME (%d)" % Tuning.ANIMALS_MAX_PER_HOME)
	while Animals.count_at(ws) > 3:
		Animals.debug_remove()
	_expect(Animals.count_at(ws) == 3, "removing chickens works")
	# Eggs: laid per chicken, capped, none before.
	_expect(ws.eggs() == 0 and ws.next_task().is_empty(), "no eggs, no task")
	ws.lay_eggs(3)
	_expect(ws.eggs() == 6, "3 chickens x 2 eggs = 6")
	ws.lay_eggs(8)
	_expect(ws.eggs() == ws.max_eggs(), "never more than max_eggs")
	var task := ws.next_task()
	_expect(str(task.get("id", "")) == "collect" and str(task.get("prop", "")) == "basket", "a collect task with the basket")
	_expect(ws.apply_task(task, 4) == 4 and ws.eggs() == ws.max_eggs() - 4, "takes only what fits (room 4)")
	_expect(ws.apply_task(task, 100) == ws.max_eggs() - 4 and ws.eggs() == 0, "then takes the rest")
	# Look: night when everyone is inside.
	Animals.debug_bed_all()
	_expect(ws.coop_look() == Worksite.CoopLook.NIGHT, "all inside: night look")
	Animals.debug_wake_all()
	_expect(ws.coop_look() == Worksite.CoopLook.DAY_EMPTY, "day, no eggs: DAY_EMPTY")
	ws.lay_eggs(3)
	_expect(ws.coop_look() == Worksite.CoopLook.DAY_EGGS_READY, "day with eggs: DAY_EGGS_READY")
	# Offline: one day's laying per game day, independent of the work fraction.
	var r: Resident = Residents.people()[-1]
	var per_sec := Residents.offline_rate(r)
	_expect(is_equal_approx(per_sec * Settings.day_minutes() * 60.0, float(ws.daily_units())), "offline: daily units per game day")
	# Save round trip: eggs and chickens survive.
	var before := Animals.count_at(ws)
	var eggs := ws.eggs()
	Worksites.set_state(Worksites.get_state())
	Animals.set_state(Animals.get_state())
	var ws2 := Worksites.for_owner("bird")
	_expect(ws2 != null and Animals.count_at(ws2) == before, "chickens survive a save round trip")
	_expect(ws2 != null and ws2.eggs() == eggs, "eggs survive a save round trip")
	Residents.debug_clear()
	_expect(Worksites.count_of("coop") == 1 and not Animals.animals.is_empty(), "moving out leaves the coop and its chickens standing")
	Worksites.remove_all_of("coop")
	_expect(Animals.animals.is_empty(), "removing the coop removes the chickens")
	for c in ws.cells:
		_expect(not m.blocked.has(c), "removing the coop frees the tiles")


## Chickens wander for a while: always on land, never stopped on a tagged tile / the dock / a worksite; they go in when sent to bed.
func _walk(t: Terrarium) -> void:
	TimeSystem.debug_set_hour(12.0)
	TimeSystem.speed_index = 2
	t.new_island(4242)
	Residents.debug_add("bird")
	var ws := Worksites.for_owner("bird")
	var m := t.map
	var waited := 0.0
	var moved := false
	var from := Animals.door_cell(ws)
	var to := Animals.pick_stop(from, 6)
	var cached_len := Animals.path(from, to).size()
	_expect(cached_len > 0, "a cached path exists for the regression check")
	var start := {}
	for a in Animals.animals:
		start[a] = a.position
	while waited < 25.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
		for a in Animals.animals:
			if a.inside:
				continue
			_expect(m.is_land(a.cell), "chicken on land at %s" % a.cell)
			if a.position.distance_to(start[a]) > 4.0:
				moved = true
	_expect(moved, "the chickens wander")
	_expect(Animals.path(from, to).size() == cached_len, "walking chickens never consume the cached path")
	for a in Animals.animals:
		if not a.inside and not a._moving:
			_expect(not m.occ.has_any_tag(a.cell) and m.occ.occupant_type(a.cell) != Occupancy.Occ.WORKSITE and not m.occ.has_any_ground(a.cell),
					"a standing chicken is not on a tagged tile / worksite / dock (%s)" % a.cell)
	Animals.debug_bed_all()
	waited = 0.0
	while waited < 20.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
		var all_in := true
		for a in Animals.animals:
			all_in = all_in and a.inside
		if all_in:
			break
	for a in Animals.animals:
		_expect(a.inside and not a.visible, "a chicken sent to bed is inside and hidden")
	_expect(ws.coop_look() == Worksite.CoopLook.NIGHT, "the coop shows its night look")
	Animals.debug_wake_all()
	# A real collector: with eggs waiting she walks to the coop, takes them and carries them (at most her capacity).
	ws.lay_eggs(3)
	var p: Person = Residents.people()[-1]
	var before := Economy.stock
	waited = 0.0
	while waited < 90.0 and ws.eggs() > 0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_expect(ws.eggs() == 0, "the collector took the eggs")
	waited = 0.0
	while waited < 60.0 and p.carry > 0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_expect(Economy.stock > before, "the eggs were delivered to the store")
	TimeSystem.frozen = false
