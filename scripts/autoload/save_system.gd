extends Node
## One JSON save file holding the island, time, residents, building and economy.
##
## `bottles` (message in a bottle) and `pets` are optional too.
## `chronicle` (goals, counters, logbook) was added without a version bump: it is optional, a save without it loads fine.
## Format version history (Tuning.SAVE_VERSION). Older saves are NOT converted: loading one shows a message
## and starts a fresh game (the file is replaced by the next save).
##  17  `workshop.inventory` {decoration id: count}: decorations taken down with Remove mode (or bought and not yet placed) wait there.
##  16  `hints_seen` (the onboarding hints already shown) is part of the save.
##   9  sleep: per-resident bed/wake offsets; `animals` {list, homes}; worksite state for coops (eggs, chickens),
##      mushroom logs and campfires; visits remember when a candidate arrived. (No conversion from 8 or older.)
##   6  the single economy: `economy` {stock, money} replaces `inventory`; people have a `look` and a pool
##      entry id (`archetype`); no fish species, no resource costs.
##   5  and older: not loadable any more.
## Saves from a newer game and unreadable files are archived and ignored.


const PATH := "user://terrarium_save.json"

var terrarium: Terrarium
## Where the save lives. Tests point this somewhere else so they never touch a real save.
var path := PATH
var window_pos: Variant = null  # [x, y] from the save file, if any
var saved_at := 0.0  # unix time of the last save, for offline progress
## A message for the player after loading (old save, corrupt file). Empty if none.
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


## While true (the F8 island preview), nothing is written, so a throwaway island never replaces the save.
var saving_disabled := false


func save_game() -> bool:
	if terrarium == null or saving_disabled:
		return false
	var data := {
		"version": Tuning.SAVE_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"time": TimeSystem.get_state(),
		"journal": Journal.get_state(),
		"economy": Economy.get_state(),
		"home": Home.get_state(),
		"visits": Visits.get_state(),
		"residents": Residents.get_state(),
		"animals": Animals.get_state(),
		"kiosk": Kiosk.get_state(),
		"workshop": Workshop.get_state(),
		"groundskeeper": Groundskeeper.get_state(),
		"restaurant": Restaurant.get_state(),
		"chronicle": Chronicle.get_state(),
		"bottles": Bottles.get_state(),
		"pets": Pets.get_state(),
		"hints_seen": Settings.hints_seen.duplicate(),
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
	# Saves from an older version are not converted (and not kept): say so and start a fresh game. The
	# unreadable-file and newer-version cases above archive the file; this one is simply replaced by the next save.
	if version < Tuning.SAVE_VERSION:
		notice = "That save is from an older version of the game and cannot be loaded, so a new game was started."
		return false
	saved_at = float(parsed.get("saved_at", 0.0))
	TimeSystem.set_state(parsed.get("time", {}))
	Journal.set_state(parsed.get("journal", []))
	Home.set_state(parsed.get("home", {}))
	Economy.set_state(parsed.get("economy", {}))  # after Home: the building's stage sets the store's cap
	var island: Dictionary = parsed.get("terrarium", {})
	terrarium.set_state(island)
	Residents.set_state(parsed.get("residents", {}))
	Residents.ensure_starter()
	Animals.set_state(parsed.get("animals", {}))
	Pets.set_state(parsed.get("pets", {}))  # optional key, after Animals (which clears the island's animals)
	Visits.set_state(parsed.get("visits", {}))
	Kiosk.set_state(parsed.get("kiosk", {}))
	Kiosk.after_load()
	Workshop.set_state(parsed.get("workshop", {}))
	Workshop.after_load()
	Groundskeeper.set_state(parsed.get("groundskeeper", {}))
	Restaurant.set_state(parsed.get("restaurant", {}))
	Chronicle.set_state(parsed.get("chronicle", {}))  # optional key: older saves start with empty counters
	Groundskeeper.after_load()
	Restaurant.after_load()
	Bottles.set_state(parsed.get("bottles", {}))  # optional key, after everything that stands on the island
	Settings.hints_seen = Array(parsed.get("hints_seen", []))
	return true


## Copies the current save to terrarium_save.<tag>.bak.json and returns its file name.
func _archive(tag: String) -> String:
	var file_name := "%s.%s.bak.json" % [path.get_file().get_basename(), tag]
	DirAccess.copy_absolute(
		ProjectSettings.globalize_path(path),
		ProjectSettings.globalize_path(path.get_base_dir().path_join(file_name)))
	return file_name


