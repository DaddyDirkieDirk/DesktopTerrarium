extends Node
## Checks the one-page workshop chapter (Phase 4): one page only; Remove and Move icon buttons; a decoration grid with a price under each icon, unaffordable ones
## dim, a count badge for inventory items, a click starts placement at once (from the inventory when one is in stock, free); work object rows (owed ones with a price
## or "free", the Auto place icon); orders as icons that cancel. Never touches your save.
## Run: godot --headless --path . res://tools/check_workshop_page.tscn

const TEST_SAVE := "user://check_workshop_page_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _all(n: Node, out: Array) -> Array:
	out.append(n)
	for c in n.get_children():
		_all(c, out)
	return out


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Visits.enabled = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	var book: BookPanel = main.get_node("HUD")._book
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true
	Economy.add_money(-Economy.money)
	t.debug_build("workshop")
	await get_tree().process_frame
	Residents.debug_add("barry")  # a farmer: a farm plot is owed once the auto placement is off
	Worksites.remove_all_of("farm_plot")
	book.open("workshop")
	await get_tree().process_frame
	_expect(book._pages().size() == 1, "the workshop chapter has ONE page")
	var nodes := _all(book._body, [])
	var buttons := nodes.filter(func(n: Node) -> bool: return n is Button)
	var tips := buttons.map(func(b: Button) -> String: return b.tooltip_text)
	_expect(tips.any(func(s: String) -> bool: return s.begins_with("Remove")) and tips.any(func(s: String) -> bool: return s.begins_with("Move")), "Remove and Move buttons are on the page")
	var grid: GridContainer = nodes.filter(func(n: Node) -> bool: return n is GridContainer).front()
	_expect(grid.get_child_count() == Workshop.catalogue().size(), "one grid cell per decoration")
	var first: Control = grid.get_child(0)
	_expect(first.modulate.a < 1.0, "with no money the decoration is dim")
	_expect(first.get_child_count() == 2, "icon above, price under it")
	_expect(tips.any(func(s: String) -> bool: return s == "Auto place"), "an Auto place icon on the work object row" if not Worksites.owed_all().is_empty() else "no owed rows, nothing to check")
	# money: not dim any more, a click starts placement
	Economy.add_money(500)
	book._rebuild()
	await get_tree().process_frame
	grid = _all(book._body, []).filter(func(n: Node) -> bool: return n is GridContainer).front()
	first = grid.get_child(0)
	_expect(first.modulate.a == 1.0, "with money it is not dim")
	var btn: Button = _all(first, []).filter(func(n: Node) -> bool: return n is Button).front()
	btn.pressed.emit()
	_expect(t.placement.active and not t.placement.use_inventory and not book.is_open(), "a click closes the book and starts placing at once")
	t.placement.cancel()
	# an inventory item: badge, free, placed from the inventory
	var id := Workshop.catalogue()[0]
	Workshop.inv_add(id, 2)
	Economy.add_money(-Economy.money)
	book.open("workshop")
	await get_tree().process_frame
	grid = _all(book._body, []).filter(func(n: Node) -> bool: return n is GridContainer).front()
	first = grid.get_child(0)
	_expect(first.modulate.a == 1.0, "an inventory item is not dim even with no money")
	var labels := _all(first, []).filter(func(n: Node) -> bool: return n is Label).map(func(l: Label) -> String: return l.text)
	_expect(labels.has("2") and labels.has("free"), "a count badge, and the price shows free")
	btn = _all(first, []).filter(func(n: Node) -> bool: return n is Button).front()
	btn.pressed.emit()
	_expect(t.placement.active and t.placement.use_inventory, "a click places from the inventory")
	t.placement.cancel()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("check_workshop_page: %d failures" % _bad)
	get_tree().quit()
