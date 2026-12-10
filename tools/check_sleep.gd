extends Node
## Checks the sleep schedule: the pure schedule maths, the bedtime flow (deliver, walk to the door, go inside, windows),
## waking, placing by the clock on launch, the outdoor fallback during construction, and stable offsets.
## Uses a test save path, never your save. Run: godot --path . res://tools/check_sleep.tscn

const TEST_SAVE := "user://check_sleep_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


## Waits (real time, at 16x game speed) until `cond` is true; false after `limit` seconds.
func _until(cond: Callable, limit := 25.0) -> bool:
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
	var t: Terrarium = main.get_node("Terrarium")
	t.new_island(4242)
	TimeSystem.speed_index = 2
	_maths()
	await _flow(t)
	print("check_sleep: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _maths() -> void:
	_expect(Schedule.asleep_between(0.95, 0.9, 0.27), "asleep before midnight (wrapping)")
	_expect(Schedule.asleep_between(0.1, 0.9, 0.27), "asleep after midnight (wrapping)")
	_expect(not Schedule.asleep_between(0.5, 0.9, 0.27), "awake at noon (wrapping)")
	_expect(Schedule.asleep_between(0.5, 0.23, 0.7), "asleep at noon (night owl, not wrapping)")
	_expect(not Schedule.asleep_between(0.9, 0.23, 0.7), "awake at night (night owl)")
	_expect(is_equal_approx(Schedule.active_share("day"), 15.5 / 24.0), "day share is 15.5 h of 24")
	_expect(Schedule.clock_text(0.5) == "12:00" and Schedule.clock_text(0.2708333) == "06:30", "clock text")
	_expect(Schedule.jitter(5, 3, 1) == Schedule.jitter(5, 3, 1), "jitter is the same for the same resident and day")
	_expect(absf(Schedule.jitter(5, 3, 1)) <= Tuning.SLEEP_DAILY_JITTER, "jitter stays in range")


func _flow(t: Terrarium) -> void:
	TimeSystem.frozen = true  # the clock stays where the check puts it
	TimeSystem.debug_set_hour(12.0)
	Residents.debug_add("barry")
	var p: Person = Residents.people()[-1]
	var ob := p.bed_offset
	var ow := p.wake_offset
	_expect(absf(ob) <= Tuning.SLEEP_BED_OFFSET and absf(ow) <= Tuning.SLEEP_WAKE_OFFSET, "offsets within their ranges")
	Residents.roll_sleep_offsets(p)
	_expect(is_equal_approx(ob, p.bed_offset) and is_equal_approx(ow, p.wake_offset), "offsets are the same every roll")
	_expect(p.sleep_state_name() == "AWAKE", "awake at noon")
	_expect(not Residents.lit_inside(), "windows dark with nobody inside")
	p.carry = 2
	Residents.debug_bed(p)
	var inside: bool = await _until(func() -> bool: return p.sleep_state_name() == "ASLEEP_INSIDE")
	_expect(inside, "goes to bed inside after a forced bedtime (state %s)" % p.sleep_state_name())
	_expect(not p.visible, "sleeper is hidden")
	_expect(Residents.asleep_inside() and not Residents.lit_inside(), "windows dark while everyone inside sleeps")
	_expect(p.carry == 0, "delivered what they carried before bed")
	Residents.debug_wake(p)
	var up: bool = await _until(func() -> bool: return p.sleep_state_name() == "AWAKE" and p.visible)
	_expect(up, "wakes and comes out")
	# The clock decides on launch: midnight puts a day person in bed, noon gets them up, with no walk.
	TimeSystem.debug_set_hour(0.0)
	var slept: bool = await _until(func() -> bool: return p.sleep_state_name() == "ASLEEP_INSIDE")
	_expect(slept and not p.visible, "midnight jump: the day person goes to bed")
	TimeSystem.debug_set_hour(12.0)
	var woke: bool = await _until(func() -> bool: return p.sleep_state_name() == "AWAKE" and p.visible)
	_expect(woke, "noon jump: the sleeper wakes and comes out")
	# On launch the clock decides: a new resident at midnight is simply in bed, with no walk there.
	TimeSystem.debug_set_hour(0.0)
	Residents.debug_add("debby")
	var q: Person = Residents.people()[-1]
	q.place_by_clock()
	_expect(q.sleep_state_name() == "ASLEEP_INSIDE" and not q.visible, "placed in bed on launch at midnight")
	TimeSystem.debug_set_hour(12.0)
	await _until(func() -> bool: return q.sleep_state_name() == "AWAKE" and p.sleep_state_name() == "AWAKE")
	# Under construction they cannot go in: they sleep next to the door.
	Home.building = "test_stage"
	Residents.debug_bed(p)
	var out: bool = await _until(func() -> bool: return p.sleep_state_name() == "ASLEEP_OUTSIDE")
	_expect(out and p.visible, "sleeps outdoors while the home is under construction")
	Home.building = ""
	Residents.debug_wake(p)
	await _until(func() -> bool: return p.sleep_state_name() == "AWAKE")
	_expect(p.sleep_state_name() == "AWAKE", "wakes from the outdoor bed")
	TimeSystem.frozen = false
