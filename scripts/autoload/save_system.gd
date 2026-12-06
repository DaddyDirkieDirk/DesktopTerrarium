extends Node
## One JSON save file holding the island, time and journal.
##
## Format version history (Tuning.SAVE_VERSION):
##   1  hand-placed terrarium (no seed, no decorations)
##   2  seeded island with decorations, spawn counters and a `saved_at` timestamp
##   3  bigger island (12x12 grid); older islands are regenerated
## Older saves are archived next to the save file; the journal and clock carry
## over, the island is regenerated. Saves from a newer game are archived and ignored.

const PATH := "user://terrarium_save.json"

var terrarium: Terrarium
## Where the save lives. Tests point this somewhere else so they never touch a real save.
var path := PATH
var window_pos: Variant = null  # [x, y] from the save file, if any
var saved_at := 0.0  # unix time of the last save, for offline progress
## A message for the player after loading (migration, corrupt file). Empty if none.
var notice := ""

var _timer: Timer


func _ready() -> void:
	_timer = Timer.new()
	_timer.wait_time = Tuning.AUTOSAVE_INTERVAL
	_timer.autostart = true
	_timer.timeout.connect(save_game)
	add_child(_timer)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()


func save_game() -> bool:
	if terrarium == null:
		return false
	var data := {
		"version": Tuning.SAVE_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"time": TimeSystem.get_state(),
		"journal": Journal.get_state(),
		"inventory": Inventory.get_state(),
		"terrarium": terrarium.get_state(),
		"window_pos": [get_window().position.x, get_window().position.y],
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("Could not write save file: %s" % error_string(FileAccess.get_open_error()))
		return false
	f.store_string(JSON.stringify(data, "\t"))
	return true


## Returns true if an island was loaded. False means the caller should generate
## a new one; check `notice` for something to tell the player.
func load_game() -> bool:
	notice = ""
	if terrarium == null or not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var json := JSON.new()  # parse() returns an error code instead of logging one
	var parse_ok := json.parse(f.get_as_text()) == OK
	f.close()
	var parsed: Variant = json.data if parse_ok else null
	if typeof(parsed) != TYPE_DICTIONARY:
		var kept := _archive("corrupt")
		notice = "The save file was unreadable, so a new island was made. The old file was kept as %s." % kept
		return false

	window_pos = parsed.get("window_pos")
	var version := int(parsed.get("version", 1))
	if version > Tuning.SAVE_VERSION:
		var kept := _archive("newer-v%d" % version)
		notice = "That save is from a newer version of the game, so it was set aside as %s. Started a new island." % kept
		return false
	if version < Tuning.SAVE_VERSION:
		var kept := _archive("v%d" % version)
		TimeSystem.set_state(parsed.get("time", {}))
		Journal.set_state(parsed.get("journal", []))
		Inventory.set_state(parsed.get("inventory", {}))
		notice = "The game was updated: your journal was kept and the island was regenerated. Your old save is archived as %s." % kept
		return false

	saved_at = float(parsed.get("saved_at", 0.0))
	TimeSystem.set_state(parsed.get("time", {}))
	Journal.set_state(parsed.get("journal", []))
	Inventory.set_state(parsed.get("inventory", {}))
	terrarium.set_state(parsed.get("terrarium", {}))
	return true


## Copies the current save to terrarium_save.<tag>.bak.json and returns its file name.
func _archive(tag: String) -> String:
	var file_name := "terrarium_save.%s.bak.json" % tag
	DirAccess.copy_absolute(
		ProjectSettings.globalize_path(path),
		ProjectSettings.globalize_path(path.get_base_dir().path_join(file_name)))
	return file_name
