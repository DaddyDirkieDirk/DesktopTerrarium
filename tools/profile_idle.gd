extends Node
## Profiling baseline: how much script time the game spends per real second in a few scenes, with motion Full and Off ("reduce motion").
## Reads Godot's own per-frame process time (Performance.TIME_PROCESS + TIME_PHYSICS_PROCESS) and sums it over the run, so an idle scene
## that skips frames costs what it really costs. Headless has no renderer: drawing is NOT measured, only logic, timers and _process work.
## The frame rate is pinned to 30 fps (the idle game runs far fewer frames, so real idle cost is proportionally lower).
## Prints a table plus the cost per chicken and per sleeping resident. Works on older checkouts too (no Animals -> chicken rows skipped).
## Uses a test save path, never your save. Run: godot --headless --path . res://tools/profile_idle.tscn

const TEST_SAVE := "user://profile_idle_save.json"
const SETTLE := 3.0
const MEASURE := 10.0

var _rows := []
var _sum := 0.0
var _measuring := false
var _hop_timer: Timer


func _process(_d: float) -> void:
	if _measuring:
		_sum += Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false  # never write the real settings file
	var uargs := OS.get_cmdline_user_args()  # after "--": weather_off | rain | snow
	if uargs.has("weather_off"):
		Settings.weather_on = false
	Visits.enabled = false
	Worksites.auto_place_on_move_in = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	if uargs.has("rain"):
		Seasons.debug_set("autumn", "rain")
	if uargs.has("snow"):
		Seasons.debug_set("winter", "snow")
	var animals := get_node_or_null("/root/Animals")
	var saved_motion: int = Settings.motion
	var keep := Timer.new()  # the game drops to a trickle of frames when idle; pin 30 fps so every run is comparable
	keep.wait_time = 0.25
	keep.autostart = true
	keep.timeout.connect(func() -> void:
		OS.low_processor_usage_mode = false
		Engine.max_fps = 30)
	add_child(keep)
	for motion in [0, 2]:
		Settings.motion = motion
		await _scenario(t, "empty island", motion, 12.0)
		await _scenario(t, "6 residents awake", motion, 12.0)
		await _scenario(t, "6 residents asleep", motion, 0.0)
		await _scenario(t, "8 residents hopping nonstop", motion, 12.0)
		await _scenario(t, "3 visitors (a full bus)", motion, 12.0)
		await _scenario(t, "12 visitors wandering", motion, 12.0)
		if animals != null:
			await _scenario(t, "coop, 0 chickens", motion, 12.0)
			await _scenario(t, "coop, 3 chickens", motion, 12.0)
			await _scenario(t, "coop, 8 chickens", motion, 12.0)
			await _scenario(t, "8 chickens asleep", motion, 0.0)
	Settings.motion = saved_motion
	_report(animals != null)
	if animals != null:
		await _micro(t, animals)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit()


## The scenario rows above sit in the noise of the island's own per-frame cost, so the chicken is also timed directly: the average
## cost of one decision (a timer firing every 3-8 s) and of one walking step (every frame, only while it walks).
func _micro(t: Terrarium, animals: Node) -> void:
	TimeSystem.frozen = false
	TimeSystem.debug_set_hour(12.0)
	t.new_island(4242)
	Residents.debug_add("bird")
	for p in Residents.people():
		Residents.debug_bed(p)
	_chickens(animals, 8)
	await get_tree().create_timer(1.0).timeout
	var decisions := 0
	var t0 := Time.get_ticks_usec()
	for i in 250:
		for a in animals.animals:
			a._moving = false
			a._homing = false
			a._on_decide()
			decisions += 1
	var decide_us := float(Time.get_ticks_usec() - t0) / float(decisions)
	for a in animals.animals:
		for k in 40:
			if a._moving:
				break
			a._on_decide()
	var steps := 0
	var s_total := 0
	for round in 60:
		for a in animals.animals:
			if a._moving:
				var s0 := Time.get_ticks_usec()
				a._process(0.033)
				s_total += Time.get_ticks_usec() - s0
				steps += 1
		await get_tree().process_frame
	var step_us := float(s_total) / maxf(steps, 1.0)
	# One decision per ~5.5 s on average; a chicken walks roughly a third of the time at up to 30 frames a second.
	var per_s_us := decide_us / 5.5 + step_us * 30.0 * 0.33
	print("\n== chicken micro-benchmark ==")
	print("   one decision: %.1f us   one walking step: %.1f us (%d samples)" % [decide_us, step_us, steps])
	print("   estimated cost per chicken: %.0f us per real second (%.3f%% of one core), plus its redraw while walking" % [per_s_us, per_s_us / 10000.0])


