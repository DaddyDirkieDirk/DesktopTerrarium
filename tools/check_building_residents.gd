extends Node
## Checks resident places in buildings and the upgrade effects: `spots` (keeper included) per building and per upgrade level, the island cap
## (main building + places beyond the keepers, at most Tuning.MAX_RESIDENTS), job match first when places are given out, keepers sleeping in
## their own building (`sleeps` here) or in the main building (stalls), the book's "Residents n/m" row, the stall shelf growing per level and
## keepers working Tuning.KEEPER_SPEED_PER_LEVEL faster per level. Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_building_residents.tscn

const TEST_SAVE := "user://check_building_residents_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _keeper_of(def_id: String) -> Person:
	for p in Residents.people():
		if Residents.is_building_resident(p.archetype) and str(Residents.archetype(p.archetype).get("building", "")) == def_id:
			return p
	return null


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Visits.enabled = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_t = main.get_node("Terrarium")
	_t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true
	Economy.add_money(-Economy.money)

	# The data: spots per building and level.
	var ws: Dictionary = Content.placeables["workshop"]
	_expect(int(ws["spots"]) == 1 and str(ws["sleeps"]) == "here", "the workshop houses only Markus at level I and he sleeps there")
	_expect(int(ws["upgrades"]["levels"][0]["spots"]) == 2 and int(ws["upgrades"]["levels"][1]["spots"]) == 3, "workshop spots 1 / 2 / 3")
	_expect(int(Content.placeables["restaurant"]["spots"]) == 2, "the restaurant has two spots")
	for sid in ["market_stall", "market_stall_produce", "market_stall_goods"]:
		var e: Dictionary = Content.placeables[sid]
		_expect(int(e["spots"]) == 1 and str(e["sleeps"]) == "home", "%s: keeper only, sleeps in the main building" % sid)
		var lv: Array = e["upgrades"]["levels"]
		_expect(lv.size() == 2 and int(lv[0]["stock_cap"]) == 18 and int(lv[1]["stock_cap"]) == 24, "%s: shelf 12 / 18 / 24" % sid)

	# Workshop: places beyond Markus raise the cap with its level.
	if Workshop.building == null:
		_expect(_t.debug_build("workshop"), "the workshop can be built")
	var wpo: PlacedObject = Workshop.building
	_expect(wpo != null and wpo.level == 0, "a level I workshop stands")
	var base := Residents.resident_cap()
	_expect(_t.resident_places(wpo) == 0 and _t.building_spots(wpo) == 1, "level I: 1 spot, Markus's, no place for a resident")
	var markus := _keeper_of("workshop")
	_expect(markus != null, "Markus lives here")
	_expect(markus != null and Residents.house_for(markus) == wpo and Residents.bed_cell(markus) == _t.house_door(wpo), "Markus sleeps in the workshop")
	_expect(Residents.occupants(wpo).size() == 1 and Residents.occupants(wpo)[0] == markus, "the workshop page: Residents 1/1, Markus")
	wpo.apply_upgrade("a")
	_expect(_t.resident_places(wpo) == 1 and Residents.resident_cap() == mini(base + 1, Tuning.MAX_RESIDENTS), "level II: one more place on the island")
	wpo.apply_upgrade("a")
	_expect(_t.resident_places(wpo) == 2 and Residents.resident_cap() == mini(base + 2, Tuning.MAX_RESIDENTS), "level III: two places beyond Markus")
	_expect(is_equal_approx(wpo.work_seconds(Tuning.BUILD_SECONDS), Tuning.BUILD_SECONDS / (1.0 + 2.0 * Tuning.KEEPER_SPEED_PER_LEVEL)), "level III: Markus builds faster")

	# Job match first: a beekeeper (the workshop prefers it) gets a workshop place before a farmer who moved in earlier.
	var anchor := _t.map.anchor(_t.map.entrance)
	var farmer := Residents.spawn_person("Ann", 0.2, "barry", anchor, "")  # farming: not a workshop job
	var bee := Residents.spawn_person("Bob", 0.6, "bill", anchor, "")  # beekeeping: a workshop job
	var homes := Residents.home_assignments()
	_expect(homes.get(bee, null) == wpo, "the beekeeper lives in the workshop (job match)")
	_expect(homes.get(farmer, null) == wpo, "the farmer takes the workshop's second place (move-in order, no main-building place used)")
	_expect(Residents.occupants(wpo).size() == 3 and Residents.occupants(wpo)[0] == markus, "Residents 3/3, keeper first")
	var miso: Person = null
	for p in Residents.people():
		if p.archetype == Residents.STARTER:
			miso = p
	_expect(miso == null or not homes.has(miso), "the starting resident always lives in the main building")
	_expect(Residents.main_building_count() == Residents.resident_count() - 2, "the main building's count leaves out the workshop's two")
	_expect(Residents.bed_cell(bee) == _t.house_door(wpo), "the beekeeper goes to bed at the workshop")

	# A stall keeper sleeps in the main building and does not take one of its places.
	_expect(_t.debug_build("market_stall"), "the fish stall can be built")
	var s := Kiosk.by_id("market_stall")
	var dirk := _keeper_of("market_stall")
	_expect(s != null and dirk != null, "the fish stall has Dirk")
	_expect(dirk != null and Residents.house_for(dirk) == null and Residents.bed_cell(dirk) == _t.map.entrance, "Dirk sleeps in the main building")
	_expect(Residents.occupants(s.po).size() == 1 and _t.building_spots(s.po) == 1, "the stall page: Residents 1/1")
	_expect(_t.resident_places(s.po) == 0, "a stall adds no place to the island")
	_expect(s.cap() == 12, "the shelf holds 12 at level I")
	var serve := s.po.work_seconds(Tuning.BUY_SECONDS)
	s.po.apply_upgrade("a")
	_expect(s.cap() == 18 and s.po.work_seconds(Tuning.BUY_SECONDS) < serve, "level II: shelf 18, Dirk serves faster")
	_expect(BookPanel.upgrade_gains(s.po).contains("24"), "the book shows the next shelf size (%s)" % BookPanel.upgrade_gains(s.po))
	s.po.apply_upgrade("a")
	_expect(s.cap() == 24 and s.po.next_upgrade().is_empty(), "level III: shelf 24, the top")

	_expect(Tuning.MAX_RESIDENTS == 10, "the island holds at most 10 residents")

	print("check_building_residents: %d failures" % _bad)
	get_tree().quit(1 if _bad > 0 else 0)
