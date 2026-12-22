extends Node
## Checks the one-line upgrade flow of the main building: one next level, one Upgrade button with a price, a look window when the level has several
## looks (pay only when one is chosen, Cancel pays nothing), the chosen look shown from the sheet, looks never change the stats, old saves (the two-path
## stages) land on the right level and look, and the art rectangle follows the sheet's opaque pixels. Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_upgrade.tscn

const TEST_SAVE := "user://check_upgrade_save.json"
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
	var hud: Node = main.get_node("HUD")
	t.new_island(4242)
	await get_tree().process_frame
	Home.debug_reset()
	TimeSystem.frozen = true

	_expect(Home.stage == "tent" and Home.options() == ["cabin"], "the tent has exactly one next level")
	for sid in Home.stages:
		_expect(Home.looks_of(sid).size() == 1 and not Home.needs_choice(sid), "%s has ONE look in the data (no choice window)" % sid)
	# Skins are for later: the window and the saved look must keep working, so a second look is added here the way a skin would add it.
	Home.stages["cabin"]["looks"].append({"id": "b", "name": "Test skin", "frame": 5})
	_expect(Home.needs_choice("cabin") and Home.looks_of("cabin").size() == 2, "a level with two looks asks for a choice")
	_expect(Home.look_frame() == 0, "the tent is frame 0")
	Home.set_flag("first_sale")
	Home.counts_provider = func() -> Dictionary: return {"weeds": 99, "creatures": 99}
	Economy.add_money(-Economy.money)
	_expect(not Home.can_start("cabin"), "no money: cannot upgrade")

	# The look window: the book's Upgrade button.
	Economy.add_money(500)
	t.home_clicked.emit()
	await get_tree().process_frame
	var book: BookPanel = hud._book
	await get_tree().create_timer(0.4).timeout
	_expect(book._upgrade_btn != null and not book._upgrade_btn.disabled, "the Home page has an enabled Upgrade button")
	var before := Economy.money
	book._upgrade_btn.pressed.emit()
	await get_tree().process_frame
	_expect(is_instance_valid(book._picker) and Home.building == "", "pressing Upgrade opens the look window and pays nothing yet")
	_expect(Economy.money == before, "nothing paid while choosing")
	book._picker.cancelled.emit()
	book._picker.queue_free()
	await get_tree().process_frame
	_expect(Home.building == "" and Economy.money == before, "Cancel: nothing built, nothing paid")
	book._upgrade_btn.pressed.emit()
	await get_tree().process_frame
	_expect(is_instance_valid(book._picker), "the window opens again")
	book._picker.chosen.emit("b")
	await get_tree().process_frame
	_expect(Home.building == "cabin" and Home.building_look == "b" and Economy.money == before - 40, "choosing look B pays 40 and starts the cabin")
	Home.debug_complete()
	_expect(Home.stage == "cabin" and Home.look_frame() == 5, "the finished cabin shows frame 5 (upgrade 1, look B)")
	_expect(Home.resident_cap() == 4 and Home.carry_bonus() == 1, "the stats are the level's, not the look's")

	# Another look of the same level: same stats.
	var cap_b := Home.resident_cap()
	Home.looks["cabin"] = "a"
	_expect(Home.look_frame() == 1 and Home.resident_cap() == cap_b, "look A is frame 1 with the same stats")
	_expect(not Home.start("cottage", "zz"), "a look that does not exist is refused")

	# Save round trip.
	Home.looks["cabin"] = "b"
	var st := Home.get_state()
	Home.debug_reset()
	_expect(Home.stage == "tent", "reset")
	Home.set_state(st)
	_expect(Home.stage == "cabin" and Home.look_frame() == 5, "the stage and its look survive a save round trip")

	# Old saves: the two paths became looks.
	Home.set_state({"stage": "fishing_hut"})
	_expect(Home.stage == "cabin" and Home.look_frame() == 5, "old fishing hut = cabin, look B")
	Home.set_state({"stage": "cabin"})
	_expect(Home.stage == "cabin" and Home.look_frame() == 1, "old cabin = cabin, look A")
	Home.set_state({"stage": "lighthouse"})
	_expect(Home.stage == "cottage" and Home.look_frame() == 2, "old lighthouse = cottage; its B look is gone from the data, so the first look shows")
	Home.set_state({"stage": "workshop", "building": "lighthouse"})
	_expect(Home.stage == "cottage" and Home.building == "cottage" and Home.building_look == "b", "old order for the lighthouse = cottage, look B")
	Home.debug_reset()
	Home.stages["cabin"]["looks"].pop_back()  # the test skin is gone again: the data has one look per level

	# One line to the end.
	var chain := [Home.start_id]
	var id := Home.start_id
	while not Home.stage_data(id)["next"].is_empty() and chain.size() < 10:
		id = str(Home.stage_data(id)["next"][0])
		chain.append(id)
	_expect(chain == ["tent", "cabin", "cottage", "tower"], "the line is tent, cabin, cottage, tower (%s)" % ", ".join(chain))
	for sid in Home.stages:
		_expect(Home.stage_data(sid)["next"].size() <= 1, "%s has no branch" % sid)
	var frames := {}
	for sid in Home.stages:
		for l in Home.looks_of(sid):
			_expect(not frames.has(int(l["frame"])), "frame %d is used once (%s)" % [int(l["frame"]), sid])
			frames[int(l["frame"])] = true
	_expect(frames.size() == 4, "four frames in use (tent + 3 levels, one look each)")

	# The art rectangle follows the sheet's opaque pixels: its bottom is the building's feet (16 px below the pivot) and it covers the pivot.
	# Exact sizes are not checked, so redrawn art does not break this; every level's frame must have art though.
	var ar := Home.art_rect()
	var sh: Variant = Art.sheet(Home.sheet_id)
	if sh != null:
		_expect(is_equal_approx(ar.end.y, 16.0), "the art reaches the feet, 16 px below the pivot (%s)" % ar)
		_expect(ar.position.x < 0.0 and ar.end.x > 0.0 and ar.position.y < 0.0, "the art covers the pivot (%s)" % ar)
		_expect(is_equal_approx(sh.pivot.y, 112.0) and is_equal_approx(sh.pivot.x, 48.0), "the pivot is (48, 112)")
		for sid in Home.stages:
			for l in Home.looks_of(sid):
				var used: Rect2i = sh.image.get_region(Rect2i(sh.region(int(l["frame"])))).get_used_rect()
				_expect(used.size != Vector2i.ZERO, "%s: frame %d of the sheet has art" % [sid, int(l["frame"])])
	else:
		print("(the main building sheet is not loaded: art checks skipped)")
	print("check_upgrade: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)
