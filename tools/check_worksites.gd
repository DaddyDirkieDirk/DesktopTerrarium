extends Node
## Checks the worksite system on a real island: placement rules, clustering, the remembered spot, the farm steps and
## harvest, closed-form growth, no-space handling and the save round trip. Uses a test save path, never your save.
## Run: godot --path . res://tools/check_worksites.tscn

const TEST_SAVE := "user://check_worksites_save.json"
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
	print("check_worksites: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _adjacent(a: Worksite, b: Worksite) -> bool:
	for x in a.cells:
		for y in b.cells:
			var d := (x - y).abs()
			if d.x + d.y == 1:
				return true
	return false


func _check(t: Terrarium) -> void:
	var m := t.map
	# A farmer moving in gets a plot: 2 tiles, legal, walkable, with a tagged stand tile and no weeds under it.
	Residents.debug_add("barry")
	var a := Worksites.for_owner("barry")
	_expect(a != null, "barry got a farm plot")
	if a == null:
		return
	_expect(a.cells.size() == 2, "the plot is two tiles")
	_expect(a.orientation == 0 or a.orientation == 1, "orientation 0 or 1")
	for c in a.cells:
		_expect(m.occ.occupant_type(c) == Occupancy.Occ.WORKSITE, "plot tile is a worksite occupant")
		_expect(not t.weeds.has(c), "no weed under the plot")
		_expect(m.is_walkable(c), "the plot is walkable")
	_expect(m.occ.has_tag(a.stand, Occupancy.Tag.STAND) and not a.cells.has(a.stand), "stand tile tagged, outside the plot")
	# The second farmer's plot clusters beside the first.
	Residents.debug_add("debby")
	var b := Worksites.for_owner("debby")
	_expect(b != null and _adjacent(a, b), "second plot shares an edge with the first")
	# Moving out leaves the plot standing, unowned (a spare); the next farmer takes it over.
	var gone_tile := b.tile if b != null else Vector2i.ZERO
	var gone_o := b.orientation if b != null else 0
	var debby: Person = null
	for p in Residents.people():
		if p.archetype == "debby":
			debby = p
	Residents.release(debby)
	_expect(Worksites.for_owner("debby") == null, "debby no longer owns the plot")
	_expect(Worksites.spares().size() == 1 and m.occ.occupant_type(gone_tile) == Occupancy.Occ.WORKSITE, "the plot stays as a spare")
	Residents.debug_add("ronald")
	var c := Worksites.for_owner("ronald")
	_expect(c != null and c.tile == gone_tile and c.orientation == gone_o, "the replacement takes over the spare plot")
	_expect(Worksites.spares().is_empty(), "no spare left")
	# The farm steps: till, plant, water, wait (nothing), then harvest after the crops ripen.
	var order := []
	for i in 6:
		var task := a.next_task()
		if task.is_empty():
			break
		order.append(task["id"])
		a.apply_task(task)
	_expect(order == ["till", "plant", "water"], "farm steps in order, got %s" % str(order))
	_expect(a.next_task().is_empty(), "nothing to do while the crops grow")
	a.advance(1.0)
	_expect(float(a.crops[0]["g"]) > 0.0, "crops grow")
	a.advance(5000.0)  # one closed-form call is enough to ripen everything
	var h := a.next_task()
	_expect(h.get("id", "") == "harvest", "ripe crops are harvested")
	_expect(a.apply_task(h) == 4, "harvest gives 2 per tile, 4 for the plot")
	_expect(a.next_task()["id"] == "till", "the next round starts with tilling")
	# Growth is slower without water, and watering lasts a limited time.
	var d := Worksite.new()
	d.def = a.def
	d.cells = a.cells
	d.blank_crops()
	d.crops[0] = {"s": Worksite.PLANTED, "g": 0.0, "w": 0.0}
	d.crops[1] = {"s": Worksite.PLANTED, "g": 0.0, "w": 1.0}
	d.advance(20.0)
	_expect(float(d.crops[1]["g"]) > float(d.crops[0]["g"]) * 3.0, "watered crops grow faster than dry ones")
	# Save round trip.
	a.crops[0] = {"s": Worksite.PLANTED, "g": 1.5, "w": 0.4}
	var state := Worksites.get_state()
	Worksites.set_state(state)
	var a2 := Worksites.for_owner("barry")
	_expect(a2 != null and a2.tile == a.tile and a2.orientation == a.orientation, "plot restored")
	_expect(a2 != null and absf(float(a2.crops[0]["g"]) - 1.5) < 0.001, "crop growth restored")
	# Beehive: an object-layer collect site: fills over time, is ready, yields on tending, then starts over.
	var hv := Worksites.place("beehive", "bill")
	_expect(hv != null, "a beehive is placed")
	if hv != null:
		_expect(hv.layer() == "object" and not hv.is_ready(), "hive: object layer, not ready at first")
		_expect(hv.next_task().is_empty(), "hive: nothing to tend while it fills")
		hv.advance(1000.0)
		_expect(hv.is_ready(), "hive ready after the fill time")
		var ht := hv.next_task()
		_expect(not ht.is_empty() and str(ht.get("prop", "")) == "smoker", "hive task uses the smoker prop")
		_expect(hv.apply_task(ht) == 3 and not hv.is_ready(), "tending yields 3 and resets")
		var hs := Worksites.get_state()
		Worksites.set_state(hs)
		_expect(Worksites.for_owner("bill") != null, "hive restored")
		Worksites.release_owner("bill")
		_expect(Worksites.for_owner("bill") == null and Worksites.count_of("beehive", "") == 1, "hive left standing, unowned")
	# No room: place until the island is full. No crash, nothing overlaps, every plot is legal.
	var n := 0
	while Worksites.place("farm_plot", "extra%d" % n) != null and n < 200:
		n += 1
	_expect(n < 200, "the island fills up (%d plots)" % n)
	var seen := {}
	for ws in Worksites.instances:
		for cell in ws.cells:
			_expect(not seen.has(cell), "no two plots share a tile")
			seen[cell] = true
		_expect(m.occ.has_tag(ws.stand, Occupancy.Tag.STAND), "every stand tile is tagged")
	_expect(Worksites.place("farm_plot", "one_more") == null, "no valid position: nothing is placed")
	_expect(Worksites.no_space_note("barry") == "" or Worksites.count_of("farm_plot", "barry") > 0, "no note for someone who has a plot")
	Worksites.reset_scene()
