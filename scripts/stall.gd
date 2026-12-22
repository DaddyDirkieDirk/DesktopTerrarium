class_name Stall
extends RefCounted
## ONE market stall (there is one per resource: fish, produce, goods): its shelf, its keeper and its queue. The stalls live in the `Kiosk` autoload
## (a list); this holds everything that used to be the single Kiosk's state. The keeper walks units of the stall's resource from the store to the shelf
## (a restock trip) and visitors who WANT that resource buy from the shelf, so the stalls are the only way money comes in.
##
## Event driven: nothing here polls or runs on a timer. State changes come from the stall being placed or removed, the keeper reaching
## his post, a sale finishing and the store's stock changing.
##
## States (`state()`): closed (the keeper is away from his post), open, restocking (a trip, or one is about to start),
## sold_out (shelf and the store's pile are both empty) and asleep.

## Anything about this stall changed (the Kiosk forwards it as `Kiosk.changed`).
signal changed

var po: PlacedObject  ## the placed building
var keeper: Person
var stock := 0
var earned_today := 0
## Set by the keeper: standing at his post, and away on a restock trip.
var at_post := false
var on_trip := false

## The queue at the counter (Shop): who is served, who waits, whether the customer has reached the counter and a sale is in progress.
var serving: Person
var queue: Array[Person] = []
var ready_at_counter := false
var buying := false

var _day := -1


func _init(placed: PlacedObject) -> void:
	po = placed


## The placeable id of this stall ("market_stall" is the fish stall).
func id() -> String:
	return po.def_id


func data() -> Dictionary:
	return Content.placeables.get(po.def_id, {})


func display_name() -> String:
	return str(data().get("name", "Stall"))


## The resource this stall sells (the placeable's `resource`).
func resource() -> String:
	return str(data().get("resource", "fish"))


## The shelf's size: `stock_cap`, raised by the upgrade levels that name one.
func cap() -> int:
	return maxi(1, int(po.stat("stock_cap", 12)))


func free_space() -> int:
	return maxi(0, cap() - stock)


func needs_restock() -> bool:
	return Economy.stock_of(resource()) > 0 and free_space() > 0 and stock <= int(floor(cap() * Tuning.KIOSK_RESTOCK_FRACTION))


