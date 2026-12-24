extends Node
## Checks the message in a bottle (scripts/autoload/bottles.gd): it washes up on a free coast tile after its wait, waits, moves if something
## takes its tile, gives notes and map pieces, the full map pays the rare decoration once, and the state round-trips. Never touches your save.
## Run: godot --headless --path . res://tools/check_bottles.tscn

const TEST_SAVE := "user://check_bottles_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Visits.enabled = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true

	var chest := str(Bottles.cfg.get("reward", ""))
	_expect(not Content.placeable_def(chest).is_empty(), "the reward is a placeable")
	_expect(not Workshop.catalogue().has(chest), "the rare decoration is not for sale")
	_expect(not Bottles.waiting and not (Bottles.cfg.get("notes", []) as Array).is_empty(), "a new island has no bottle, and there are notes")

	Bottles.advance(float(Bottles.cfg["first_minutes"]) * 60.0 - 1.0)
	_expect(not Bottles.waiting, "not before the first wait is over")
	Bottles.advance(2.0)
	_expect(Bottles.waiting and Bottles.node != null, "then one washes up")
	var c := Bottles.cell
	var coast := false
	for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		coast = coast or not t.map.is_land(c + n)
	_expect(t.map.is_land(c) and coast and not t.is_free_for_weed(c), "on a coast tile that no weed takes")
	_expect(Bottles.hit(Bottles.node.position), "it can be clicked")
	Bottles.advance(100000.0)
	_expect(Bottles.waiting and Bottles.cell == c, "it waits, and only one at a time")

	t.map.occ.set_occupant(c, Occupancy.Occ.TRASH, self)
	Bottles.advance(1.0)
	_expect(Bottles.waiting and Bottles.cell != c, "it moves when its tile is taken")
	t.map.occ.clear_occupant(c)

	Bottles.open("note")
	_expect(not Bottles.waiting and Bottles.node == null and Bottles.pieces == 0, "a note closes the bottle")
	_expect(Bottles.next_in >= float(Bottles.cfg["min_minutes"]) * 60.0, "the next one is a while off")

	for i in int(Bottles.cfg["map_pity"]):
		Bottles.wash_up()
		Bottles.open("note")
	Bottles.wash_up()
	Bottles.open()
	_expect(Bottles.pieces == 1, "after enough notes a map piece is certain")

	while Bottles.pieces < Bottles.map_pieces():
		Bottles.wash_up()
		Bottles.open("map")
	_expect(Bottles.rewarded and Workshop.inv_count(chest) == 1, "the whole map gives the chest")
	_expect(Workshop.catalogue().has(chest), "which is listed while it is in the inventory")
	Bottles.wash_up()
	Bottles.open("map")
	_expect(Bottles.pieces == Bottles.map_pieces() and Workshop.inv_count(chest) == 1, "only once")

	Bottles.wash_up()
	var state: Variant = JSON.parse_string(JSON.stringify(Bottles.get_state()))
	var at := Bottles.cell
	Bottles.set_state(state)
	await get_tree().process_frame
	_expect(Bottles.waiting and Bottles.cell == at and Bottles.node != null and Bottles.rewarded, "state round-trips through JSON")
	_expect(SaveSystem.save_game() and SaveSystem.load_game() and Bottles.waiting and Bottles.rewarded, "and through a save file")
	Bottles.set_state({})
	_expect(not Bottles.waiting and Bottles.pieces == 0, "an empty state starts fresh")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	SaveSystem.terrarium = null
	print("check_bottles: ", "OK" if _bad == 0 else "%d FAILED" % _bad)
	get_tree().quit(1 if _bad > 0 else 0)
