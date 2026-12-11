extends Node
## Checks the mushroom log: placement like the farm plot (2 tiles, either orientation, clustering), growth through the stages
## (also in one closed-form call, as after time away), picking only grown tiles and restarting them, the save round trip and
## the grower's cycle. Uses a test save path, never your save. Run: godot --path . res://tools/check_mushrooms.tscn

const TEST_SAVE := "user://check_mushrooms_save.json"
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
	print("check_mushrooms: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _check(t: Terrarium) -> void:
	Residents.debug_add("blackcat")
	var ws := Worksites.for_owner("blackcat")
	_expect(ws != null, "blackcat got a mushroom log")
	if ws == null:
		return
	_expect(ws.cells.size() == 2 and (ws.orientation == 0 or ws.orientation == 1), "the log is two tiles, either orientation")
	_expect(ws.layer() == "object" and ws.behaviour() == "mushrooms", "object layer, mushrooms behaviour")
	_expect(t.map.occ.has_tag(ws.stand, Occupancy.Tag.STAND) and not ws.cells.has(ws.stand), "stand tile tagged, outside the log")
	for c in ws.cells:
		_expect(t.map.is_walkable(c), "the log is walkable like the farm plot")
	_expect(ws.next_task().is_empty() and not ws.is_ready(), "nothing to pick at first")
	_expect(is_equal_approx(float(ws.crops[0]["g"]), 0.0), "starts at the first stage")
	# Growth: 25 s to stage 1, then 30 s, then 35 s.
	ws.advance(10.0)
	_expect(is_equal_approx(float(ws.crops[0]["g"]), 10.0 / 25.0), "partway through the first step")
	ws.advance(15.0 + 30.0)
	_expect(is_equal_approx(float(ws.crops[0]["g"]), 2.0), "stage 2 after 25 + 30 s")
	_expect(not ws.is_ready(), "not grown yet at stage 2")
	ws.advance(1000.0)
	_expect(is_equal_approx(float(ws.crops[0]["g"]), 3.0) and ws.is_ready(), "grown after a long time (capped, one call)")
	# One bulk call equals many small ones.
	var a := Worksites.debug_place("mushroom_log")
	if a != null:
		var b := Worksites.debug_place("mushroom_log")
		a.advance(50.0)
		if b != null:
			for i in 50:
				b.advance(1.0)
			_expect(is_equal_approx(float(a.crops[0]["g"]), float(b.crops[0]["g"])), "one bulk call equals fifty small steps")
		_expect(is_equal_approx(float(a.crops[0]["g"]), 1.0 + 25.0 / 30.0), "25 s into the second step")
		Worksites.debug_remove_all()
	# Picking: only grown tiles, then back to the first stage.
	ws.crops[1]["g"] = 1.0
	var task := ws.next_task()
	_expect(str(task.get("id", "")) == "collect" and str(task.get("prop", "")) == "basket", "a grown tile makes a collect task with the basket")
	var units := ws.apply_task(task)
	_expect(units == 2, "one grown tile gives yield_per_tile (2), got %d" % units)
	_expect(is_equal_approx(float(ws.crops[0]["g"]), 0.0) and is_equal_approx(float(ws.crops[1]["g"]), 1.0), "picked tile restarts, the other keeps growing")
	ws.crops[0]["g"] = 3.0
	ws.crops[1]["g"] = 3.0
	_expect(ws.apply_task(ws.next_task()) == 4, "both tiles grown: 4 units")
	ws.debug_set_stage(2)
	_expect(is_equal_approx(float(ws.crops[1]["g"]), 2.0), "debug stage set")
	# Save round trip.
	ws.crops[0]["g"] = 1.5
	ws.crops[1]["g"] = 2.25
	var saved := Worksites.get_state()
	Worksites.set_state(saved)
	var w2 := Worksites.for_owner("blackcat")
	_expect(w2 != null and is_equal_approx(float(w2.crops[0]["g"]), 1.5) and is_equal_approx(float(w2.crops[1]["g"]), 2.25), "growth restored from a save")
	Residents.debug_clear()


## The grower walks to the log, picks the grown mushrooms and carries them.
func _cycle(t: Terrarium) -> void:
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(22.0)  # a night owl is up
	TimeSystem.speed_index = 2
	t.new_island(4242)
	Residents.debug_add("blackcat")
	var p: Person = Residents.people()[-1]
	var ws := Worksites.for_owner("blackcat")
	ws.debug_set_stage(3)
	var got := 0.0
	var waited := 0.0
	while waited < 40.0 and p.carry == 0 and Economy.stock == 0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_expect(p.carry > 0 or Economy.stock > 0, "the grower picked mushrooms and carries or delivered them")
	_expect(is_equal_approx(float(ws.crops[0]["g"]), 0.0) or float(ws.crops[0]["g"]) < 3.0, "the picked tiles started again")
	TimeSystem.frozen = false
