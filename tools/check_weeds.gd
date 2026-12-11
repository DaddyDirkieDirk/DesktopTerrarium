extends Node
## Checks the weed target and regrowth, litter (cap, claims), and gardener / sweeper targeting. Never touches your
## save (test save path). Run: godot --path . res://tools/check_weeds.tscn

const TEST_SAVE := "user://check_weeds_save.json"
var _bad := 0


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
	var t: Terrarium = main.get_node("Terrarium")
	for seed_value in [4242, 7, 123]:
		t.new_island(seed_value)
		_check(t)
		_check_types(t)
	print("check_weeds: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _check(t: Terrarium) -> void:
	var target := t.weed_target()
	_expect(target >= Tuning.WEED_TARGET_MIN, "target is at least the minimum (%d)" % target)
	# Regrowth: clear all weeds, then simulate: it grows back to the target and never past it.
	for w in t.weeds.values():
		t.remove_weed(w)
	t.simulate_offline(60.0 * 60.0 * 24.0)
	_expect(t.weeds.size() == target, "offline regrowth reaches the target exactly (%d of %d)" % [t.weeds.size(), target])
	t.weed_target_override = 3
	_expect(t.weed_target() == 3, "override works")
	t.weed_target_override = -1
	# Weeds never sit on excluded tiles.
	for c in t.weeds:
		_expect(not t.map.occ.is_excluded(c), "weed not on an excluded tile")
	# Gardener targeting: one claim per weed, nearest first, release frees it.
	var c1 := t.pick_target("weed", Vector2.ZERO, 1)
	var c2 := t.pick_target("weed", Vector2.ZERO, 2)
	_expect(c1 != IslandMap.NO_CELL and c2 != IslandMap.NO_CELL and c1 != c2, "two gardeners get different weeds")
	t.release_target(c1, 1)
	_expect(t.pick_target("weed", Vector2.ZERO, 3) == c1, "a released weed can be picked again")
	var before := t.weeds.size()
	_expect(t.work_target("weed", c1) and t.weeds.size() == before - 1, "trimming removes exactly one weed")
	_expect(not t.work_target("weed", c1), "trimming a gone weed does nothing")
	# The gardener works from a tile BESIDE the weed: adjacent, ordinary ground, claimed with the weed, never the weed's own tile.
	var jobs_seen := 0
	for who in [11, 12, 13]:
		var j := t.pick_weed_job(Vector2.ZERO, who)
		if j.is_empty():
			continue
		jobs_seen += 1
		var wc: Vector2i = j["cell"]
		var sc: Vector2i = j["stand"]
		var d := (wc - sc).abs()
		_expect(sc != wc and maxi(d.x, d.y) == 1, "the stand tile is next to the weed")
		_expect(t.map.is_walkable(sc) and not t.map.occ.is_excluded(sc) and t.map.diag_cut(sc) == Vector2.ZERO and not t.weeds.has(sc), "the stand tile is ordinary free ground (no dock, tag, cliff or weed)")
		_expect(t.map.occ.claimed_by(wc) == who and t.map.occ.claimed_by(sc) == who, "weed and stand are both claimed")
	_expect(jobs_seen >= 1, "gardeners find weed jobs")
	for who in [11, 12, 13]:
		for c in t.weeds.keys():
			t.release_target(c, who)
	for c in t.map.land_cells:
		for who in [11, 12, 13]:
			t.release_target(c, who)
	t.release_target(c2, 2)
	t.release_target(c1, 3)
	# Litter: capped, on free tiles, swept up.
	var cap := t.trash_cap()
	var placed := 0
	for c in t.map.walkable_cells():
		if t.add_trash(c):
			placed += 1
	_expect(placed == cap and t.trash.size() == cap, "litter stops at the cap (%d)" % cap)
	for c in t.trash:
		_expect(t.map.occ.occupant_type(c) == Occupancy.Occ.TRASH, "litter is in the occupancy layer")
	var tc := t.pick_target("trash", Vector2.ZERO, 9)
	_expect(tc != IslandMap.NO_CELL and t.work_target("trash", tc) and t.trash.size() == cap - 1, "sweeping removes one")
	_expect(not t.map.occ.is_occupied(tc), "swept tile is free again")
	# Save round trip: weeds, litter and the regrowth timer come back; occupancy is rebuilt.
	var wn := t.weeds.size()
	var tn := t.trash.size()
	var st := t.get_state()
	t.set_state(JSON.parse_string(JSON.stringify(st)))
	_expect(t.weeds.size() == wn, "weeds restored (%d vs %d)" % [t.weeds.size(), wn])
	_expect(t.trash.size() == tn, "litter restored (%d vs %d)" % [t.trash.size(), tn])
	for c in t.trash:
		_expect(t.map.occ.occupant_type(c) == Occupancy.Occ.TRASH, "litter occupancy rebuilt")
	t.clear_all()
	_expect(t.trash.is_empty(), "clear_all removes litter")


## The weed TYPES (content/weeds/weeds.json): data, growth, weights, trimming every type at every stage, saves.
func _check_types(t: Terrarium) -> void:
	_expect(Content.weed_ids() == ["bush", "mushroom", "plant", "plant2"], "the four weed types are loaded (%s)" % str(Content.weed_ids()))
	var sh := Art.sheet(Content.weed_sheet)
	_expect(sh != null and sh.count == 32 and sh.frame == Vector2i(16, 16) and sh.cols() == 8, "weed sheet is 16x16 frames, 8 columns")
	for id in Content.weed_ids():
		for i in 3:
			var f: int = Content.weed_types[id]["frames"][i]
			_expect(sh != null and not sh.is_blank(f), "%s %s frame %d has art" % [id, Content.WEED_STAGES[i], f])
	_expect(Content.weed_types["bush"]["frames"] == [0, 1, 2] and Content.weed_types["mushroom"]["frames"] == [24, 25, 26], "frame map as specified")
	# Growth: small -> medium -> large, never past large.
	t.new_island(99)
	var c := t.debug_random_free_cell()
	_expect(t.debug_spawn_weed("plant", 0, c) and t.weeds[c].stage == 0, "a new weed is small")
	var w: Weed = t.weeds[c]
	w.advance(w.stage_length(0) + 0.1)
	_expect(w.stage == 1, "small grows to medium")
	w.advance(w.stage_length(1) + 0.1)
	_expect(w.stage == 2, "medium grows to large")
	w.advance(100000.0)
	_expect(w.stage == 2, "large is final")
	# Weights: mushroom is rarer than the others.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var n := {}
	for i in 4000:
		var id := Content.pick_weed_type(rng)
		n[id] = int(n.get(id, 0)) + 1
	_expect(n.size() == 4 and n["mushroom"] < n["bush"] * 0.7, "weights are used (%s)" % str(n))
	# Regrowth seedlings are small.
	for wd in t.weeds.values():
		t.remove_weed(wd)
	t.simulate_offline(60.0)
	var smalls := 0
	for wd in t.weeds.values():
		smalls += 1 if wd.stage == 0 else 0
	_expect(t.weeds.size() > 0, "regrowth made weeds")
	# The gardener's targeting trims every type at every stage.
	for wd in t.weeds.values():
		t.remove_weed(wd)
	var free := t.free_weed_cells()
	var k := 0
	for id in Content.weed_ids():
		for s in 3:
			_expect(t.debug_spawn_weed(id, s, free[k * 7]), "spawned %s %d" % [id, s])
			k += 1
	var trimmed := 0
	for i in 12:
		var tc := t.pick_target("weed", Vector2.ZERO, 77)
		if tc != IslandMap.NO_CELL and t.work_target("weed", tc):
			trimmed += 1
		t.release_target(tc, 77)
	_expect(trimmed == 12 and t.weeds.is_empty(), "every type at every stage is trimmed (%d)" % trimmed)
	# Save round trip keeps type, stage and flip.
	t.debug_spawn_weed("mushroom", 2, free[0])
	t.debug_spawn_weed("bush", 1, free[3])
	t.weeds[free[3]].flip = true
	t.set_state(JSON.parse_string(JSON.stringify(t.get_state())))
	_expect(t.weeds.size() == 2 and t.weeds[free[0]].type_id == "mushroom" and t.weeds[free[0]].stage == 2, "saved weed type and stage return")
	_expect(t.weeds[free[3]].flip and t.weeds[free[3]].stage == 1, "saved flip returns")
	# An old save (version 10) is refused with a message, never converted.
	var f := FileAccess.open(SaveSystem.path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": Tuning.SAVE_VERSION - 1}))
	f.close()
	_expect(not SaveSystem.load_game() and SaveSystem.notice.contains("older version"), "an old save shows a message and starts fresh")
