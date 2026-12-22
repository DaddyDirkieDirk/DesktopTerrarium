extends Node
## The restaurant: its own stock of food (fish, produce, goods: a cap for EACH), a keeper who fetches food from the store at the main building,
## and the meals diners eat at its chairs (see Seats and Shop.dine). Like a stall it is open only while its keeper is awake and there is food.
##
## A MEAL is 1, 2 or 3 food components. Its price is the sum of the components' prices plus the placeable's `meal_extra` (default 1) for every component
## after the first: fish alone is the fish price (like a stall), fish + produce is their prices + 1, all three + 2. One unit of each component leaves the
## restaurant's stock.
##
## Event driven: nothing here polls. State changes come from the building being placed, moved or removed, the keeper reaching his post or
## coming back from a fetching trip, the store's stock changing, and a meal being served.

signal changed

var terrarium: Terrarium
var po: PlacedObject
var keeper: Person
var stock := {}  ## resource id -> units in the restaurant's own pantry
var earned_today := 0
var at_post := false  ## set by the keeper: standing at his post
var on_trip := false  ## set by the keeper: fetching food from the store

var _day := -1
var _pending := {}  ## saved pantry, waiting for the building to be placed


func _ready() -> void:
	Economy.stock_changed.connect(func(_s: int) -> void: check_restock())


func attach(t: Terrarium) -> void:
	terrarium = t


func exists() -> bool:
	return po != null and is_instance_valid(po)


func data() -> Dictionary:
	return Content.placeables.get(po.def_id, {}) if exists() else {}


## Units of EACH food the pantry holds at most (`stock_cap`, raised by the upgrade levels that name one).
func cap() -> int:
	return maxi(1, int(po.stat("stock_cap", 8))) if exists() else 8


func stock_of(res: String) -> int:
	return int(stock.get(res, 0))


func free_space(res: String) -> int:
	return maxi(0, cap() - stock_of(res))


func post_cell() -> Vector2i:
	if not exists():
		return IslandMap.NO_CELL
	for a in Occupancy.access_cells(Content.placeable_def(po.def_id), po.tile, po.orientation):
		if str(a["tag"]) == "stand":
			return a["cell"]
	return IslandMap.NO_CELL


## The foods in the pantry right now.
func food_kinds() -> Array[String]:
	var out: Array[String] = []
	for res in Content.resource_order:
		if stock_of(str(res)) > 0:
			out.append(str(res))
	return out


## Low on something the store has: time for a trip.
func needs_restock() -> bool:
	var low := int(floor(cap() * Tuning.KIOSK_RESTOCK_FRACTION))
	for res in Content.resource_order:
		if Economy.stock_of(str(res)) > 0 and free_space(str(res)) > 0 and stock_of(str(res)) <= low:
			return true
	return false


func state() -> String:
	if not exists():
		return "none"
	if keeper == null or not is_instance_valid(keeper) or keeper.is_sleeping():
		return "asleep"
	if on_trip:
		return "fetching"
	if not at_post:
		return "closed"
	if not food_kinds().is_empty():
		return "open"
	return "fetching" if needs_restock() else "empty"


func state_text() -> String:
	match state():
		"open":
			return "Open"
		"fetching":
			return "Fetching food from the store"
		"empty":
			return "Nothing to cook"
		"asleep":
			return "Closed (asleep)"
		"closed":
			return "Closed (away from the restaurant)"
	return "No restaurant"


func is_open() -> bool:
	return state() == "open"


# ------------------------------------------------------------------ meals

## What a meal of these food components costs: the sum of their prices plus `meal_extra` for each component after the first.
func meal_price(components: Array) -> int:
	var sum := 0
	for res in components:
		sum += Content.resource_price(str(res))
	return sum + maxi(0, components.size() - 1) * int(data().get("meal_extra", 1))


## The cheapest meal there is right now (one cheapest component); 0 if the pantry is empty.
func cheapest_meal() -> int:
	var best := 0
	for res in food_kinds():
		var p := meal_price([res])
		best = p if best == 0 else mini(best, p)
	return best


## Picks a meal for a diner with `budget` coins: up to `want` components from the pantry (at random), fewer when the budget does not reach.
## Returns the components ([] if even the cheapest meal is too dear).
func choose_meal(want: int, budget: int) -> Array[String]:
	var kinds := food_kinds()
	kinds.shuffle()
	var picks: Array[String] = []
	for i in mini(want, kinds.size()):
		picks.append(kinds[i])
	while not picks.is_empty() and meal_price(picks) > budget:
		picks.pop_back()
	return picks


## Serves a meal: the components leave the pantry, the price comes in. Returns what was paid.
func serve(components: Array) -> int:
	var paid := meal_price(components)
	for res in components:
		stock[str(res)] = maxi(0, stock_of(str(res)) - 1)
	Economy.add_money(paid)
	_roll_day()
	earned_today += paid
	changed.emit()
	check_restock()
	return paid


