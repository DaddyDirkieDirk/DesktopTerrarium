extends Node
## Checks the animal house and the pets (scripts/autoload/pets.gd): the 2x2 house places, pets can only be bought with a house and money,
## one of each, they walk and sleep like animals, the book page builds, and the state survives a save. Never touches your save.
## Run: godot --headless --path . res://tools/check_pets.tscn

const TEST_SAVE := "user://check_pets_save.json"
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
	var hud: Node = main.get_node("HUD")
	t.new_island(4242)
	await get_tree().process_frame
	TimeSystem.frozen = true
	TimeSystem.debug_set_hour(12.0)

	Economy.add_money(5000)
	_expect(Pets.kinds() == ["duck", "tortoise", "dog"], "three pets are for sale")
	_expect(not Pets.buy("duck"), "no pet without a house")
	_expect(t.debug_build(Pets.HOUSE) and Pets.house() != null, "the animal house can be built")
	_expect(Pets.house().cells.size() == 4, "it takes 2x2 tiles")

	var money := Economy.money
	_expect(Pets.buy("duck") and Economy.money == money - Pets.cost("duck"), "buying a duck costs its price")
	_expect(not Pets.buy("duck") and Economy.money == money - Pets.cost("duck"), "only one of each")
	var duck := Pets.node_of("duck")
	_expect(duck != null and Animals.hit(duck.position + Vector2(0, -4)) == duck, "the duck is on the island and can be clicked")
	Economy.add_money(-Economy.money)
	_expect(not Pets.buy("dog") and not Pets.owned.has("dog"), "no money, no dog")
	Economy.add_money(5000)
	_expect(Pets.buy("dog") and Pets.buy("tortoise"), "the others can be bought too")
	_expect(Animals.door_cell(Pets.house()) != IslandMap.NO_CELL, "the house has a door for them")

	for a in Animals.animals:
		a.debug_bed()
	for i in 600:
		await get_tree().process_frame
		if Animals.animals.all(func(a: Animal) -> bool: return a.inside):
			break
	Animals.debug_bed_all()
	TimeSystem.debug_set_hour(2.0)
	Animals.place_all_by_clock()
	_expect(Animals.animals.all(func(a: Animal) -> bool: return a.inside), "at night they are indoors")
	TimeSystem.debug_set_hour(12.0)
	Animals.place_all_by_clock()
	_expect(Animals.animals.all(func(a: Animal) -> bool: return not a.inside), "and out by day")

	var book: BookPanel = hud._book
	_expect(book.chapters().has(Pets.HOUSE), "the house has a bookmark")
	book.open(Pets.HOUSE)
	await get_tree().process_frame
	_expect(book._body.get_child_count() > 3, "the Pets page has content")
	book.close()

	_expect(SaveSystem.save_game() and SaveSystem.load_game(), "save and load")
	await get_tree().process_frame
	_expect(Pets.owned.size() == 3 and Animals.animals.filter(func(a: Animal) -> bool: return a is Pet).size() == 3, "three pets after loading, no doubles")

	t.new_island(7)
	await get_tree().process_frame
	_expect(Pets.owned.is_empty() and Pets.node_of("duck") == null, "a new island has no pets")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	SaveSystem.terrarium = null
	print("check_pets: ", "OK" if _bad == 0 else "%d FAILED" % _bad)
	get_tree().quit(1 if _bad > 0 else 0)
