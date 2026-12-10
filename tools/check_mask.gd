extends Node
## Checks the click-through shape refresh and the save version: the shape is rebuilt when a worksite is placed or removed (and not
## while nothing changes), it includes the objects' canvases, and an older save is refused with a message and a fresh game.
## Uses test save paths, never your save. Run: godot --path . res://tools/check_mask.tscn

const TEST_SAVE := "user://check_mask_save.json"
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
	t.new_island(4242)
	TimeSystem.frozen = true
	var dm: Node = get_tree().get_first_node_in_group("desktop_mode")
	_expect(dm != null, "desktop mode is in the group")
	if dm != null:
		await _mask(t, dm)
	_save_version(t)
	print("check_mask: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _mask(t: Terrarium, dm: Node) -> void:
	dm.apply(true)
	await _wait(0.6)
	var n0: int = dm.rebuild_count
	await _wait(0.8)
	_expect(dm.rebuild_count == n0, "no rebuild while nothing changes")
	Worksites.debug_place_all()
	await _wait(0.6)
	_expect(dm.rebuild_count > n0, "placing worksites rebuilds the shape")
	var rects := Worksites.mask_rects()
	_expect(rects.size() >= 3, "objects give canvas rects (%d)" % rects.size())
	_expect(dm.rect_count == rects.size(), "all rects were merged (%d of %d)" % [dm.rect_count, rects.size()])
	_expect(dm.last_rebuild_usec < 20000, "rebuild is cheap (%d us)" % dm.last_rebuild_usec)
	for r in rects:
		var centre: Vector2 = t.to_global(r.get_center())
		_expect(Geometry2D.is_point_in_polygon(centre * Vector2(get_window().size) / Vector2(get_window().content_scale_size), dm._last_poly) or dm._last_poly.is_empty(),
				"the canvas of an object is inside the clickable shape")
	var n1: int = dm.rebuild_count
	Worksites.debug_remove_all()
	await _wait(0.6)
	_expect(dm.rebuild_count > n1, "removing a worksite rebuilds the shape")
	dm.toggle_mask_debug()
	await _wait(0.3)
	dm.toggle_mask_debug()


func _save_version(t: Terrarium) -> void:
	_expect(Tuning.SAVE_VERSION >= 9, "save version bumped")
	_expect(SaveSystem.save_game() and SaveSystem.load_game() and SaveSystem.notice == "", "a current save loads")
	var f := FileAccess.open(TEST_SAVE, FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	data["version"] = Tuning.SAVE_VERSION - 1
	var w := FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	w.store_string(JSON.stringify(data))
	w.close()
	_expect(not SaveSystem.load_game(), "an older save is not loaded")
	_expect(SaveSystem.notice.contains("older version"), "and says why")
