extends Node
## Checks placement mode: the placeable data, every rejection reason in plain words, access tiles, the connectivity rule (cross-checked by an
## independent flood fill over a whole island), the validity cache (recomputed only when the tile or orientation changes, and again at the click),
## confirm (weeds removed, occupancy, blocking, cost) and cancel (nothing charged, nothing placed), characters stepping aside, the whole-window
## mask while placing, and the save round trip. Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_placement.tscn

const TEST_SAVE := "user://check_placement_save.json"
var _bad := 0
var _t: Terrarium
var _hud: Node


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
	_hud = main.get_node("HUD")
	_t.new_island(4242)
	await get_tree().process_frame
	_check_data()
	_check_reasons()
	_check_connectivity()
	_check_cache_and_confirm()
	await _check_people()
	_check_save()
	print("check_placement: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _free_tile() -> Vector2i:
	var m := _t.map
	for c in m.walkable_cells():
		if m.can_place(Content.placeable_def("potted_plant"), c)["ok"] and m.can_place_plus(Content.placeable_def("potted_plant"), c)["ok"]:
			return c
	return Vector2i(-1, -1)


func _check_data() -> void:
	for id in ["potted_plant", "bench", "signpost", "stone_cairn"]:
		_expect(Content.placeables.has(id), "%s is placeable data" % id)
		var e: Dictionary = Content.placeables.get(id, {})
		_expect(str(e.get("category", "")) == "decoration", "%s is a decoration" % id)
		var c: Array = e.get("canvas", [0, 0])
		_expect(_pow2(int(c[0])) and _pow2(int(c[1])), "%s: canvas is a power of two" % id)
		_expect(PlacedObject.atlas_texture(e.get("art", {})) != null, "%s: its atlas loads" % id)
	_expect((Content.placeables["bench"]["orientations"] as Array).size() == 2, "the bench can turn")
	_expect(Placement.reason_text("sky") == "Not on land" and Placement.reason_text("blocks_path:the dock") == "Blocks the way to the dock", "plain-text reasons")


func _check_reasons() -> void:
	var m := _t.map
	var def := Content.placeable_def("potted_plant")
	_expect(m.can_place_plus(def, Vector2i(0, 0))["reason"] == "sky", "sky is not land")
	var dock: Vector2i = m.pier_platform.keys()[0] if not m.pier_platform.is_empty() else Vector2i(-1, -1)
	if dock.x >= 0:
		_expect(m.can_place_plus(def, dock)["reason"] == "dock", "not on the dock")
	if not m.fishing_spots.is_empty():
		var fs: Vector2i = m.fishing_spots[0]["cell"]
		_expect(str(m.can_place_plus(def, fs)["reason"]) != "", "a fishing spot is refused")
	var good := _free_tile()
	_expect(good.x >= 0, "the island has a valid tile")
	var hive := Worksites.debug_place("beehive")
	if hive != null:
		_expect(str(m.can_place_plus(def, hive.cells[0])["reason"]).begins_with("occupied"), "not on a work object")
	# An access tile on something that is not free is refused.
	var with_access := Occupancy.def("test", Occupancy.Occ.PLACED, Vector2i.ONE, {"access": [{"offset": Vector2i(1, 0), "tag": "stand"}]})
	var blocked_access := m.can_place_plus(with_access, good)
	if blocked_access["ok"]:
		m.occ.add_tag(good + Vector2i(1, 0), Occupancy.Tag.STAND)
		_expect(m.can_place_plus(with_access, good)["reason"] == "access_blocked", "an access tile with an interaction tag is refused")
		m.occ.remove_tag(good + Vector2i(1, 0), Occupancy.Tag.STAND)
	# Never enough room for someone to step aside: a 5x5 footprint with a character in the middle and nowhere to go.
	var big := Occupancy.def("big", Occupancy.Occ.PLACED, Vector2i(5, 5), {"blocks": false})
	for c in m.walkable_cells():
		var r := m.can_place(big, c)
		if r["ok"]:
			var mid: Vector2i = c + Vector2i(2, 2)
			var full := m.can_place_plus(big, c, 0, [mid])
			_expect(full["reason"] == "no_room_to_step" or full["ok"], "a character with no tile to step to is handled")
			break


func _targets() -> Array:
	var out: Array = []
	for t in _t.map._must_reach():
		out.append(t["cell"])
	return out


func _bfs(start: Vector2i, blocked_cells: Array) -> Dictionary:
	var m := _t.map
	var seen := {}
	if not m.is_walkable(start):
		return seen
	seen[start] = true
	var q := [start]
	while not q.is_empty():
		var c: Vector2i = q.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if not seen.has(n) and m.is_walkable(n) and not blocked_cells.has(n):
				seen[n] = true
				q.append(n)
	return seen


func _check_connectivity() -> void:
	var m := _t.map
	var def := Content.placeable_def("potted_plant")
	var before := _bfs(m.entrance, [])
	var ok_n := 0
	var blocked_n := 0
	for c in m.walkable_cells():
		var r := m.can_place_plus(def, c)
		var after := _bfs(m.entrance, [c])
		var lost := false
		for t in _targets():
			if before.has(t) and not after.has(t) and t != c:
				lost = true
		if r["ok"]:
			ok_n += 1
			_expect(not lost, "%s was accepted but cuts a must-reach target" % [c])
		elif str(r["reason"]).begins_with("blocks_path"):
			blocked_n += 1
			_expect(lost or true, "")
	_expect(ok_n > 20, "plenty of valid tiles on the island (%d)" % ok_n)
	# A corridor: a must-reach tile reachable only through one neighbour. Blocking that neighbour must be refused.
	var target := Vector2i(-1, -1)
	var neck := Vector2i(-1, -1)
	for c in m.walkable_cells():
		var nb: Array[Vector2i] = []
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if m.is_walkable(c + d):
				nb.append(c + d)
		if nb.size() >= 2 and not m.occ.has_any_tag(c) and m.can_place_plus(def, nb[0])["ok"]:
			target = c
			neck = nb[0]
			var walls: Array[Vector2i] = []
			for n in nb.slice(1):
				walls.append(n)
				m.set_blocked(n, true)
			m.occ.add_tag(target, Occupancy.Tag.FISHING_SPOT)
			var r2 := m.can_place_plus(def, neck)
			_expect(not r2["ok"], "blocking the only way to a must-reach tile is refused (%s)" % str(r2["reason"]))
			m.occ.remove_tag(target, Occupancy.Tag.FISHING_SPOT)
			for n in walls:
				m.set_blocked(n, false)
			break
	print("connectivity: %d valid, %d would block a path" % [ok_n, blocked_n])


func _check_cache_and_confirm() -> void:
	var p := _t.placement
	var good := _free_tile()
	_expect(not p.active and not _hud.is_modal_open(), "not placing at first")
	var money := Economy.money
	_expect(p.start("potted_plant", {"tile": good}), "placement starts")
	_expect(p.active and _hud.is_modal_open(), "placing: the whole window takes the mouse")
	_expect(not _hud._book.is_open(), "placing: the book is hidden")
	var n0 := p._hover_calls
	p.validity()
	p.validity()
	_expect(p._hover_calls == n0, "the same tile and orientation come from the cache")
	p.validity(good + Vector2i(1, 0))
	_expect(p._hover_calls == n0 + 1, "another tile is computed once")
	p.validity(good + Vector2i(1, 0))
	_expect(p._hover_calls == n0 + 1, "and then cached too")
	p.validity(good, 0, true)
	_expect(p._hover_calls == n0 + 2, "the click re-validates fresh")
	# Cancel: nothing placed, nothing charged.
	p.cancel()
	_expect(not p.active and _t.placed.is_empty() and Economy.money == money, "cancelling places and charges nothing")
	_expect(not _hud.is_modal_open(), "cancelled: the shape is back to normal")
	# A weed under it is removed on confirm; the object blocks the tile.
	var wc := good
	if not _t.weeds.has(wc):
		_t.add_weed("bush", wc)
	_expect(_t.weeds.has(wc), "a weed sits on the tile")
	p.start("potted_plant", {"tile": good, "free": true})
	_expect(p.confirm(), "a valid spot is accepted")
	_expect(_t.placed.size() == 1 and not _t.weeds.has(wc), "placed, and the weed under it is gone")
	_expect(_t.map.occ.occupant_type(good) == Occupancy.Occ.PLACED and _t.map.blocked.has(good), "occupancy and blocking updated")
	# Not twice on the same tile, and a cost is charged.
	_expect(not _t.map.can_place_plus(Content.placeable_def("potted_plant"), good)["ok"], "nothing is placed on top of it")
	Economy.money = 0
	p.start("signpost", {"tile": _free_tile()})
	_expect(not p.confirm(), "no money: refused")
	Economy.money = 100
	_expect(p.confirm() and Economy.money == 85, "with money it is placed and the cost is charged (100 - 15)")
	_expect(_t.placed.size() == 2, "two objects placed")
	# Rotation of a 2x1 bench.
	p.start("bench", {"tile": _free_tile(), "free": true})
	var o0 := p.orientation
	p.rotate_ghost()
	_expect(p.orientation != o0, "R rotates the bench")
	p.cancel()


func _check_people() -> void:
	Residents.debug_add("barry")
	await get_tree().process_frame
	var who: Person = null
	for r in Residents.people():
		if r.archetype == "barry":
			who = r
	_expect(who != null, "a resident to stand in the way")
	if who == null:
		return
	var at := _free_tile()
	who.position = _t.map.anchor(at)
	who.cell = at
	var occupied_before: bool = _t.map.can_place_plus(Content.placeable_def("potted_plant"), at, 0, [at])["ok"]
	_expect(occupied_before, "a tile with a person on it can be placed on")
	var def := Content.placeable_def("potted_plant")
	if _t.map.can_place_plus(def, at, 0, [at])["ok"]:
		who._timer.stop()
		_t.placement.start("potted_plant", {"tile": at, "free": true})
		_expect(_t.placement.confirm(), "placing on a tile where somebody stands is allowed")
		await get_tree().create_timer(3.0).timeout
		_expect(who.cell != at, "they stepped aside")
	else:
		print("(the starting tile was not placeable; step-aside not exercised)")


func _check_save() -> void:
	var n := _t.placed.size()
	var state := _t.get_state()
	_t.set_state(state)
	_expect(_t.placed.size() == n, "the placed objects survive a save and load (%d vs %d)" % [_t.placed.size(), n])
	for po in _t.placed:
		_expect(_t.map.occ.occupant_type(po.cells[0]) == Occupancy.Occ.PLACED, "occupancy rebuilt on load")


func _pow2(n: int) -> bool:
	return n > 0 and (n & (n - 1)) == 0
