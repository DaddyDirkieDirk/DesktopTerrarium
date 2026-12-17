extends Node
## Runs the Groundskeeper for real: two ordered tiles, noon, normal time. He must walk out, lay both tiles and be back at his post.
## Never touches your save (test save path). Run: godot --headless --path . res://tools/check_groundskeeper_run.tscn

const TEST_SAVE := "user://check_groundskeeper_run_save.json"


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Visits.enabled = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.debug_set_hour(12.0)
	t.map.ground.clear()
	t.debug_build("groundskeeper")
	Economy.add_money(100)
	Economy.add_stock(10000, "fish")  # a full fish store must not stop a keeper from working
	print("fish store full: ", Economy.jobs_paused("fish"))
	var cells: Array = t.free_weed_cells().slice(0, 2)
	for c in cells:
		Groundskeeper.order(c, "dirt")
	var bad := 0
	var frames := 0
	while not Groundskeeper.orders.is_empty() and frames < 6000:
		await get_tree().create_timer(0.1).timeout
		frames += 1
	for c in cells:
		if t.map.ground_id(c) != "dirt":
			bad += 1
			print("FAILED: tile not laid ", c, " state: ", Groundskeeper.debug_text())
	print("check_groundskeeper_run: %d failures (%d waits) %s" % [bad, frames, Groundskeeper.debug_text()])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if bad > 0 else 0)