## The access cells of the stall by tag, as island cells.
func cells_tagged(tag: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for a in Occupancy.access_cells(Content.placeable_def(po.def_id), po.tile, po.orientation):
		if str(a["tag"]) == tag:
			out.append(a["cell"])
	return out


func serving_cell() -> Vector2i:
	var c := cells_tagged("serving")
	return c[0] if not c.is_empty() else IslandMap.NO_CELL


func post_cell() -> Vector2i:
	var c := cells_tagged("stand")
	return c[0] if not c.is_empty() else IslandMap.NO_CELL


## Where the coin popup of a sale appears (island-local).
func coin_pos() -> Vector2:
	var at: Array = (data().get("art", {}) as Dictionary).get("coin_at", [0, -30])
	return po.position + Vector2(-float(at[0]) if po.mirrored else float(at[0]), float(at[1]))


func state() -> String:
	if keeper == null or not is_instance_valid(keeper) or keeper.is_sleeping():
		return "asleep"
	if on_trip:
		return "restocking"
	if not at_post:
		return "closed"
	if stock > 0:
		return "open"
	return "restocking" if Economy.stock_of(resource()) > 0 else "sold_out"


func state_text() -> String:
	match state():
		"open":
			return "Open"
		"restocking":
			return "Back soon (restocking)"
		"sold_out":
			return "Sold out"
		"asleep":
			return "Closed (asleep)"
		"closed":
			return "Closed (away from the stall)"
	return "No stall"


## Customers can buy right now.
func is_open() -> bool:
	return state() == "open"


func take(units: int) -> int:
	var n := clampi(units, 0, stock)
	if n > 0:
		stock -= n
		_updated()
	return n


func add(units: int) -> int:
	var n := clampi(units, 0, free_space())
	if n > 0:
		stock += n
		_updated()
	return n


func record_sale(paid: int) -> void:
	_roll_day()
	earned_today += paid
	changed.emit()


func _roll_day() -> void:
	if _day != TimeSystem.day_count:
		_day = TimeSystem.day_count
		earned_today = 0


func earned_today_value() -> int:
	_roll_day()
	return earned_today


func _updated() -> void:
	changed.emit()
	refresh_overlay()
	check_restock()


## The keeper's state changed (reached his post, left it, started a trip, fell asleep).
func keeper_changed() -> void:
	changed.emit()
	refresh_overlay()
	check_restock()


## A visitor just arrived: a keeper who is off wandering goes back to the stall now.
func visitor_arrived() -> void:
	if keeper == null or not is_instance_valid(keeper) or at_post or on_trip:
		return
	keeper.start_shift_now()


## If the keeper is at his post and idle, a low shelf sends him for more (a sale in progress finishes first).
func check_restock() -> void:
	if keeper == null or not is_instance_valid(keeper) or not at_post or on_trip:
		return
	if needs_restock() and not buying:
		keeper.begin_restock()


# ------------------------------------------------------------------ the sign and the shelf on the stall

## Which frame of the stall's stock overlay shows the shelf: 0 empty, 1 about 25%, 2 about 50%, 3 about 75% and more (any stock at all shows at least 1).
func stock_frame() -> int:
	if stock <= 0:
		return 0
	var frac := float(stock) / float(cap())
	return 3 if frac >= 0.625 else (2 if frac >= 0.375 else 1)


## Shows the sign that matches the state: closed, back soon, sold out; none while open. Then the shelf.
func refresh_overlay() -> void:
	if po == null or not is_instance_valid(po):
		return
	var want := ""
	match state():
		"open":
			want = "open"
		"closed", "asleep":
			want = "closed"
		"restocking":
			want = "back_soon"
		"sold_out":
			want = "sold_out"
	po.show_overlay(want)
	po.show_stock_frame(stock_frame())


# ------------------------------------------------------------------ keeper

## Finds (or makes) this stall's keeper: a building resident whose `building` is this stall, else one made from the placeable's `staff`.
func ensure_keeper(with_effect: bool) -> void:
	for p in Residents.people():
		if Residents.is_building_resident(p.archetype) and str(Residents.archetype(p.archetype).get("building", "")) == po.def_id:
			keeper = p
			return
	var arch := str(data().get("staff", "dirk"))
	var c := post_cell()
	if c == IslandMap.NO_CELL:
		return
	var e := Residents.archetype(arch)
	keeper = Residents.spawn_person(str(e.get("name", "Dirk")), 0.5, arch, Kiosk.terrarium.map.anchor(c), arch)
	if with_effect:
		Kiosk.terrarium.spawn_fx("sparkle", keeper.position)
	keeper.place_by_clock()


## The keeper goes and the shelf goes back into the store (the stall is being removed).
func shut_down() -> void:
	if keeper != null and is_instance_valid(keeper):
		Economy.add_stock(keeper.kiosk_load, resource())
		keeper.kiosk_load = 0
		Residents.remove_keeper(keeper)
	keeper = null
	if stock > 0:
		Economy.add_stock(stock, resource())
	stock = 0
	at_post = false
	on_trip = false


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	_roll_day()
	return {"stock": stock, "earned_today": earned_today, "day": _day}


func set_state(d: Dictionary) -> void:
	stock = clampi(int(d.get("stock", 0)), 0, cap())
	earned_today = int(d.get("earned_today", 0))
	_day = int(d.get("day", -1))


func debug_text() -> String:
	return "%s: %s. Shelf %d/%d, store %d, earned today %d." % [display_name(), state_text(), stock, cap(), Economy.stock_of(resource()), earned_today_value()]
