extends Node
## Checks the occupancy layer and IslandMap.can_place on generated islands: interaction tags exist and match
## the loose fields they replaced, every rejection reason fires, and a valid placement passes.
## Run: godot --path . res://tools/check_occupancy.tscn (F6 in the editor). Touches no save file.

const SEEDS := 40
var _bad := 0


func _ready() -> void:
	for s in SEEDS:
		_check_island(s)
	print("check_occupancy: %d islands, %d failures" % [SEEDS, _bad])
	get_tree().quit(1 if _bad > 0 else 0)


func _expect(cond: bool, what: String, s: int) -> void:
	if not cond:
		_bad += 1
		print("seed %d FAILED: %s" % [s, what])


func _check_island(s: int) -> void:
	var m := IslandMap.new()
	m.setup(IslandShape.generate(s), s)
	var o := m.occ
	var T := Occupancy.Tag
	_expect(o.cells_with_tag(T.SERVING).size() == 1, "one serving tile", s)
	_expect(o.cells_with_tag(T.WAITING).size() == m.waiting_cells.size(), "waiting tiles match", s)
	_expect(o.cells_with_tag(T.DOOR).size() == 1, "one door tile", s)
	_expect(o.cells_with_tag(T.DELIVERY).size() == 1 and o.has_tag(m.entrance, T.DELIVERY), "delivery tile", s)
	_expect(o.cells_with_tag(T.BUS_STOP).size() == 1, "one bus stop tile", s)
	_expect(o.cells_with_tag(T.DOCK_APPROACH).size() == m.pier_approach.size(), "dock approach tiles", s)
	_expect(m.fish_candidates.size() >= m.fish_spots.size(), "every picked spot is a candidate", s)
	for sp in m.fish_spots:
		_expect(o.has_tag(sp["cell"], T.FISHING_SPOT) and o.has_tag(sp["cell"], T.ACTIVITY), "picked spot tagged", s)
	for c in m.fish_candidates:
		_expect(o.has_tag(c, T.FISHING_SPOT), "candidate tagged", s)

	var one := Occupancy.def("test", Occupancy.Occ.WORKSITE, Vector2i.ONE, {"blocks": false})
	# A free interior tile passes; find one.
	var free := Vector2i(-1, -1)
	for c in m.land_cells:
		if m.can_place(one, c)["ok"]:
			free = c
			break
	_expect(free != Vector2i(-1, -1), "some tile accepts a 1x1", s)
	_expect(m.can_place(one, Vector2i(0, 0))["reason"] == "sky" or m.is_land(Vector2i(0, 0)), "sky rejected", s)
	_expect(m.can_place(one, m.home_cell)["reason"] == "building", "building rejected", s)
	var dock: Vector2i = m.pier_platform.keys()[0]
	_expect(m.can_place(one, dock)["reason"] == "dock", "dock rejected", s)
	_expect(m.can_place(one, m.entrance_strip[0])["reason"] == "reserved_plot", "plot rejected", s)
	_expect(str(m.can_place(one, m.fish_candidates[0])["reason"]).begins_with("interaction_tag:") if not m.fish_candidates.is_empty() else true, "tag rejected", s)
	if free != Vector2i(-1, -1):
		# Occupants: weeds are displaced, everything else is not, and a weed never displaces a weed.
		var weed_def := Terrarium.WEED_DEF
		o.set_occupant(free, Occupancy.Occ.WEED)
		_expect(m.can_place(one, free)["ok"], "weed displaced by an object", s)
		_expect(m.can_place(weed_def, free)["reason"] == "occupied:weed", "weed not on weed", s)
		o.clear_occupant(free)
		o.set_occupant(free, Occupancy.Occ.CROP)
		_expect(m.can_place(one, free)["reason"] == "occupied:crop", "crop never displaced", s)
		o.clear_occupant(free)
		_expect(o.claim(free, "a") and not o.claim(free, "b"), "claim is exclusive", s)
		_expect(m.can_place(one, free)["reason"] == "claimed", "claimed tile rejected", s)
		o.release(free, "a")
		_expect(m.can_place(one, free)["ok"], "released tile accepts again", s)
		# Orientation and stand tiles.
		var two := Occupancy.def("two", Occupancy.Occ.WORKSITE, Vector2i(2, 1), {"orientations": [0], "blocks": false})
		_expect(m.can_place(two, free, 1)["reason"] == "orientation", "orientation 1 not allowed", s)
		var cells := Occupancy.footprint_cells(two, Vector2i(3, 4), 1)
		_expect(cells == [Vector2i(3, 4), Vector2i(3, 5)], "orientation 1 swaps the footprint", s)
		var needs_stand := Occupancy.def("stand", Occupancy.Occ.WORKSITE, Vector2i.ONE, {"blocks": false, "stand": [Vector2i(-40, -40)]})
		_expect(m.can_place(needs_stand, free)["reason"] == "no_stand_tile", "no stand tile rejected", s)
	# The placement checks must leave the obstacle layer as it was.
	var before := m.blocked.size()
	m.can_place(Occupancy.def("wall", Occupancy.Occ.WORKSITE), free)
	_expect(m.blocked.size() == before, "can_place leaves the blocked layer untouched", s)
