extends Node
## Checks the goals and the logbook (scripts/autoload/chronicle.gd): the data files are consistent, counters and goals work (a reward is paid,
## only open goals complete, a done goal opens the next), the day rolls over (summary line, streak, best day), the log obeys its limits, the
## state round-trips, an empty `chronicle` key loads, and the two book pages build. Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_chronicle.tscn

const TEST_SAVE := "user://check_chronicle_save.json"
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
	var hud: Node = main.get_node("HUD")
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true

	# Data: unique ids, known `after` goals, known reward decorations, every log entry has text.
	var ids := {}
	for gl in Chronicle.goals:
		_expect(not ids.has(gl["id"]), "goal id %s is unique" % gl["id"])
		ids[gl["id"]] = true
	for gl in Chronicle.goals:
		for a in gl.get("after", []):
			_expect(ids.has(a), "%s: unknown after goal %s" % [gl["id"], a])
		var dec := str((gl.get("reward", {}) as Dictionary).get("decoration", ""))
		_expect(dec == "" or not Content.placeable_def(dec).is_empty(), "%s: decoration %s exists" % [gl["id"], dec])
	for e in Chronicle._log_cfg.get("entries", []):
		_expect(not (e.get("text", []) as Array).is_empty(), "log entry %s has text" % e.get("event"))

	Chronicle.reset()
	var open := Chronicle.open_goals()
	_expect(open.size() == Chronicle.open_slots, "%d goals are open" % Chronicle.open_slots)
	var first := str(open[0]["id"])
	var money := Economy.money
	var is_first_sale := first == "first_sale"
	_expect(is_first_sale, "the first open goal is the first sale")
	Chronicle.note("sale", 1)
	_expect(Chronicle.done.has("first_sale"), "one sale completes First customer")
	_expect(Economy.money == money + 10, "its reward of 10 coins was paid")
	Chronicle.note("sale", 1)
	_expect(Economy.money == money + 10, "a done goal pays only once")
	_expect(not Chronicle.done.has("sales_100"), "a goal behind `after` stays closed")
	_expect(Chronicle.open_goals().size() == Chronicle.open_slots, "the next goal took the free slot")

	# Goals completing: decoration reward, title reward.
	var inv := Workshop.inv_count("potted_plant")
	Chronicle.note("sale", 30)
	_expect(Chronicle.done.has("sales_25") and Workshop.inv_count("potted_plant") == inv + 1, "25 sales give a potted plant")
	Chronicle.open_slots = 99  # the rest of the goals open at once, so the later checks can reach them
	Chronicle.recheck()
	Chronicle.note("earned", 600)
	_expect(Chronicle.done.has("earn_500") and Chronicle.titles.has("Merchant"), "500 coins in a day give the Merchant title")

	# Log: a goal line was written, per-entry daily cap holds.
	var goal_lines := Chronicle.log.filter(func(l: Dictionary) -> bool: return bool(l["goal"]))
	_expect(goal_lines.size() >= 3, "goal lines are in the log")
	var meal_texts: Array = []
	for e in Chronicle._log_cfg["entries"]:
		if e["event"] == "meal":
			meal_texts.append_array(e["text"])
	var plain := func() -> int: return Chronicle.log.filter(func(l: Dictionary) -> bool: return meal_texts.has(l["text"])).size()
	var n_before: int = plain.call()
	Chronicle.note("meal")
	Chronicle.note("meal")
	Chronicle.note("meal")
	_expect(int(plain.call()) == n_before + 1, "the meal entry writes one line a day")

	# Day roll: summary line, streak, best day.
	var day := TimeSystem.day_count
	TimeSystem.day_count = day + 1
	Chronicle.note("sale", 1)
	_expect(int(Chronicle.best_day.get("earned", 0)) == 600, "best day of earnings is kept")
	_expect(int(Chronicle.streak.get("sale", 0)) == 1, "one selling day makes a streak of 1")
	var summary := Chronicle.log.filter(func(l: Dictionary) -> bool: return int(l["day"]) == day and "coins" in str(l["text"]))
	_expect(summary.size() == 1, "the finished day got a summary line under its own day")
	TimeSystem.day_count = day + 2  # no sales on day+1 would break a streak; here day+1 had one
	Chronicle.note("meal")
	_expect(int(Chronicle.streak.get("sale", 0)) == 2, "two selling days in a row")
	TimeSystem.day_count = day + 5
	Chronicle.note("meal")
	_expect(int(Chronicle.streak.get("sale", 0)) == 0, "a gap resets the streak")
	TimeSystem.day_count = day + 30
	Chronicle.note("meal")
	_expect(Chronicle.log.all(func(l: Dictionary) -> bool: return int(l["day"]) > day + 30 - 7), "old days are pruned (goal lines too)")

	# Save round trip and an old save without the key.
	var state := Chronicle.get_state()
	var json: Variant = JSON.parse_string(JSON.stringify(state))
	Chronicle.set_state(json)
	_expect(Chronicle.done.has("sales_25") and Chronicle.titles.has("Merchant") and int(Chronicle.total.get("sale", 0)) == 33, "state round-trips through JSON")
	Chronicle.set_state({})
	_expect(Chronicle.done.is_empty() and Chronicle.log.is_empty(), "an empty state starts fresh")

	# Pages build without errors.
	Chronicle.note("sale", 1)
	Chronicle.note("meal")
	var book: BookPanel = hud._book
	book.open("main", "goals")
	await get_tree().process_frame
	_expect(book._body.get_child_count() > 3, "the Goals page has content")
	book.open("main", "log")
	await get_tree().process_frame
	_expect(book._body.get_child_count() > 1, "the Logbook page has content")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	SaveSystem.terrarium = null
	print("check_chronicle: ", "OK" if _bad == 0 else "%d FAILED" % _bad)
	get_tree().quit(1 if _bad > 0 else 0)
