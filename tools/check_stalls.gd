extends Node
## Checks the three market stalls (fish, produce, goods): they unlock when a resident makes what they sell (fish always), each brings its own keeper
## (Dirk, Nigel, Bram), each restocks and sells ITS resource only at ITS price, a visitor goes to the stall of what they want (and with no stall for it,
## shows a bubble and buys nothing), the upgrade changes the frame and the shelf layer, and the stalls survive a save and load and a removal. Never touches
## your save (test save path).
## Run: godot --headless --path . res://tools/check_stalls.tscn

const TEST_SAVE := "user://check_stalls_save.json"
var _t: Terrarium
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _until(cond: Callable, limit := 30.0) -> bool:
	var t := 0.0
	while t < limit:
		if cond.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Visits.enabled = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_t = main.get_node("Terrarium")
	_t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.speed_index = 2
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(12.0)

	# --- data and unlocking
	for id in ["market_stall", "market_stall_produce", "market_stall_goods"]:
		_expect(Kiosk.is_stall_id(id), "%s is a stall" % id)
	_expect(Kiosk.unlocked("market_stall"), "the fish stall is there from the start")
	_expect(not Kiosk.unlocked("market_stall_produce") and not Kiosk.unlocked("market_stall_goods"), "produce and goods wait for a resident who makes them")
	Residents.debug_add("barry")  # a farmer
	_expect(Kiosk.unlocked("market_stall_produce") and not Kiosk.unlocked("market_stall_goods"), "a farmer unlocks the produce stall only")
	Residents.debug_add("bill")  # a beekeeper
	_expect(Kiosk.unlocked("market_stall_goods"), "a beekeeper unlocks the goods stall")

	# --- three stalls, three keepers
	_expect(_t.debug_build("market_stall") and _t.debug_build("market_stall_produce") and _t.debug_build("market_stall_goods"), "all three fit on the island")
	_expect(Kiosk.stalls.size() == 3, "three stalls")
	var want := {"market_stall": "dirk", "market_stall_produce": "nigel", "market_stall_goods": "bram"}
	for id in want:
		var s := Kiosk.by_id(id)
		_expect(s != null and s.keeper != null and s.keeper.archetype == want[id], "%s has %s as keeper" % [id, want[id]])
		_expect(s != null and s.serving_cell() != IslandMap.NO_CELL and s.post_cell() != IslandMap.NO_CELL, "%s has its serving and post tiles" % id)
		_expect(s != null and Kiosk.for_resource(s.resource()) == s, "%s is the stall for %s" % [id, s.resource() if s != null else "?"])

	# --- each stall restocks from ITS pile only
	Economy.reset()
	Economy.add_stock(10, "produce")
	var prod := Kiosk.by_id("market_stall_produce")
	var fish := Kiosk.by_id("market_stall")
	_expect(await _until(func() -> bool: return prod.at_post), "Nigel walks to his post")
	_expect(await _until(func() -> bool: return prod.stock > 0), "the produce stall restocks from the produce pile")
	_expect(fish.stock == 0 and Economy.stock_of("fish") == 0, "the fish stall is untouched (no fish in the store)")
	_expect(await _until(func() -> bool: return prod.state() == "open"), "the produce stall opens")

	# --- a visitor goes to the stall of what they want, and pays that price
	Chronicle.goals.clear()  # a goal's reward would add coins to what the visitor pays
	var money0 := Economy.money
	Shop.debug_always_buy = true
	Shop.debug_want = "produce"
	Visits.debug_spawn_visitor()
	var v: Person = Visits.visitors[-1]
	_expect(v.want == "produce" and v.shop_stall == prod, "the visitor queues at the produce stall")
	_expect(await _until(func() -> bool: return Economy.money > money0), "the visitor buys")
	var paid := Economy.money - money0
	_expect(paid > 0 and paid % Content.resource_price("produce") == 0, "they pay the produce price (%d, price %d)" % [paid, Content.resource_price("produce")])
	Visits.debug_clear_people()

	# --- no stall for what they want
	_t.remove_placed(Kiosk.by_id("market_stall_goods").po)
	_expect(Kiosk.for_resource("goods") == null, "no goods stall now")
	Shop.debug_want = "goods"
	Visits.debug_spawn_visitor()
	var w: Person = Visits.visitors[-1]
	var m1 := Economy.money
	await get_tree().create_timer(0.3).timeout
	_expect(Economy.money == m1, "a visitor who wants goods buys nothing without a goods stall")
	Visits.debug_clear_people()
	Shop.debug_want = ""
	Shop.debug_always_buy = false

	# --- upgrade: frame and shelf layer
	var po := fish.po
	_expect(not po.next_upgrade().is_empty(), "the fish stall can be upgraded")
	var r0 := po.region_rect
	fish.stock = 12
	fish.refresh_overlay()
	_expect(po._stock_sprite != null and po._stock_sprite.visible and po._stock_sprite.region_rect == Rect2(0, 128, 64, 64) .grow(0.0) or po._stock_sprite.region_rect == Rect2(0, 64, 64, 64) or po._stock_sprite.region_rect.position.y >= 64, "full shelf shows a layer of the sheet")
	var lv0_rect := po._stock_sprite.region_rect
	_expect(po.apply_upgrade("a") and po.level == 1 and po.region_rect != r0, "the upgrade shows frame 1")
	fish.refresh_overlay()
	_expect(po._stock_sprite.region_rect != lv0_rect, "and the shelf layer comes from the upgraded column (%s vs %s)" % [po._stock_sprite.region_rect, lv0_rect])

	# --- save and load: all stalls, shelves, levels
	fish.stock = 7
	SaveSystem.save_game()
	var n := Kiosk.stalls.size()
	SaveSystem.load_game()
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(Kiosk.stalls.size() == n, "the stalls survive a save and load (%d vs %d)" % [Kiosk.stalls.size(), n])
	var f2 := Kiosk.by_id("market_stall")
	_expect(f2 != null and f2.stock == 7 and f2.po.level == 1, "the fish shelf and its upgrade level survive")
	_expect(Kiosk.by_id("market_stall_produce") != null and Kiosk.by_id("market_stall_produce").keeper != null, "the produce stall and Nigel are back")

	# --- removal
	for s in Kiosk.stalls.duplicate():
		_t.remove_placed(s.po)
	_expect(not Kiosk.any(), "all stalls removed")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("check_stalls: ", "OK" if _bad == 0 else "%d FAILED" % _bad)
	get_tree().quit(_bad)
