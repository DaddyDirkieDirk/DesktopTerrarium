extends Node
## Checks the F10 debug panel fits the smallest window (400x336 at 1x): every tab's minimum width must fit inside the window with the panel's
## padding, so nothing is cut off sideways (rows wrap; the panel scrolls vertically). Never touches your save.
## Run: godot --headless --path . res://tools/check_debug_panel.tscn

const TEST_SAVE := "user://check_debug_panel_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _find(n: Node) -> DebugPanel:
	if n is DebugPanel:
		return n
	for c in n.get_children():
		var r := _find(c)
		if r != null:
			return r
	return null


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Visits.enabled = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main.get_node("Terrarium").new_island(4242)
	var panel := _find(main.get_node("HUD"))
	_expect(panel != null, "the debug panel exists")
	panel.visible = true
	await get_tree().process_frame
	await get_tree().process_frame
	var tabs: TabContainer = null
	for c in panel.find_children("*", "TabContainer", true, false):
		tabs = c
	_expect(tabs != null and tabs.get_tab_count() >= 5, "the panel is organised in tabs")
	var limit := 400.0 - 2.0 * 12.0 - 24.0  # window minus margins and panel padding
	for i in tabs.get_tab_count():
		var tab := tabs.get_tab_control(i)
		var w := tab.get_combined_minimum_size().x
		print("tab %s: min width %.0f, min height %.0f" % [tab.name, w, tab.get_combined_minimum_size().y])
		if w > limit:
			for ch in tab.get_children():
				if (ch as Control).get_combined_minimum_size().x > limit:
					print("  wide child: ", ch.get_class(), " ", ch.name, " ", (ch as Control).get_combined_minimum_size().x)
		_expect(w <= limit, "tab %s fits the 1x window width (%.0f <= %.0f)" % [tab.name, w, limit])
	print("check_debug_panel: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)
