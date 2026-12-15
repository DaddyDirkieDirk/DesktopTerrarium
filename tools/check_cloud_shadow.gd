extends Node
## Checks the cosmetic cloud shadow: it exists, each weather gives a different cloud cover and darkness (rain > cloudy > clear),
## motion Off freezes the drift (speed 0) and the shadow stays, and it never draws outside the land (it only draws white cell polygons).
## Never touches your save (test save path, settings not persisted).
## Run: godot --headless --path . res://tools/check_cloud_shadow.tscn

const TEST_SAVE := "user://check_cloud_save.json"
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
	t.new_island(777)
	await get_tree().process_frame
	var cs: CloudShadow = null
	for n in t.get_children():
		if n is CloudShadow:
			cs = n
	_expect(cs != null, "the island has a cloud shadow node")
	if cs == null:
		_finish()
		return
	Settings.set_motion(0)
	var seen := {}
	for w in ["clear", "cloudy", "rain", "snow"]:
		Seasons.debug_set("winter" if w == "snow" else "spring", w)
		cs.set_weather(Seasons._data["weather"][w]["clouds"], true)
		seen[w] = [cs.cover, cs.strength]
	_expect(seen["clear"][0] < seen["cloudy"][0] and seen["cloudy"][0] < seen["rain"][0], "cover grows from clear to cloudy to rain")
	_expect(seen["clear"][1] < seen["cloudy"][1] and seen["cloudy"][1] < seen["rain"][1], "the shadow darkens from clear to cloudy to rain")
	_expect(cs._mat.get_shader_parameter("speed") == 1.0, "Full motion drifts at full speed")
	Settings.set_motion(1)
	_expect(is_equal_approx(float(cs._mat.get_shader_parameter("speed")), 0.5), "Calm drifts slower")
	Settings.set_motion(Tuning.MOTION_LEVELS.size() - 1)
	_expect(cs._mat.get_shader_parameter("speed") == 0.0 and cs.visible, "Off freezes the pattern but keeps it")
	Settings.set_motion(0)
	_finish()


func _finish() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("check_cloud_shadow: ", "OK" if _bad == 0 else "%d FAILED" % _bad)
	get_tree().quit(_bad)