func _chickens(animals: Node, n: int) -> void:
	var ws: Worksite = Worksites.for_owner("bird")
	while animals.count_at(ws) < n:
		animals.debug_add("chicken")
	while animals.count_at(ws) > n:
		animals.debug_remove("chicken")


## Sets up a fresh island (clock frozen at `hour`, running at normal speed) and measures `MEASURE` seconds after `SETTLE`.
func _setup(t: Terrarium, label: String) -> void:
	var animals := get_node_or_null("/root/Animals")
	match label:
		"empty island":
			t.new_island(4242)
		"6 residents awake":
			t.new_island(4242)
			for i in 6:
				Residents.debug_add("")
		"6 residents asleep":
			if not Residents.has_method("debug_bed"):
				return
			for p in Residents.people():
				Residents.debug_bed(p)
		"8 residents hopping nonstop":
			t.new_island(4242)
			for i in 7:
				Residents.debug_add("")
			_hop_timer = Timer.new()  # worst case: every resident hops again as soon as the last hop ends (Motion Off: no hop plays)
			_hop_timer.wait_time = 0.45
			_hop_timer.autostart = true
			_hop_timer.timeout.connect(func() -> void:
				for p in Residents.people():
					if p._can_hop():
						p._play_hop(1))
			add_child(_hop_timer)
		"3 visitors (a full bus)":
			t.new_island(4242)
			for i in Tuning.BUS_PASSENGERS_MAX:
				Visits.debug_spawn_visitor("")
		"12 visitors wandering":
			t.new_island(4242)
			for i in 12:
				Visits.debug_spawn_visitor("")
		"coop, 0 chickens":
			t.new_island(4242)
			Residents.debug_add("bird")
			_chickens(animals, 0)
			for p in Residents.people():  # the collector sleeps, so only the chickens differ between these rows
				Residents.debug_bed(p)
		"coop, 3 chickens":
			_chickens(animals, 3)
		"coop, 8 chickens":
			_chickens(animals, 8)
		"8 chickens asleep":
			animals.debug_bed_all()


func _scenario(t: Terrarium, label: String, motion: int, hour: float) -> void:
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(hour)
	TimeSystem.speed_index = 0
	TimeSystem.frozen = true
	_setup(t, label)
	await get_tree().create_timer(SETTLE).timeout
	_sum = 0.0
	_measuring = true
	var t0 := Time.get_ticks_msec()
	await get_tree().create_timer(MEASURE).timeout
	_measuring = false
	if _hop_timer != null:
		_hop_timer.queue_free()
		_hop_timer = null
	var wall := (Time.get_ticks_msec() - t0) / 1000.0
	var ms_per_s := _sum * 1000.0 / wall
	_rows.append({"label": label, "motion": motion, "ms": ms_per_s})
	print("  %-22s motion %d  %.3f ms of script per real second" % [label, motion, ms_per_s])


func _find(label: String, motion: int) -> float:
	for r in _rows:
		if r["label"] == label and r["motion"] == motion:
			return float(r["ms"])
	return -1.0


func _report(has_animals: bool) -> void:
	print("\n== script cost per real second (ms) - lower is better; drawing is not included ==")
	for motion in [0, 2]:
		print("-- motion %s" % ("Full" if motion == 0 else "Off (reduce motion)"))
		for r in _rows:
			if r["motion"] == motion:
				print("   %-22s %.3f" % [r["label"], r["ms"]])
		var awake := _find("6 residents awake", motion)
		var asleep := _find("6 residents asleep", motion)
		print("   per resident asleep vs awake: %.3f ms (6 residents: %.3f -> %.3f)" % [(asleep - awake) / 6.0, awake, asleep])
		if has_animals:
			var c0 := _find("coop, 0 chickens", motion)
			var c8 := _find("coop, 8 chickens", motion)
			var z8 := _find("8 chickens asleep", motion)
			print("   cost per chicken awake:  %.3f ms" % ((c8 - c0) / 8.0))
			print("   cost per chicken asleep: %.3f ms" % ((z8 - c0) / 8.0))
