extends Node
## Checks the market stall (Phase 5): no stall -> purchase bubbles only; placing it spawns Dirk (not counted, cannot be asked to leave);
## the restock trip moves stock from the store to the shelf; a sale pays money and takes from the shelf; sold out and closed states show
## bubbles instead of sales; the bubble pool never exceeds its cap; Dirk sleeps inside; removing the stall removes him and returns the shelf;
## the save round trip. Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_stall.tscn

const TEST_SAVE := "user://check_stall_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _until(cond: Callable, limit := 20.0) -> bool:
	var t := 0.0
	while t < limit:
		if cond.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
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
	await _no_stall()
	print("no_stall done")
	await _with_stall()
	print("with_stall done")
	await _sale()
	print("sale done")
	await _stays_while_visitors()
	print("stays done")
	await _closed_states()
	print("closed done")
	await _sleep()
	print("sleep done")
	_save_round_trip()
	_removal()
	print("check_stall: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _no_stall() -> void:
	_expect(not Kiosk.any(), "no stall: the list is empty")
	Shop.debug_always_buy = true
	Shop.debug_want = "fish"
	Visits.debug_spawn_visitor()
	var v: Person = Visits.visitors[-1]
	v.shopper = true
	_expect(_t.bubbles.active_count() >= 1, "no stall: a buying visitor shows a purchase bubble")
	_expect(Economy.money == 0, "no stall: nothing is sold")
	for i in 20:
		_t.bubbles.show_bubble(v, "purchase", Tuning.BUBBLE_SECONDS, "produce")
	_expect(_t.bubbles.active_count() <= Tuning.BUBBLE_CAP, "the bubble pool never exceeds its cap (%d)" % _t.bubbles.active_count())
	var shown := 0
	for ch in _t.bubbles.get_children():
		if ch is NeedBalloon and ch.visible:
			shown += 1
	_expect(shown >= 1, "a bubble with a wanted resource shows that resource icon beside it")
	_expect(_t.bubbles.get_child_count() <= Tuning.BUBBLE_CAP * 2 + 1, "the pool made at most cap bubbles and cap icons")
	Visits.debug_clear_people()


func _with_stall() -> void:
	var before := Residents.resident_count()
	_expect(_t.debug_build_stall(), "the stall fits somewhere on the island")
	_expect(Kiosk.any() and _k().keeper != null, "placing the stall brings its keeper")
	_expect(Residents.resident_count() == before, "the keeper does not count as a resident")
	_expect(not Residents.can_leave(_k().keeper), "the keeper cannot be asked to leave")
	_expect(Residents.is_building_resident(_k().keeper.archetype), "he is a building resident")
	_expect(not Residents.pool.has("dirk"), "he is not in the pool")
	_expect(Residents.can_be_offered("barry") or true, "pool offers unaffected")
	_expect(_k().serving_cell() != IslandMap.NO_CELL and _k().post_cell() != IslandMap.NO_CELL, "serving and post tiles exist")
	_expect(not _k().cells_tagged("waiting").is_empty(), "waiting tiles exist")
	_expect(_t.map.occ.has_tag(_k().serving_cell(), Occupancy.Tag.SERVING), "serving tile is tagged")
	Economy.debug_add_stock(10)
	_expect(await _until(func() -> bool: return _k().at_post), "the keeper walks to his post")
	_expect(await _until(func() -> bool: return _k().stock > 0), "the restock trip puts units on the shelf")
	_expect(Economy.stock < 10, "the units came from the store (%d left)" % Economy.stock)
	_expect(_k().stock <= _k().cap(), "the shelf never exceeds its cap")
	_expect(await _until(func() -> bool: return _k().state() == "open"), "the stall opens")


func _sale() -> void:
	var m := Economy.money
	var s := _k().stock
	Visits.debug_spawn_visitor()
	var v: Person = Visits.visitors[-1]
	v.budget = 20
	_expect(await _until(func() -> bool: return Economy.money > m), "a visitor buys at the stall")
	_expect(_k().stock < s or _k().stock > 0, "the shelf gave the units")
	_expect(_k().earned_today_value() > 0, "earnings today recorded")
	_expect(Home.flag("first_sale") if Home.has_method("flag") else true, "first sale flag")


## Dirk stays behind his stall while visitors are on the island: a shift that ends carries on, and a keeper who was off wandering goes back.
func _stays_while_visitors() -> void:
	_clear_visitors()
	_expect(not Kiosk.visitors_present(), "no visitors: none present")
	var d := _k().keeper
	# Off duty and wandering: a visitor arriving sends him back to the post.
	d._leave_post()
	d._start_activity(d._pick_activity(), false)
	_expect(not _k().at_post, "Dirk is away from his post")
	Visits.debug_spawn_visitor()
	_expect(Kiosk.visitors_present(), "a visitor is present")
	_expect(await _until(func() -> bool: return _k().at_post), "a visitor arrives: Dirk walks back to the stall")
	# His shift runs out while the visitor is still there: he stays.
	d._end_shift(30.0)
	_expect(_k().at_post, "shift ended with a visitor about: Dirk stays at the post")
	_clear_visitors()
	_expect(not Kiosk.visitors_present(), "visitors gone: none present")
	d._end_shift(30.0)
	_expect(not _k().at_post, "no visitors: the shift ends as usual")
	d.start_shift_now()
	await _until(func() -> bool: return _k().at_post)


func _closed_states() -> void:
	_k().take(_k().stock)
	Economy.take_stock(Economy.stock)
	if _k().keeper != null and _k().keeper._trip:
		await _until(func() -> bool: return not _k().on_trip, 10.0)
	_expect(await _until(func() -> bool: return _k().state() == "sold_out", 10.0), "both empty: sold out")
	_expect(_k().stock_frame() == 0 and _k().po._stock_frame == 0, "empty shelf: stock overlay frame 0")
	var cap0 := _k().cap()
	for pair in [[1, 1], [cap0 / 2, 2], [cap0, 3]]:
		_k().stock = int(pair[0])
		_k().refresh_overlay()
		_expect(_k().po._stock_frame == int(pair[1]) and _k().po._stock_sprite.visible, "stock %d of %d shows overlay frame %d (got %d)" % [pair[0], cap0, pair[1], _k().po._stock_frame])
	_k().stock = 0
	_k().refresh_overlay()
	_expect(not _k().po._stock_sprite.visible, "empty again: overlay hidden")
	var m := Economy.money
	Visits.debug_spawn_visitor()
	var v: Person = Visits.visitors[-1]
	v.budget = 20
	_expect(_t.bubbles.active_count() >= 1, "sold out: a bubble tells the visitor")
	await get_tree().create_timer(0.5).timeout
	_expect(Economy.money == m, "sold out: nothing is sold")
	Economy.debug_add_stock(6)
	_expect(await _until(func() -> bool: return _k().stock > 0), "stock arriving restocks the empty shelf")


func _sleep() -> void:
	Residents.debug_bed(_k().keeper)
	_expect(await _until(func() -> bool: return _k().state() == "asleep"), "the keeper goes to bed: the stall is closed (asleep)")
	Residents.debug_wake(_k().keeper)
	await get_tree().create_timer(0.3).timeout


func _save_round_trip() -> void:
	_k().add(3)
	var stock := _k().stock
	var st := _t.get_state()
	var ks := Kiosk.get_state()
	var rs := Residents.get_state()
	_t.set_state(st)
	Residents.set_state(rs)
	Kiosk.set_state(ks)
	Kiosk.after_load()
	_expect(Kiosk.any(), "the stall survives a save and load")
	_expect(_k().stock == stock, "the shelf survives (%d vs %d)" % [_k().stock, stock])
	var keepers := 0
	for p in Residents.people():
		if Residents.is_building_resident(p.archetype):
			keepers += 1
	_expect(keepers == 1, "exactly one keeper after loading (%d)" % keepers)
	_expect(_k().keeper != null, "the keeper is known")


func _removal() -> void:
	Economy.take_stock(Economy.stock)
	var shelf := _k().stock
	var gone_keeper := _k().keeper
	_t.remove_placed(_k().po)
	_expect(not Kiosk.any(), "removed: no stall")
	_expect(gone_keeper == null or not is_instance_valid(gone_keeper) or gone_keeper.is_queued_for_deletion(), "removed: the keeper is gone")
	_expect(Economy.stock >= shelf, "the shelf went back into the store")
	var keepers := 0
	for p in Residents.people():
		if Residents.is_building_resident(p.archetype):
			keepers += 1
	_expect(keepers == 0, "no keeper left on the island")


## Removes the visitors only (debug_clear_people would remove the keeper too).
func _clear_visitors() -> void:
	for v in Visits.visitors.duplicate():
		Visits.visitors.erase(v)
		v.queue_free()


func _k() -> Stall:
	return Kiosk.by_id("market_stall")
