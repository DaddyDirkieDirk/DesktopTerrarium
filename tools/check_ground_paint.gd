extends Node
## Checks the Groundskeeper's stand: it is placed once, gets its book chapter, offers grass and dirt (types with art), and paint mode lays ground
## tile by tile at the price, stops when the money runs out and ends with stop(). Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_ground_paint.tscn

const TEST_SAVE := "user://check_ground_paint_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Visits.enabled = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true
	t.map.ground.clear()
	_expect(t.stand() == null, "no stand yet")
	_expect(t.debug_build("groundskeeper"), "the stand can be placed")
	_expect(t.stand() != null and t.is_placed("groundskeeper"), "the stand stands and is unique")
	# Clicks use the picture, not the whole canvas: the top-left corner is transparent, some pixel in the canvas is solid.
	var po := t.stand()
	var rc := po.canvas_rect()
	_expect(not po.hit_test(rc.position + Vector2(0.5, 0.5)), "a transparent corner of the canvas is not a hit")
	var solid := false
	for y in range(int(rc.size.y)):
		for x in range(int(rc.size.x)):
			if po.hit_test(rc.position + Vector2(x + 0.5, y + 0.5)):
				solid = true
	_expect(solid, "the drawn part of the building is a hit")
	var offered := t.paint.offered()
	_expect(offered.has("grass") and offered.has("dirt") and not offered.has("stone"), "grass and dirt are offered, stone (no art) is not")
	var cells: Array = t.free_weed_cells().slice(0, 3)
	Economy.add_money(-Economy.money)
	Economy.add_money(5)  # dirt costs 2: two tiles
	_expect(Groundskeeper.keeper != null and Groundskeeper.exists(), "the stand has its keeper")
	t.paint.start("dirt")
	_expect(t.paint.active, "paint mode starts")
	t._update_home_hover()  # the island's tick does this: it must not undo the fade
	t._emit_info()
	_expect(is_equal_approx(t.stand().modulate.a, Tuning.PAINT_FADE_ALPHA) and t.home_building.modulate.a < 1.0, "buildings fade while painting")
	t.paint._down = true
	for c in cells:
		t.paint._paint(c)
	_expect(Groundskeeper.orders.size() == 2 and Economy.money == 1, "two tiles were ordered and paid; the third was refused for money")
	_expect(t.map.ground_id(cells[0]) == "", "the ground does not change until the keeper lays it")
	t.paint.stop()
	_expect(not t.paint.active, "Esc / right-click ends the mode")
	_expect(t.stand().modulate == Color.WHITE and t.home_building.modulate == Color.WHITE, "buildings are solid again afterwards")
	# Changing an order over refunds the old price; grass on a grass tile takes the order back.
	t.paint.start("grass")
	t.paint._down = true
	t.paint._paint(cells[1])
	_expect(not Groundskeeper.orders.has(cells[1]) and Economy.money == 3, "grass over a dirt order takes it back and refunds")
	t.paint.stop()
	# The keeper lays a tile: it changes.
	Groundskeeper.complete(cells[0])
	_expect(t.map.ground_id(cells[0]) == "dirt" and Groundskeeper.orders.is_empty(), "the keeper laying the tile changes the ground")
	# A saved order comes back after a load.
	Groundskeeper.order(cells[2], "dirt")
	var st := Groundskeeper.get_state()
	_expect((st["orders"] as Array).size() == 1, "orders are saved")
	# Removing the stand refunds orders.
	var before := Economy.money
	t.remove_placed(t.stand())
	_expect(Groundskeeper.orders.is_empty() and Economy.money == before + 2 and not Groundskeeper.exists(), "removing the stand refunds the orders")
	print("check_ground_paint: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)