func earned_today_value() -> int:
	_roll_day()
	return earned_today


func _roll_day() -> void:
	if _day != TimeSystem.day_count:
		_day = TimeSystem.day_count
		earned_today = 0


# ------------------------------------------------------------------ the keeper

## Takes up to `capacity` units out of the store for the pantry: always the food the pantry has least of (relative to its cap) first.
func take_load(capacity: int) -> Dictionary:
	var load := {}
	for i in capacity:
		var best := ""
		var best_fill := 2.0
		for res in Content.resource_order:
			var r := str(res)
			var held := stock_of(r) + int(load.get(r, 0))
			if Economy.stock_of(r) <= 0 or held >= cap():
				continue
			var fill := float(held) / float(cap())
			if fill < best_fill:
				best_fill = fill
				best = r
		if best == "":
			break
		load[best] = int(load.get(best, 0)) + Economy.take_stock(1, best)
	return load


## The keeper arrives with a load: whatever fits goes into the pantry, the rest goes back to the store.
func deliver(load: Dictionary) -> void:
	for res in load:
		var n := int(load[res])
		var added := mini(n, free_space(str(res)))
		stock[str(res)] = stock_of(str(res)) + added
		if added < n:
			Economy.add_stock(n - added, str(res))
	changed.emit()


func check_restock() -> void:
	if not exists() or keeper == null or not is_instance_valid(keeper) or not at_post or on_trip:
		return
	if needs_restock():
		keeper.begin_fetch()


func keeper_changed() -> void:
	changed.emit()
	check_restock()


## A visitor arrived: a keeper who is off wandering goes back now.
func visitor_arrived() -> void:
	if keeper == null or not is_instance_valid(keeper) or at_post or on_trip:
		return
	keeper.start_shift_now()


# ------------------------------------------------------------------ placing, moving and removing

func on_placed(placed: PlacedObject, with_effect := true) -> void:
	po = placed
	at_post = false
	on_trip = false
	if not _pending.is_empty():
		_apply_state(_pending)
		_pending = {}
	_ensure_keeper(with_effect)
	changed.emit()
	if keeper != null and with_effect:
		keeper.start_shift_now()


func on_moved(placed: PlacedObject) -> void:
	if placed != po:
		return
	at_post = false
	changed.emit()
	if keeper != null and is_instance_valid(keeper):
		keeper.start_shift_now()


## The restaurant is being removed: the keeper goes, his load and the pantry go back into the store.
func on_removed(placed: PlacedObject) -> void:
	if placed != po:
		return
	if keeper != null and is_instance_valid(keeper):
		for res in keeper.fetch_load:
			Economy.add_stock(int(keeper.fetch_load[res]), str(res))
		keeper.fetch_load = {}
		Residents.remove_keeper(keeper)
	for res in stock:
		Economy.add_stock(int(stock[res]), str(res))
	stock = {}
	keeper = null
	po = null
	at_post = false
	on_trip = false
	changed.emit()


func _ensure_keeper(with_effect: bool) -> void:
	for p in Residents.people():
		if Residents.is_building_resident(p.archetype) and str(Residents.archetype(p.archetype).get("building", "")) == po.def_id:
			keeper = p
			return
	var arch := str(data().get("staff", "francis"))
	var c := post_cell()
	if c == IslandMap.NO_CELL:
		return
	var e := Residents.archetype(arch)
	keeper = Residents.spawn_person(str(e.get("name", "Francis")), 0.5, arch, terrarium.map.anchor(c), arch)
	if with_effect:
		terrarium.spawn_fx("sparkle", keeper.position)
	keeper.place_by_clock()


func after_load() -> void:
	if exists():
		_ensure_keeper(false)
	changed.emit()


func reset_scene() -> void:
	po = null
	keeper = null
	stock = {}
	_pending = {}
	at_post = false
	on_trip = false


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	_roll_day()
	return {"stock": stock.duplicate(), "earned_today": earned_today, "day": _day}


func set_state(d: Dictionary) -> void:
	if exists():
		_apply_state(d)
	else:
		_pending = d.duplicate(true)  # the building is put back after the save is read


func _apply_state(d: Dictionary) -> void:
	stock = {}
	var s: Dictionary = d.get("stock", {})
	for res in s:
		stock[str(res)] = clampi(int(s[res]), 0, cap())
	earned_today = int(d.get("earned_today", 0))
	_day = int(d.get("day", -1))


func debug_text() -> String:
	if not exists():
		return "Restaurant: none."
	return "Restaurant: %s. Pantry %s, earned today %d." % [state_text(), str(stock), earned_today_value()]
