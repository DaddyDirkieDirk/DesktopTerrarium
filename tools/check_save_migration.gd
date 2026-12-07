extends Node
## Checks the version 4 -> 5 save migration and the version 5 round trip, using a made-up save file.
## Run: open tools/check_save_migration.tscn and press F6, or
##     godot --path . res://tools/check_save_migration.tscn
## It NEVER touches your real save: SaveSystem.path is redirected to a test file BEFORE the game scene
## exists, every file it creates is deleted at the end, and nothing is saved on the way out.

const TEST_SAVE := "user://migration_test_save.json"
const TEST_FILES := ["migration_test_save.json", "migration_test_save.v4.bak.json",
	"migration_test_save.newer-v99.bak.json", "migration_test_save.corrupt.bak.json"]

var _fails := 0
var _plant_id := ""


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Visits.enabled = false
	_clean()
	for sp in Content.sorted_species():
		if sp.kind == SpeciesData.Kind.PLANT and sp.starter:
			_plant_id = sp.id
			break
	var placed := _write_v4()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")

	# --- the v4 save loads and is migrated
	_check("notice mentions the plots", SaveSystem.notice.contains("home plot"), SaveSystem.notice)
	_check("old save archived as v4", FileAccess.file_exists("user://migration_test_save.v4.bak.json"))
	_check("fish kept", Inventory.get_amount("fish") == 42, str(Inventory.get_amount("fish")))
	_check("flour dropped", Inventory.get_amount("flour") == 0)
	_check("home plot exists", t.map.home_cell != IslandMap.NO_CELL)
	_check("dock exists", t.map.pier_cell != IslandMap.NO_CELL)
	_check("home building starts as a tent", Home.stage == "tent" and Home.building == "")
	_check("clock kept", TimeSystem.day_count == 5, str(TimeSystem.day_count))
	var on_reserved := 0
	for c in t.plants:
		if t.is_reserved(c) or t.blocked.has(c):
			on_reserved += 1
	_check("no plant on a reserved cell", on_reserved == 0, str(on_reserved))
	_check("every plant is kept or counted as dropped",
		t.plants.size() + int(t.last_load["dropped"]) == placed,
		"%d kept + %d dropped vs %d placed" % [t.plants.size(), int(t.last_load["dropped"]), placed])
	_check("cat is a registered resident", t.cat != null and Residents.members.has(t.cat))
	_check("cat's mood carried over", t.cat != null and absf(t.cat.mood - 0.9) < 0.01,
		str(t.cat.mood if t.cat != null else -1.0))

	# --- the migrated game saves as version 5 and loads back unchanged
	await get_tree().process_frame  # the deferred save after migration
	_check("saved without errors", SaveSystem.save_game())
	var d := _read()
	_check("saved as version 5", int(d.get("version", 0)) == 5, str(d.get("version")))
	_check("cat saved under residents", not (d.get("residents", {}) as Dictionary).get("cat", {}).is_empty())
	_check("terrarium no longer holds the cat", not (d.get("terrarium", {}) as Dictionary).has("cat"))
	_check("no windmill in the save", not (d.get("terrarium", {}) as Dictionary).has("windmill"))
	_check("home saved", (d.get("home", {}) as Dictionary).get("stage", "") == "tent")
	var plants_before := t.plants.size()
	var mood_before := t.cat.mood
	SaveSystem.notice = "x"
	_check("version 5 loads", SaveSystem.load_game())
	_check("no migration message the second time", SaveSystem.notice == "", SaveSystem.notice)
	_check("same plants after the round trip", t.plants.size() == plants_before,
		"%d vs %d" % [t.plants.size(), plants_before])
	_check("same cat mood after the round trip", absf(t.cat.mood - mood_before) < 0.01)

	# --- a save from a newer game and a corrupt file are set aside
	var f := FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 99}))
	f.close()
	_check("newer save is refused", not SaveSystem.load_game())
	_check("newer save archived", FileAccess.file_exists("user://migration_test_save.newer-v99.bak.json"))
	f = FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	f.store_string("{ not json")
	f.close()
	_check("corrupt save is refused", not SaveSystem.load_game())
	_check("corrupt save archived", FileAccess.file_exists("user://migration_test_save.corrupt.bak.json"))

	print("check_save_migration: %s (%d failed)" % ["OK" if _fails == 0 else "FAILED", _fails])
	SaveSystem.terrarium = null  # nothing may save on the way out
	_clean()
	get_tree().quit(1 if _fails > 0 else 0)


func _check(what: String, ok: bool, detail := "") -> void:
	if ok:
		print("  ok   ", what)
	else:
		_fails += 1
		print("  FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


func _read() -> Dictionary:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(TEST_SAVE)) == OK and json.data is Dictionary:
		return json.data
	return {}


func _clean() -> void:
	for n in TEST_FILES:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://" + n))


## A plain block of land with no plots, a plant on every other cell, a windmill and flour: what a
## version 4 save looks like. Returns how many plants it holds.
func _write_v4() -> int:
	var mask := PackedByteArray()
	mask.resize(Tuning.GRID * Tuning.GRID)
	for y in range(2, 14):
		for x in range(2, 14):
			mask[y * Tuning.GRID + x] = 1
	var ents := []
	for y in range(2, 14):
		for x in range(2, 14):
			if (x + y) % 2 == 0:
				ents.append({"s": _plant_id, "c": [x, y], "st": {}})
	var data := {
		"version": 4,
		"saved_at": Time.get_unix_time_from_system(),
		"time": {"day_fraction": 0.6, "day_count": 5, "speed_index": 0, "lamp": 0.4},
		"journal": [],
		"inventory": {"amounts": {"fish": 42, "flour": 7}, "caught": {}},
		"terrarium": {
			"seed": 123, "land": IslandShape.encode(mask), "spawn_counter": 0, "spawn_timer": 0.0,
			"creature_timer": 0.0, "entities": ents, "decor": [], "combo_progress": {},
			"windmill": 2, "cat": {"x": 0.0, "y": 0.0, "mood": 0.9, "stamina": 0.3},
		},
		"window_pos": [100, 100],
	}
	var f := FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	return ents.size()
