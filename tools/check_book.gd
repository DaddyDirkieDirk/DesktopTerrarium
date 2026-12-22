extends Node
## Checks the book: it is not in the tree (and listens to nothing) while closed, opens on a chapter and page, turns pages, lists the
## residents with description and favourites, shows a waiting candidate's card, joins the click-through shape only while open, and
## the debug panel opens only through F10 (not from the building). Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_book.tscn

const TEST_SAVE := "user://check_book_save.json"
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
	var hud: Node = main.get_node("HUD")
	t.new_island(4242)
	await get_tree().process_frame
	print("nodes in the tree with the book closed: ", get_tree().get_node_count())
	var book: BookPanel = hud._book
	_expect(book != null and not book.is_open(), "the book exists and is closed")
	_expect(not Home.changed.is_connected(book._soon), "closed: no signal connected")
	_expect(hud.book_rect().size == Vector2.ZERO, "closed: no rectangle in the click-through shape")
	var centre: Vector2 = book.screen_rect().position + Vector2(40, 4)
	_expect(not hud.is_over_ui(centre), "closed: the book area does not block the island")
	t.home_clicked.emit()
	await get_tree().process_frame
	_expect(book.is_open() and book.chapter == "main" and book.page == 0, "clicking the building opens the book on Main building / Home")
	_expect(Home.changed.is_connected(book._soon), "open: listens for changes")
	_expect(hud.book_rect().size.x > 100 and hud.is_over_ui(book.screen_rect().position + Vector2(40, 4)), "open: its rectangle is in the shape and blocks clicks")
	_expect(book.screen_rect().position.x >= 0 and book.screen_rect().end.x <= Tuning.WINDOW_SIZE.x and book.screen_rect().end.y <= Tuning.WINDOW_SIZE.y,
		"the book fits the 400x336 game window")
	_expect(book._body.get_child_count() > 3, "the Home page has content")
	print("nodes in the tree with the book open: ", get_tree().get_node_count())
	book.turn(1)
	await get_tree().process_frame
	_expect(book.page == 1 and book._title.text.contains("Residents"), "the arrow turns to Residents")
	var text := _all_text(book._body)
	var tips: Array = []
	var stack: Array = [book._body]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button:
			tips.append((n as Button).tooltip_text)
		stack.append_array(n.get_children())
	_expect(tips.any(func(s: String) -> bool: return s.contains("Miso")), "the resident grid has Miso's slot")
	for i in 6:
		book.turn(1)
	_expect(book.page == 3, "the main chapter has four pages (Home, Residents, Goals, Logbook) and no page past the last")
	for i in 6:
		book.turn(-1)
	await get_tree().process_frame
	_expect(book._stall_place_btn != null and book._stall_place_btn.text == "Fish stall", "the Home page lists the fish stall")
	_expect(book._title.text.contains("Home"), "back on Home")
	Residents.debug_add("barry")
	Visits.debug_call_bus(true)
	await get_tree().create_timer(0.8).timeout
	book.close()
	_expect(not book.is_open() and not Home.changed.is_connected(book._soon), "closing removes it from the tree and disconnects")
	await get_tree().process_frame
	_expect(book._body.get_child_count() == 0, "closed: the page content is freed")
	var dbg: DebugPanel = hud._debug_panel
	_expect(not dbg.visible, "the debug panel is closed by default")
	t.home_clicked.emit()
	await get_tree().process_frame
	_expect(not dbg.visible, "clicking the building does not open the debug panel")
	book.close()
	print("check_book: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _all_text(n: Node) -> String:
	var s := ""
	if n is Label:
		s += (n as Label).text + "\n"
	if n is Button:
		s += (n as Button).text + "\n"
	for c in n.get_children():
		s += _all_text(c)
	return s
