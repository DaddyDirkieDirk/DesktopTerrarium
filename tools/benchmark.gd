extends Node
## Idle-cost benchmark. Runs the real game scene on a fixed seed, once in normal motion and once
## with "reduce motion" (Off), and prints a table of what a desktop sticker costs while nobody
## touches it. It NEVER touches your save: the save path and the settings are redirected first.
##
## Run it from the Godot editor (open tools/benchmark.tscn, press F6), or:
##     godot --path . res://tools/benchmark.tscn -- label=before
## The results are printed and also written to user://benchmark_<label>.txt.
## The honest CPU proxy here is "frames drawn per second": with a transparent window every drawn
## frame costs about the same, and the game draws only when something changed.

const SEED := 4242
const WARMUP := 3.0
const MEASURE := 20.0
const MODES := [["normal", 0], ["reduce-motion", 2]]
const TEST_SAVE := "user://benchmark_save.json"

var _label := "run"
var _force := ""
var _rows := PackedStringArray()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("label="):
			_label = a.substr(6)
		if a == "weather_off":
			Settings.weather_on = false  # Phase 9: weather cost comparison
		if a == "rain" or a == "snow":
			_force = a
	SaveSystem.path = TEST_SAVE  # before the game scene exists: it loads and autosaves from here
	Visits.enabled = false  # no bus during the measurement
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main.get_node("Terrarium").new_island(SEED)
	if _force == "rain":
		Seasons.debug_set("autumn", "rain")
	elif _force == "snow":
		Seasons.debug_set("winter", "snow")
	_rows.append("| mode | frames drawn/s | frames processed/s | process ms | draw calls | objects | nodes | static MB | video MB |")
	_rows.append("|---|---|---|---|---|---|---|---|---|")
	for m in MODES:
		await _run_mode(str(m[0]), int(m[1]))
	var text := "Benchmark '%s' (seed %d, %s s per mode, godot %s)\n\n%s\n" % [
		_label, SEED, MEASURE, Engine.get_version_info()["string"], "\n".join(_rows)]
	print(text)
	var f := FileAccess.open("user://benchmark_%s.txt" % _label, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()
		print("Written to ", ProjectSettings.globalize_path("user://benchmark_%s.txt" % _label))
	SaveSystem.terrarium = null  # nothing may save on the way out
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit()


func _run_mode(name: String, motion: int) -> void:
	Settings.motion = motion  # set directly: set_motion() would write the real settings file
	Settings.changed.emit()
	await get_tree().create_timer(WARMUP).timeout
	var drawn0 := Engine.get_frames_drawn()
	var t0 := Time.get_ticks_msec()
	var samples := 0
	var proc := 0.0
	var calls := 0.0
	var objs := 0.0
	while Time.get_ticks_msec() - t0 < int(MEASURE * 1000.0):
		await get_tree().process_frame
		samples += 1
		proc += Performance.get_monitor(Performance.TIME_PROCESS)
		calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		objs += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	var secs := (Time.get_ticks_msec() - t0) / 1000.0
	var n := maxf(1.0, samples)
	_rows.append("| %s | %.1f | %.1f | %.3f | %.0f | %.0f | %d | %.1f | %.1f |" % [
		name, (Engine.get_frames_drawn() - drawn0) / secs, samples / secs, proc / n * 1000.0,
		calls / n, objs / n, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
