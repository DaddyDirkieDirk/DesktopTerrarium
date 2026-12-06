extends Node
## One JSON save file holding the terrarium, time and journal.
## Saves on exit and every AUTOSAVE_INTERVAL seconds.

const PATH := "user://terrarium_save.json"
const AUTOSAVE_INTERVAL := 30.0

var terrarium: Terrarium
var window_pos: Variant = null  # [x, y] from the save file, if any
var _since_save := 0.0


func _process(delta: float) -> void:
	_since_save += delta
	if _since_save >= AUTOSAVE_INTERVAL:
		save_game()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()


func save_game() -> bool:
	_since_save = 0.0
	if terrarium == null:
		return false
	var data := {
		"version": 1,
		"time": TimeSystem.get_state(),
		"journal": Journal.get_state(),
		"terrarium": terrarium.get_state(),
		"window_pos": [get_window().position.x, get_window().position.y],
	}
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		push_warning("Could not write save file: %s" % error_string(FileAccess.get_open_error()))
		return false
	f.store_string(JSON.stringify(data, "\t"))
	return true


func load_game() -> bool:
	if terrarium == null or not FileAccess.file_exists(PATH):
		return false
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Save file is corrupt; starting fresh.")
		return false
	window_pos = parsed.get("window_pos")
	TimeSystem.set_state(parsed.get("time", {}))
	Journal.set_state(parsed.get("journal", []))
	terrarium.set_state(parsed.get("terrarium", {}))
	return true
