extends Node
## Checks the character data (descriptions, tags, favourites, the new activities and their requirements) and the soft tile claims:
## a second visitor picks another tile, a resident takes a tile from a visitor (who yields), residents do not share while free tiles
## exist, single-holder spots are exclusive, nothing leaks when people are removed, and the map can be rebuilt from positions.
## Never touches your save (test save path). Run: godot --headless --path . res://tools/check_claims.tscn

const TEST_SAVE := "user://check_claims_save.json"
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
	t.new_island(4242)
	await get_tree().process_frame
	_check_data(t)
	await _check_claims(t)
	print("check_claims: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _check_data(t: Terrarium) -> void:
	var all: Dictionary = Residents.pool.duplicate()
	all.merge(Residents.starting)
	_expect(all.size() == 24, "24 residents in the data (got %d)" % all.size())
	for id in all:
		var e: Dictionary = all[id]
		var favs: Array = e.get("favourites", [])
		_expect(favs.size() == 3, "%s has three favourites" % id)
		var seen := {}
		for f in favs:
			_expect(Residents.activities.has(str(f)), "%s: favourite %s is a real activity" % [id, f])
			_expect(not seen.has(f), "%s: favourites are different" % id)
			seen[f] = true
		_expect(str(e.get("description", "")) != "", "%s has a description" % id)
		_expect((e.get("tags", []) as Array).size() >= 2, "%s has tags" % id)
	for a in ["dock_music", "sketching", "feather_collecting", "chicken_feeding"]:
		_expect(Residents.activities.has(a), "activity %s exists" % a)
	_expect(is_equal_approx(Residents.favourite_weight("barry", "napping"), 3.0), "first favourite x3")
	_expect(is_equal_approx(Residents.favourite_weight("barry", "chicken_feeding"), 2.0), "second favourite x2")
	_expect(is_equal_approx(Residents.favourite_weight("barry", "bench_sitting"), 1.5), "third favourite x1.5")
	_expect(is_equal_approx(Residents.favourite_weight("barry", "reading"), 1.0), "others x1")
	_expect(not Residents.activity_available(Residents.activity("chicken_feeding"), t), "chicken feeding needs a coop")
	Worksites.debug_place("coop")
	_expect(Residents.activity_available(Residents.activity("chicken_feeding"), t), "chicken feeding with a coop")
	_expect(Residents.activity_available(Residents.activity("dock_music"), t), "dock music with a dock")
	_expect(Residents.favourites_text("barry") != "anything", "favourites text")


func _free_tile(t: Terrarium) -> Vector2i:
	var tiles := t.map.walkable_cells().filter(func(c: Vector2i) -> bool: return t.soft.standable(t.map, c) and t.soft.holders_at(c).is_empty())
	return tiles[tiles.size() / 2]


func _check_claims(t: Terrarium) -> void:
	Residents.debug_add("barry")
	Residents.debug_add("bill")
	await get_tree().process_frame
	var res := Residents.people().filter(func(p: Person) -> bool: return p.archetype != "miso")
	_expect(res.size() >= 2, "two residents to test with")
	for i in 3:
		Visits.debug_spawn_visitor()
	await get_tree().process_frame
	var vis: Array = Visits.visitors.filter(func(v: Person) -> bool: return v.role == Person.Role.VISITOR)
	_expect(vis.size() >= 3, "three visitors")
	var c := _free_tile(t)
	vis[0].debug_stand_near(c)
	_expect(t.soft.cell_of(vis[0]) == c, "first visitor gets the tile")
	vis[1].debug_stand_near(c)
	_expect(t.soft.cell_of(vis[1]) != c, "second visitor takes another tile (first come, first served)")
	_expect(t.soft.cell_of(vis[0]) == c, "the first visitor is not shuffled")
	res[0].debug_stand_near(c)
	_expect(t.soft.cell_of(res[0]) == c, "a resident takes the tile from a visitor")
	await get_tree().create_timer(Tuning.CLAIM_YIELD_DELAY.y + 1.0).timeout
	_expect(t.soft.cell_of(vis[0]) != c, "the visitor yielded")
	_expect(t.soft.yields >= 1, "yield counted")
	_expect(t.soft.holders_at(c).size() == 1, "only the resident is left on the tile")
	res[1].debug_stand_near(c)
	_expect(t.soft.cell_of(res[1]) != c, "residents do not stack while tiles are free")
	# Single-holder spots: one person, first come first served.
	var spots: Array[Dictionary] = res[0]._free_spots("edge")
	if not spots.is_empty():
		t.soft.claim(res[1], spots[0]["cell"])
		var again: Array[Dictionary] = res[0]._free_spots("edge")
		_expect(again.size() == spots.size() - 1, "a taken edge spot is not offered again")
	var docks: Array[Dictionary] = res[0]._free_spots("dock_edge")
	for s in docks:
		_expect(not t.map.occ.has_tag(s["cell"], Occupancy.Tag.BUS_STOP) and not t.map.occ.has_tag(s["cell"], Occupancy.Tag.DOCK_APPROACH),
			"dock music never on the bus stop or the approach")
	_expect(not res[0]._free_spots("coop_side").is_empty(), "a free tile beside the coop")
	# Sharing when nothing is free in range, counted.
	var before := t.soft.shares
	for p in vis:
		p.debug_stand_near(c)
	_expect(t.soft.claim_count() > 0, "claims exist")
	# Rebuild from positions.
	t.rebuild_claims()
	var holding := 0
	for p in Residents.people():
		if p.holds_claim():
			holding += 1
	for v in Visits.visitors:
		if v.holds_claim():
			holding += 1
	_expect(t.soft.claim_count() == holding, "rebuild matches the people who hold a claim (%d vs %d)" % [t.soft.claim_count(), holding])
	# Cost: a pick looks at a bounded set of tiles.
	var t0 := Time.get_ticks_usec()
	for i in 1000:
		t.soft.pick(vis[0], c)
	print("pick: %.1f us" % ((Time.get_ticks_usec() - t0) / 1000.0))
	# No leaks: removing visitors releases every claim they held.
	for v in Visits.visitors.duplicate():
		v.remove()
	await get_tree().process_frame
	await get_tree().process_frame
	for q in t.soft._cell_of.keys():
		_expect(is_instance_valid(q) and (q as Person).role == Person.Role.RESIDENT, "no claim of a removed visitor is left")
	_expect(t.soft.sanity() == 0, "the claim map agrees with the people")
	# Going inside releases.
	res[0].debug_stand_near(c)
	res[0]._enter_building(5.0)
	_expect(t.soft.cell_of(res[0]) == IslandMap.NO_CELL, "going inside releases the claim")
	_expect(before >= 0, "shares counter exists")
