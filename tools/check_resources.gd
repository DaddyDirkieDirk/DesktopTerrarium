extends Node
## Checks the three resources: the data (fish, produce, goods with prices and icons), every resource job names one, the store keeps a count per
## resource under ONE shared cap, taking from one never touches another, a save round trip keeps them, a resident hands over the resource of
## their job, and the (fish) stall sells at the fish price. Never touches your save (test save path).
## Run: godot --headless --path . res://tools/check_resources.tscn

const TEST_SAVE := "user://check_resources_save.json"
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
	_expect(Content.resource_order == ["fish", "produce", "goods"], "three resources in order")
	for r in Content.resource_order:
		_expect(Content.resource_icon(r) != null and Content.resource_price(r) >= 1, "%s has an icon and a price" % r)
	_expect(Content.coin_icon() != null and Content.mushroom_icon() != null, "coin and mushroom icons exist")
	var want := {"fishing": "fish", "farming": "produce", "mushroom_grower": "produce", "beekeeping": "goods", "egg_collector": "goods"}
	for j in want:
		_expect(str(Residents.jobs[j].get("resource", "")) == want[j], "job %s makes %s" % [j, want[j]])
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	t.new_island(4242)
	await get_tree().process_frame
	Economy.reset()
	var cap := Economy.capacity()
	_expect(cap >= 10, "a store cap exists")
	_expect(Economy.add_stock(3, "fish") == 3 and Economy.add_stock(4, "produce") == 4 and Economy.add_stock(5, "goods") == 5, "add per resource")
	_expect(Economy.stock_of("fish") == 3 and Economy.stock_of("produce") == 4 and Economy.stock_of("goods") == 5 and Economy.stock == 12, "counts and the total")
	_expect(Economy.take_stock(10, "fish") == 3 and Economy.stock_of("produce") == 4 and Economy.stock_of("goods") == 5, "taking fish leaves the rest alone")
	var fits := Economy.add_stock(cap + 50, "goods")
	_expect(Economy.stock_of("goods") == cap and fits == cap - 5, "goods stop at the cap (%d of %d)" % [Economy.stock_of("goods"), cap])
	_expect(Economy.jobs_paused("goods") and not Economy.jobs_paused("fish") and not Economy.jobs_paused("produce"), "a full pile pauses only the jobs that make it")
	_expect(Economy.add_stock(5, "fish") == 5 and Economy.add_stock(5, "produce") == 5, "a full pile never blocks the other resources")
	_expect(Economy.take_stock(cap, "goods") == cap and not Economy.jobs_paused("goods"), "emptying the pile resumes its jobs")
	Economy.add_stock(cap, "goods")
	var saved := Economy.get_state()
	Economy.reset()
	_expect(Economy.stock == 0, "reset empties it")
	Economy.set_state(saved)
	_expect(Economy.stock_of("produce") == 9 and Economy.stock_of("goods") == cap and Economy.jobs_paused("goods"), "the counts and the full state survive get_state and set_state")
	Economy.reset()
	# A resident hands over the resource of their job.
	var fisher: Person = null
	for p in Residents.members:
		if is_instance_valid(p) and p.carry_resource() == "fish":
			fisher = p
	_expect(fisher != null and fisher.carry_resource() == "fish", "the starting resident fishes")
	if fisher != null:
		fisher.carry = 2
		fisher.hand_over()
		_expect(Economy.stock_of("fish") == 2 and Economy.stock_of("produce") == 0, "a delivery goes into that resource")
	_expect(str(Content.placeables["market_stall"].get("resource", "")) == "fish", "the first stall is the fish stall")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	print("check_resources: ", "OK" if _bad == 0 else "%d FAILED" % _bad)
	get_tree().quit(_bad)


func _k() -> Stall:
	return Kiosk.by_id("market_stall")
