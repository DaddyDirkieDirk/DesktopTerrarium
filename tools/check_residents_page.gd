extends Node
## Checks the Residents page (Phase 5): a grid of portrait slots (one per resident, free places as silhouettes up to the cap, building residents left out), badges (needs a
## work object, new arrival; two at most), the waiting arrival in the same grid with its own frame, the detail card (job, three favourite icons, description, Back), Ask to
## leave with its confirmation, Invite and Decline from the card, and drag scrolling on the page. Never touches your save.
## Run: godot --headless --path . res://tools/check_residents_page.tscn

const TEST_SAVE := "user://check_residents_page_save.json"
var _bad := 0
var _book: BookPanel


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _all(n: Node, out: Array) -> Array:
	out.append(n)
	for c in n.get_children():
		_all(c, out)
	return out


func _grid() -> GridContainer:
	var g: Array = _all(_book._body, []).filter(func(n: Node) -> bool: return n is GridContainer)
	return g.front() if not g.is_empty() else null


func _buttons() -> Array:
	return _all(_book._body, []).filter(func(n: Node) -> bool: return n is Button)


func _find(text: String) -> Button:
	for b in _buttons():
		if (b as Button).text == text:
			return b
	return null


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Visits.enabled = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	_book = main.get_node("HUD")._book
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true
	t.debug_build("market_stall")  # Dirk: a building resident, never in the grid
	await get_tree().process_frame
	_book.open("main", "residents")
	await get_tree().process_frame
	var cap := Home.resident_cap()
	var g := _grid()
	_expect(g != null and g.columns == BookPanel.GRID_COLUMNS, "the page has a grid")
	_expect(g.get_child_count() == cap, "the grid shows one slot per place (%d)" % cap)
	var empties: Array = g.get_children().filter(func(n: Node) -> bool: return n is TextureRect)
	_expect(empties.size() == cap - Residents.resident_count(), "free places are silhouettes")
	_expect(Residents.resident_count() == 1, "only Miso counts, not Dirk")
	_expect(BookPanel.GRID_COLUMNS * 2 >= Tuning.MAX_RESIDENTS, "a 4 x 2 grid holds the largest resident count")

	# a farmer who needs a plot: the work badge; a new arrival: the new badge
	Worksites.auto_place_on_move_in = false
	Residents.debug_add("barry")
	Worksites.remove_all_of("farm_plot")
	await get_tree().process_frame
	_book._rebuild()
	await get_tree().process_frame
	g = _grid()
	var barry_slot: Control = null
	for s in g.get_children():
		for b in _all(s, []):
			if b is Button and (b as Button).tooltip_text == "Barry":
				barry_slot = s
	_expect(barry_slot != null, "Barry has a slot")
	var badges := _all(barry_slot, []).filter(func(n: Node) -> bool: return n is TextureRect and (n as TextureRect).texture != null and (n as TextureRect).texture.get_width() == 8)
	_expect(badges.size() >= 1 and badges.size() <= 2, "at most two badges")

	# the card
	var btn: Button = _all(barry_slot, []).filter(func(n: Node) -> bool: return n is Button).front()
	btn.pressed.emit()
	await get_tree().process_frame
	_expect(_grid() == null and _find("< Back") != null, "a click opens the card with a Back button")
	_expect(not Workshop.exists() and _find("Place farm plot") == null, "without a workshop there is no Place button")
	var tips := _all(_book._body, []).filter(func(n: Node) -> bool: return n is TextureRect).map(func(r: TextureRect) -> String: return r.tooltip_text).filter(func(s: String) -> bool: return s != "")
	_expect(tips.size() == 3, "three favourite activity icons with names on hover")
	_expect(_find("Ask to leave") != null, "Ask to leave is on the card")
	_find("Ask to leave").pressed.emit()
	await get_tree().process_frame
	_expect(_find("Sure?") != null, "it asks for confirmation")
	_find("< Back").pressed.emit()
	await get_tree().process_frame
	_expect(_grid() != null, "Back returns to the grid")

	# the waiting arrival
	var rng := RandomNumberGenerator.new()
	var arch := Residents.pick_candidate(rng)  # a waiting arrival, made directly (the bus has its own timing)
	if arch != "":
		var v: Person = Visits._spawn(Residents.entry_name(arch), 0.5, t.map.anchor(Visits.door_cell()), Person.Role.CANDIDATE)
		v.archetype = arch
		Visits.candidate_node = v
	if Visits.candidate_node != null:
		_book._rebuild()
		await get_tree().process_frame
		g = _grid()
		_expect(g.get_child_count() >= cap, "the arrival has a slot in the same grid")
		_book.show_detail("cand")
		await get_tree().process_frame
		_expect((_find("Invite") != null or _find("Invite (someone moves out)") != null) and _find("Decline") != null, "the arrival's card has Invite and Decline")
		_find("Decline").pressed.emit()
		await get_tree().process_frame
		_book._rebuild()
		await get_tree().process_frame
		_expect(_grid() != null, "after Decline the grid is back")
	else:
		print("(no arrival came in this run; the arrival part was skipped)")

	# scrolling
	var sc := _book._scroll
	_expect(sc.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "the page scrolls vertically only")
	_expect(sc.gui_input.is_connected(_book._on_scroll_input), "drag scrolling is wired")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("check_residents_page: %d failures" % _bad)
	get_tree().quit()
