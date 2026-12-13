extends Node
## Removing a coop takes its chickens with it; Undo and placing a coop again never leave more chickens than the coop's def lists.
## Never touches your save. Run: godot --headless --path . res://tools/check_coop_remove.tscn

const TEST_SAVE := "user://check_coop_remove_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Visits.enabled = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(12.0)
	var want := int(Worksites.defs["coop"].get("animals", {}).get("chicken", 0))
	var ws := Worksites.place("coop", "")
	_expect(ws != null and Animals.count_at(ws) == want, "a new coop has %d chickens (has %d)" % [want, Animals.count_at(ws) if ws != null else -1])
	var total := Animals.animals.size()
	t.edit.start("remove")
	var e: Dictionary = t.edit._entry_at(ws.cells[0])
	t.edit._remove(e)
	await get_tree().process_frame
	_expect(Animals.animals.size() == total - want, "removing the coop removes its chickens (left: %d)" % Animals.animals.size())
	_expect(t.edit.undo(), "undo works")
	_expect(Animals.animals.size() == total, "undo brings back the same number, not more (%d)" % Animals.animals.size())
	for i in 3:
		var w2: Worksite = null
		for x in Worksites.instances:
			if x.id == "coop":
				w2 = x
		t.edit._remove(t.edit._entry_at(w2.cells[0]))
		t.edit.undo()
	_expect(Animals.animals.size() == total, "remove and undo over and over never adds chickens (%d)" % Animals.animals.size())
	# Removed for good, placed again as a new coop: the new coop's chickens only
	var w3: Worksite = null
	for x in Worksites.instances:
		if x.id == "coop":
			w3 = x
	t.edit._remove(t.edit._entry_at(w3.cells[0]))
	_expect(Animals.animals.size() == total - want, "removed again: no chickens left from it")
	var w4 := Worksites.place("coop", "")
	_expect(w4 != null and Animals.animals.size() == total, "a new coop gets exactly its own chickens (%d)" % Animals.animals.size())
	# A coop with an owner: remove, place a replacement, then Undo. The undo must refuse (a second coop would be a free copy with its own chickens).
	Residents.debug_add("garry")
	await get_tree().process_frame
	var own: Worksite = null
	for x in Worksites.instances:
		if x.id == "coop" and x.owner == "garry":
			own = x
	if own == null:
		own = Worksites.place("coop", "garry")
	_expect(own != null, "garry has a coop")
	t.edit._refresh()
	var before := Animals.animals.size()
	if own != null:
		before -= Animals.count_at(own)
		t.edit._remove(t.edit._entry_at(own.cells[0]))
		var old_cells: Array = own.cells.duplicate()
		var repl: Worksite = null
		for y in range(Tuning.GRID):
			for x in range(Tuning.GRID):
				var r: Dictionary = t.map.can_place(Worksites.place_def("coop"), Vector2i(x, y), 0)
				if repl == null and bool(r["ok"]) and not old_cells.has(Vector2i(x, y)) and not (r["cells"] as Array).any(func(c: Vector2i) -> bool: return old_cells.has(c)):
					repl = t.place_worksite("coop", "garry", Vector2i(x, y), 0, r)
		_expect(repl != null, "a replacement coop is placed")
		_expect(not t.edit.undo(), "undo refuses once he has a replacement")
		_expect(Animals.animals.size() == before + want, "no extra chickens (%d, expected %d)" % [Animals.animals.size(), before + want])
	print("check_coop_remove: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit()
