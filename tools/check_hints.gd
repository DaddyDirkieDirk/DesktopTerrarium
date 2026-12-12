extends Node
## Checks the onboarding hints (Phase 8): one at a time with a queue, one-time, off switch, replay, `requires`, the highlight on the target is
## removed when the hint ends, the book's Build pulse, nothing left running afterwards. Never touches your save or settings (test paths).
## Run: godot --headless --path . res://tools/check_hints.tscn

const TEST_SAVE := "user://check_hints_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _bubbles() -> int:
	var n := 0
	for c in _t.find_children("*", "HintBubble", true, false):
		n += 1
	return n


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Settings.hints_seen = []
	Settings.hints_enabled = true
	Visits.enabled = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_t = main.get_node("Terrarium")
	await get_tree().process_frame
	_expect(Hints.ids().size() >= 9, "the hints file loaded")
	_expect(Hints.current == "start", "a new game starts with the 'click the house' hint (%s)" % Hints.current)
	_expect(_bubbles() == 1, "one bubble on screen")
	_expect(Settings.hint_seen("start"), "it is remembered as seen")
	Hints.fire("owed", {"who": _t.home_building, "icon": "farm_plot"})
	_expect(Hints.current == "start" and _bubbles() == 1, "a second hint waits for the first")
	Hints.target_clicked("stall")
	_expect(Hints.current == "start", "clicking something else does not end it")
	Hints.target_clicked("home")
	_expect(Hints.current == "", "clicking the target ends the hint")
	await get_tree().process_frame
	_expect(_bubbles() == 0, "its bubble is gone")
	_expect(_t.home_building.self_modulate == Color.WHITE, "the highlight is removed")
	_expect(Hints._cooling, "a cooldown follows")
	Hints.fire("start")
	_expect(Hints.current == "", "a seen hint never repeats")
	Hints._cooling = false
	Hints._next()
	_expect(Hints.current == "owed", "after the cooldown the queued hint shows")
	Hints.target_clicked("home")
	Hints._cooling = false
	# requires
	Hints.fire("book_open")
	_expect(Hints.current == "book_open", "the book hint shows while there is no stall")
	_expect(Hints.book != null and Hints.book._pulse_on, "the book is told to pulse")
	Hints.target_clicked("book_build")
	_expect(not Hints.book._pulse_on, "the pulse stops")
	Hints._cooling = false
	Settings.clear_hints_seen()
	# switch
	Settings.hints_enabled = false
	Hints.fire("start")
	_expect(Hints.current == "", "hints off: nothing shows")
	Settings.hints_enabled = true
	Hints.replay()
	_expect(Hints.current == "start", "replay starts again from the first hint")
	Hints.fire("book_open")
	Hints.target_clicked("home")
	_expect(Hints.current == "book_open", "a hint that answers the player skips the cooldown (%s)" % Hints.current)
	Hints.reset_scene()
	_expect(Hints.current == "", "a rebuilt island clears the hint")
	# the seen list travels with the save (not settings.cfg)
	Settings.hints_seen = ["start", "upgrade"]
	_expect(SaveSystem.save_game(), "saved")
	Settings.hints_seen = []
	_expect(SaveSystem.load_game(), "loaded")
	_expect(Settings.hints_seen.has("start") and Settings.hints_seen.has("upgrade") and Settings.hints_seen.size() == 2, "hints_seen round-trips through the save (%s)" % str(Settings.hints_seen))
	print("check_hints: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)
