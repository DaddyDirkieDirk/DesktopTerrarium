extends Node
## Checks the workshop's upgrade levels (looks only): the 128x128 sheet and anchor, one Upgrade button with a price on the workshop page, the look window
## (Cancel pays nothing, choosing pays and shows the frame), two levels then none, the level and look survive a save and load. Never touches your save.
## Run: godot --headless --path . res://tools/check_workshop_upgrade.tscn

const TEST_SAVE := "user://check_workshop_upgrade_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Visits.enabled = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	var book: BookPanel = main.get_node("HUD")._book
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true
	t.debug_build("workshop")
	await get_tree().process_frame
	var po: PlacedObject = Workshop.building
	var e: Dictionary = Content.placeables["workshop"]
	_expect(int(e["canvas"][0]) == 128 and int(e["canvas"][1]) == 128 and int(e["anchor"][0]) == 32 and int(e["anchor"][1]) == 112, "128x128 canvas, anchor at the footprint middle like the main building")
	_expect(po.region_rect == Rect2(0, 0, 128, 128) and po.offset == Vector2(-32, -112), "default frame 0 drawn from the anchor")
	_expect(po.level == 0 and po.frame_rect(5) == Rect2(128, 128, 128, 128) and po.frame_rect(2) == Rect2(256, 0, 128, 128), "frame rectangles on the 4-column sheet")

	# The shipped levels have ONE look each (no choice window). Skins are for later, so the window and the saved look must keep working:
	# a second look is added here, as a skin would add it.
	var levels: Array = (e["upgrades"] as Dictionary)["levels"]
	for lv in levels:
		_expect((lv["looks"] as Array).size() == 1, "%s has one look in the data" % lv["name"])
	(levels[0]["looks"] as Array).append({"id": "b", "name": "Test skin", "frame": 5})
	(levels[1]["looks"] as Array).append({"id": "b", "name": "Test skin", "frame": 6})

	Economy.add_money(-Economy.money)
	book.open("workshop")
	await get_tree().process_frame
	_expect(book._upgrade_btn != null and book._upgrade_btn.disabled, "no money: the Upgrade button is disabled")
	Economy.add_money(1000)
	book.open("workshop")
	await get_tree().process_frame
	_expect(book._upgrade_btn != null and not book._upgrade_btn.disabled, "with money: the Upgrade button is enabled")
	var before := Economy.money
	book._upgrade_btn.pressed.emit()
	await get_tree().process_frame
	_expect(is_instance_valid(book._picker) and Economy.money == before and po.level == 0, "the look window opens, nothing paid")
	book._picker.queue_free()
	await get_tree().process_frame
	book._upgrade_btn.pressed.emit()
	await get_tree().process_frame
	book._picker.chosen.emit("b")
	await get_tree().process_frame
	_expect(po.level == 1 and po.look == "b" and po.region_rect == po.frame_rect(5) and Economy.money == before - 100, "level 1 look B: frame 5, 100 paid")
	book.open("workshop")
	await get_tree().process_frame
	book._upgrade_btn.pressed.emit()
	await get_tree().process_frame
	book._picker.chosen.emit("a")
	await get_tree().process_frame
	_expect(po.level == 2 and po.region_rect == po.frame_rect(2) and Economy.money == before - 350, "level 2 look A: frame 2, 250 paid")
	_expect(po.next_upgrade().is_empty() and not po.apply_upgrade("a"), "no level 3")

	var st := po.get_state()
	_expect(st["lv"] == 2 and st["look"] == "a", "state carries level and look")
	SaveSystem.save_game()
	t.new_island(7)
	await get_tree().process_frame
	SaveSystem.load_game()
	await get_tree().process_frame
	var po2: PlacedObject = Workshop.building
	_expect(po2 != null and po2.level == 2 and po2.look == "a" and po2.region_rect == po2.frame_rect(2), "level and look survive save and load")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("check_workshop_upgrade: ", "ok" if _bad == 0 else "%d failures" % _bad)
	get_tree().quit(1 if _bad > 0 else 0)
