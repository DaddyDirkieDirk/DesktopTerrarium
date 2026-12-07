extends Node
## One JSON save file holding the island, time and journal.
##
## Format version history (Tuning.SAVE_VERSION):
##   1  hand-placed terrarium (no seed, no decorations)
##   2  seeded island with decorations, spawn counters and a `saved_at` timestamp (7x7 square)
##   3  bigger square island (12x12 grid), windmill tier (the windmill was removed later; old tiers are ignored)
##   4  irregular island: the land mask is stored (`terrarium.land`). Early builds of this format
##      still wrote version 3 together with the mask; those load as is.
##   5  the home plot and dock (every island has both; the coast may be adjusted to make room), the growing
##      home building (`home`), the bus (`visits`: next-bus timer, waiting candidate), residents
##      (`residents`: people, plus the cat's state under `residents.cat` instead of `terrarium.cat`) and
##      the day/night cycle's 20-minute day. The windmill and flour are gone.
## Saves from versions 2 and 3 are migrated: the old file is archived, the island is regenerated
## from its seed in the new shape, and plants, critters, journal, resources and the
## clock carry over. Version 1 has no seed, so only the journal, resources and clock carry over.
## A version 4 save keeps its island, plants, critters, cat, journal, resources and clock; the old file is
## archived as terrarium_save.v4.bak.json and a message says what the new plots changed.
## Saves from a newer game and unreadable files are archived and ignored.

## Edge length of the square grid each old version used (for placing plants on the new island).
const OLD_GRID := {2: 7, 3: 12}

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
		"inventory": Inventory.get_state(),
		"home": Home.get_state(),
		"visits": Visits.get_state(),
		"residents": Residents.get_state(),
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
	# Versions 2 and 3 are square islands: regenerate the island in the new shape (see _migrate).
	var island_has_mask: bool = parsed.get("terrarium", {}).has("land")
	if version < 4 and not (version == 3 and island_has_mask):
		return _migrate(parsed, version)

	# Version 4 (and a version 3 that already holds a land mask, written by that island format before
	# its version bump) is the same island, but it predates the home plot and the dock: the coast may be
	# adjusted a little to make room, plants on reserved cells are dropped, and the home building, the
	# bus, residents and the cat's place in the residents save are new. Keep the untouched file first.
	var from_old := version < Tuning.SAVE_VERSION
	var archived := _archive("v%d" % version) if from_old else ""
	saved_at = float(parsed.get("saved_at", 0.0))
	TimeSystem.set_state(parsed.get("time", {}))
	Journal.set_state(parsed.get("journal", []))
	Inventory.set_state(parsed.get("inventory", {}))
	Home.set_state(parsed.get("home", {}))
	var island: Dictionary = parsed.get("terrarium", {})
	var cat_state := Residents.saved_cat(parsed)
	if not cat_state.is_empty():
		island["cat"] = cat_state  # version 5 keeps the cat with the other residents
	terrarium.set_state(island)
	Residents.set_state(parsed.get("residents", {}), parsed.get("visits", {}).get("residents", []))
	Visits.set_state(parsed.get("visits", {}))
	if from_old:
		notice = _plots_notice(archived)
		save_game.call_deferred()  # write the new format once the window is back where it was
	return true


## The message after loading a version 4 save: what the new home plot and dock changed.
func _plots_notice(archived: String) -> String:
	var s := "The island now has a home plot at the back and a dock at the front."
	if bool(terrarium.last_load.get("coast_changed", false)):
		s += " Part of the coast was reshaped to fit them."
	var dropped := int(terrarium.last_load.get("dropped", 0))
	if dropped > 0:
		s += " %d plants or critters had to make room." % dropped
	return s + " Your old save is archived as %s." % archived


## Copies the current save to terrarium_save.<tag>.bak.json and returns its file name.
func _archive(tag: String) -> String:
	var file_name := "%s.%s.bak.json" % [path.get_file().get_basename(), tag]
	DirAccess.copy_absolute(
		ProjectSettings.globalize_path(path),
		ProjectSettings.globalize_path(path.get_base_dir().path_join(file_name)))
	return file_name


## Brings a save from an older version onto the current format. Returns true if an island was
## carried over (the caller then loads nothing more); false means a new island is needed.
func _migrate(parsed: Dictionary, version: int) -> bool:
	var archived := _archive("v%d" % version)
	TimeSystem.set_state(parsed.get("time", {}))
	Journal.set_state(parsed.get("journal", []))
	Inventory.set_state(parsed.get("inventory", {}))
	Home.set_state(parsed.get("home", {}))
	var island: Dictionary = parsed.get("terrarium", {})
	if not OLD_GRID.has(version) or not island.has("seed"):
		notice = "The game was updated: your journal, resources and clock were kept and a new island was made. Your old save is archived as %s." % archived
		return false
	saved_at = float(parsed.get("saved_at", 0.0))
	var result := terrarium.migrate_state(island, int(OLD_GRID[version]))
	notice = "The island has a new natural shape! Your %d plants (and their critters) moved over to it, and your journal and resources carried over." % int(result["kept"])
	if int(result["dropped"]) > 0:
		notice += " %d plants had no room left." % int(result["dropped"])
	notice += " The old save is archived as %s." % archived
	save_game.call_deferred()  # write the new format once the window is back where it was
	return true
