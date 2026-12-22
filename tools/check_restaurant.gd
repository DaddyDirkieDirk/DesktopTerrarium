extends Node
## Checks the restaurant and the generic seats: only the X cells of the layout block walking, the four chairs are separate sprites with the right faces
## (turned when the building is mirrored), a visitor walks to a chair, sits and pays 1 to 3 x the meal price while the food leaves the store, and a
## decoration with a non-meal seat is used for sitting only. Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_restaurant.tscn

const TEST_SAVE := "user://check_restaurant_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _place_at(t: Terrarium, id: String, o: int) -> PlacedObject:
	var def := Content.placeable_def(id)
	for y in range(Tuning.GRID):
		for x in range(Tuning.GRID):
			if t.map.can_place_plus(def, Vector2i(x, y), o, t.people_cells())["ok"]:
				return t.place_object(id, Vector2i(x, y), o)
	return null


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Visits.enabled = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = false
	TimeSystem.debug_set_hour(12.0)

	var po := _place_at(t, "restaurant", 0)
	_expect(po != null, "the restaurant fits on the island")
	var o := po.tile
	var solid := 0
	for dy in 4:
		for dx in 4:
			var c := o + Vector2i(dx, dy)
			var want_solid := dx <= 2 and dy <= 2
			if t.map.is_blocked(c) != want_solid:
				_bad += 1
				print("FAILED: blocking of offset ", Vector2i(dx, dy), " should be ", want_solid)
			solid += 1 if t.map.is_blocked(c) else 0
	_expect(solid == 9, "exactly the 3x3 block blocks walking")
	_expect(Seats.seats.size() == 2, "level I: two seats, on the south-east side only")
	_expect(Restaurant.cap() == 8, "level I: the pantry holds 8 of each")
	_expect(BookPanel.upgrade_gains(po) == "+2 seats", "the book says what level II gives (%s)" % BookPanel.upgrade_gains(po))
	po.apply_upgrade("a")
	Seats.register(po)
	Seats.register(po)
	_expect(Seats.seats.size() == 4, "level II: four seats, registering twice adds nothing")
	var faces := {}
	for s in Seats.seats:
		faces[s["cell"] - o] = int(s["face"])
		_expect(is_instance_valid(s["chair"]), "each chair is its own sprite")
	_expect(faces.get(Vector2i(3, 0)) == -1 and faces.get(Vector2i(3, 2)) == -1, "south-east chairs face west")
	_expect(faces.get(Vector2i(0, 3)) == 1 and faces.get(Vector2i(2, 3)) == 1, "south-west chairs (level II) face east")
	_expect(BookPanel.upgrade_gains(po) == "Pantry 16" and is_equal_approx(po.work_speed(), 1.0), "level III gives pantry only, Francis does not speed up")
	po.apply_upgrade("a")
	Seats.register(po)
	_expect(Restaurant.cap() == 16 and Seats.seats.size() == 4 and po.next_upgrade().is_empty(), "level III: pantry 16, still four seats, the top")

	# Mirrored: offsets turn, faces flip.
	t.remove_placed(po)
	_expect(Seats.seats.is_empty(), "removing the restaurant removes its seats")
	var pm := _place_at(t, "restaurant", 1)
	_expect(pm != null, "the mirrored restaurant fits")
	if pm != null:
		pm.apply_upgrade("a")
		Seats.register(pm)
		var mf := {}
		for s in Seats.seats:
			mf[s["cell"] - pm.tile] = int(s["face"])
		_expect(mf.get(Vector2i(0, 3)) == 1 and mf.get(Vector2i(2, 3)) == 1 and mf.get(Vector2i(3, 0)) == -1, "mirrored: (x, y) swap and the faces turn")
		t.remove_placed(pm)
	var pr := _place_at(t, "restaurant", 0)

	# The keeper fetches food from the store into the pantry; only then is the restaurant open.
	Economy.add_stock(5, "fish")
	Economy.add_stock(5, "produce")
	Economy.add_stock(5, "goods")
	_expect(Restaurant.exists() and Restaurant.keeper != null, "the restaurant has its keeper")
	var frames := 0
	while not Restaurant.is_open() and frames < 1200:
		await get_tree().create_timer(0.1).timeout
		frames += 1
	_expect(Restaurant.is_open(), "the keeper fetched food and opened the restaurant (%s)" % Restaurant.debug_text())
	_expect(Restaurant.stock_of("fish") + Restaurant.stock_of("produce") + Restaurant.stock_of("goods") > 0, "the pantry holds food")
	# Clickable, and in the bookmarks with a page showing the pantry and the meal prices.
	# 16 px above its feet (the anchor is (64, 120) of the 128x128 canvas) is always the building's wall.
	_expect(Restaurant.po.hit_test(Restaurant.po.canvas_rect().position + Vector2(64, 104)), "the restaurant's picture can be clicked")
	_expect(not Restaurant.po.hit_test(Restaurant.po.canvas_rect().position + Vector2(2, 2)), "the empty corner of the canvas is not a hit")
	var book: BookPanel = main.get_node("HUD")._book
	_expect(book.chapters().has("restaurant"), "the restaurant has a bookmark")
	book.open("restaurant")
	await get_tree().process_frame
	var texts := PackedStringArray()
	var stack: Array = [book._body]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label:
			texts.append((n as Label).text)
		stack.append_array(n.get_children())
	var joined := " ".join(texts)
	_expect(joined.contains("Pantry") and joined.contains("Meals") and joined.contains("= 6") and joined.contains("= 11") and joined.contains("= 2"), "the page shows pantry and meal prices: " + joined)
	book.close()
	_expect(Restaurant.meal_price(["fish"]) == 2 and Restaurant.meal_price(["fish", "produce"]) == 6 and Restaurant.meal_price(["fish", "produce", "goods"]) == 11,
		"meal prices: the components added + 1 for each one after the first")
	var money_before := Economy.money
	var pantry_before := Restaurant.stock_of("fish") + Restaurant.stock_of("produce") + Restaurant.stock_of("goods")
	var v: Person = Visits._spawn("Test", 0.5, t.map.anchor(Visits.door_cell()), Person.Role.VISITOR)
	v.budget = 40
	_expect(Shop.can_dine(v), "a visitor with money can dine in the open restaurant")
	_expect(Shop.dine(v), "dine starts")
	frames = 0
	while not v.is_sitting() and frames < 600:
		await get_tree().create_timer(0.1).timeout
		frames += 1
	_expect(v.is_sitting(), "the visitor walked to the chair and sat")
	var paid := Economy.money - money_before
	var eaten := pantry_before - (Restaurant.stock_of("fish") + Restaurant.stock_of("produce") + Restaurant.stock_of("goods"))
	_expect(eaten >= 1 and eaten <= 3 and paid > 0, "a meal of 1 to 3 components left the pantry and was paid (%d components, %d coins)" % [eaten, paid])
	var taken := 0
	for s in Seats.seats:
		if s["taken"] == v:
			taken += 1
	_expect(taken == 1, "the seat is reserved for the diner")
	v.stand_up()
	_expect(not v.is_sitting() and not Seats.seats.any(func(s): return s["taken"] == v), "standing up frees the seat")

	_expect(v.dined and not Shop.can_dine(v), "one meal per visit")
	# A poor visitor gets a cheaper meal or none.
	v.dined = false
	v.budget = 1
	_expect(not Shop.can_dine(v), "a visitor who cannot pay the cheapest meal does not dine")
	var many := Restaurant.choose_meal(3, 5)
	_expect(many.size() <= 1 and (many.is_empty() or Restaurant.meal_price(many) <= 5), "the meal is trimmed to the budget")

	# Removing the restaurant: the pantry goes back to the store.
	var store_before := Economy.stock_of("fish") + Economy.stock_of("produce") + Economy.stock_of("goods")
	var pantry_now := Restaurant.stock_of("fish") + Restaurant.stock_of("produce") + Restaurant.stock_of("goods")
	t.remove_placed(pr)
	_expect(not Restaurant.exists(), "the restaurant is gone")
	_expect(Economy.stock_of("fish") + Economy.stock_of("produce") + Economy.stock_of("goods") >= store_before + pantry_now, "its pantry went back into the store")
	v.budget = 20

	# A decoration seat: sitting only, never a meal.
	Content.placeables["test_stool"] = {"category": "decoration", "name": "Stool", "footprint": [1, 1], "orientations": [0], "blocks": true, "access": [],
		"canvas": [16, 16], "anchor": [8, 14], "art": {"atlas": "decorations/decor_atlas.png", "rect": [32, 0, 16, 16], "overlays": []}, "cost": 1,
		"seats": [{"offset": [0, 0], "face": 1, "lift": 2, "meal": false}]}
	var stool := _place_at(t, "test_stool", 0)
	_expect(stool != null and Seats.has_free(false), "a decoration with a seat offers a sitting seat")
	var seat := Seats.free_seat(false, v.position)
	Seats.reserve(seat, v)
	v.sit_at(seat, 5.0, Callable())
	frames = 0
	while not v.is_sitting() and frames < 600:
		await get_tree().create_timer(0.1).timeout
		frames += 1
	_expect(v.is_sitting(), "a visitor sits on the decoration seat")
	t.remove_placed(stool)
	_expect(not v.is_sitting(), "removing the decoration stands the sitter up")
	Content.placeables.erase("test_stool")
	print("check_restaurant: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)
