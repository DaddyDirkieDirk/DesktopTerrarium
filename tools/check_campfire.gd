extends Node
## Checks the campfire and the cook: a blocking 1x1 object with a stand tile, the IDLE / COOKING switch (event driven, also when the
## cook is called away), the yield, the light-source hook, the save round trip and a whole cycle with a real cook.
## Uses a test save path, never your save. Run: godot --path . res://tools/check_campfire.tscn

const TEST_SAVE := "user://check_campfire_save.json"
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
	for seed_value in [4242, 7, 123]:
		t.new_island(seed_value)
		_check(t)
	await _cycle(t)
	print("check_campfire: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _check(t: Terrarium) -> void:
	Residents.debug_add("julien")
	var ws := Worksites.for_owner("julien")
	_expect(ws != null, "julien got a campfire")
	if ws == null:
		return
	var m := t.map
	_expect(ws.cells.size() == 1 and ws.behaviour() == "campfire" and ws.layer() == "object", "one tile, campfire behaviour, object layer")
	_expect(m.blocked.has(ws.cells[0]) and not m.is_walkable(ws.cells[0]), "the campfire blocks walkers")
	_expect(m.occ.has_tag(ws.stand, Occupancy.Tag.STAND) and not ws.cells.has(ws.stand) and m.is_walkable(ws.stand), "a walkable stand tile beside it")
	var d := (ws.stand - ws.cells[0]).abs()
	_expect(d.x + d.y == 1, "the stand tile touches the fire")
	_expect(not ws.is_cooking() and not ws.is_ready(), "starts IDLE")
	var task := ws.next_task()
	_expect(str(task.get("id", "")) == "cook" and str(task.get("prop", "")) == "pan", "a cook task with the pan")
	_expect(float(task["duration"]) >= 14.0 and float(task["duration"]) <= 20.0, "cycle time from the data")
	ws.begin_task(task)
	_expect(ws.is_cooking(), "begin_task: COOKING")
	var l := ws.light_source()
	_expect(not l.is_empty() and bool(l["on"]) and float(l["radius"]) > 0.0, "light source on while cooking")
	_expect(Worksites.light_sources().size() == 1, "light_sources lists it")
	ws.cancel_task()
	_expect(not ws.is_cooking() and not bool(ws.light_source()["on"]), "cancel_task: back to IDLE, light off, no yield")
	ws.begin_task(task)
	_expect(ws.apply_task(task) == 3 and not ws.is_cooking(), "finishing yields 3 and goes IDLE")
	ws.advance(100000.0)
	_expect(not ws.is_cooking(), "time passing does not change the state")
	ws.begin_task(task)
	Worksites.set_state(Worksites.get_state())
	_expect(not Worksites.for_owner("julien").is_cooking(), "a loaded campfire is IDLE (derived)")
	Residents.debug_clear()
	_expect(Worksites.count_of("campfire") == 1 and m.blocked.has(ws.cells[0]), "moving out leaves the campfire standing (a spare)")
	Worksites.remove_all_of("campfire")
	_expect(not m.blocked.has(ws.cells[0]), "removing the campfire frees the tile")


## A real cook walks to the stand tile, the fire lights for the cycle, then goes out and the units are carried.
func _cycle(t: Terrarium) -> void:
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(12.0)
	TimeSystem.speed_index = 2
	t.new_island(4242)
	Residents.debug_add("julien")
	var p: Person = Residents.people()[-1]
	var ws := Worksites.for_owner("julien")
	var saw_cooking := false
	var done := false
	var waited := 0.0
	while waited < 60.0 and not done:
		await get_tree().process_frame
		waited += get_process_delta_time()
		if ws.is_cooking():
			saw_cooking = true
			_expect(p.cell == ws.stand or p.cell.distance_to(ws.stand) < 2.0, "the cook is at the stand tile while it cooks")
		elif saw_cooking:
			done = true
	_expect(saw_cooking and done, "the fire lit and went out around a cook cycle")
	_expect(p.carry > 0 or Economy.stock > 0, "the cook carries or delivered what was cooked")
	# Called away mid-cycle: the fire goes out.
	var again := false
	waited = 0.0
	while waited < 60.0 and not again:
		await get_tree().process_frame
		waited += get_process_delta_time()
		again = ws.is_cooking()
	if again:
		Residents.debug_bed(p)
		_expect(not ws.is_cooking(), "forcing bedtime mid-cycle puts the fire out")
	TimeSystem.frozen = false
