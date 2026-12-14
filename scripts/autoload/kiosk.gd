extends Node
## The market stall's shelf (Phase 5): the stock the keeper (Dirk) sells from, apart from the main building's store. The keeper walks
## units from the store to the shelf (a restock trip) and visitors buy from the shelf, so the stall is the only way money comes in.
##
## Event driven: nothing here polls or runs on a timer. State changes come from the stall being placed or removed, the keeper reaching
## his post, a sale finishing and the store's stock changing.
##
## States (`state()`): none (no stall), closed (the keeper is away from his post), open, restocking (a trip, or one is about to start),
## sold_out (shelf and store are both empty) and asleep.

signal changed
## Hook for art: the shelf's fill (0..1) and a level step, like the store's `stock_fill_changed`. Nothing listens yet.
signal stock_fill_changed(fraction: float, level: int)

var terrarium: Terrarium
var stall: PlacedObject
var keeper: Person
var stock := 0
var earned_today := 0
## Set by the keeper: standing at his post, and away on a restock trip.
var at_post := false
var on_trip := false

var _day := -1
var _level := 0


func _ready() -> void:
	Economy.stock_changed.connect(func(_s: int) -> void: check_restock())


func attach(t: Terrarium) -> void:
	terrarium = t


# ------------------------------------------------------------------ the stall

func cap() -> int:
	if stall == null:
		return 0
	return maxi(1, int(Content.placeables.get(stall.def_id, {}).get("stock_cap", 12)))


func free_space() -> int:
	return maxi(0, cap() - stock)


func needs_restock() -> bool:
	return stall != null and Economy.stock > 0 and free_space() > 0 and stock <= int(floor(cap() * Tuning.KIOSK_RESTOCK_FRACTION))


## The access cells of the stall by tag, as island cells (empty if there is no stall).
func cells_tagged(tag: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if stall == null:
		return out
	for a in Occupancy.access_cells(Content.placeable_def(stall.def_id), stall.tile, stall.orientation):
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
	var at: Array = (Content.placeables.get(stall.def_id, {}).get("art", {}) as Dictionary).get("coin_at", [0, -30])
	return stall.position + Vector2(-float(at[0]) if stall.mirrored else float(at[0]), float(at[1]))


func state() -> String:
	if stall == null:
		return "none"
	if keeper == null or not is_instance_valid(keeper) or keeper.is_sleeping():
		return "asleep"
	if on_trip:
		return "restocking"
	if not at_post:
		return "closed"
	if stock > 0:
		return "open"
	return "restocking" if Economy.stock > 0 else "sold_out"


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
	var frac := float(stock) / float(maxi(1, cap()))
	var lvl := 0 if stock <= 0 else clampi(1 + int(frac * 3.0), 1, 4)
	if lvl != _level:
		_level = lvl
	stock_fill_changed.emit(frac, lvl)
	changed.emit()
	refresh_overlay()
	check_restock()


## The keeper's state changed (reached his post, left it, started a trip, fell asleep).
func keeper_changed() -> void:
	changed.emit()
	refresh_overlay()
	check_restock()


## Any visitor from the bus is on the island: the keeper stays at his stall (or goes back to it) until they have all left.
func visitors_present() -> bool:
	for v in Visits.visitors:
		if is_instance_valid(v) and v.role == Person.Role.VISITOR:
			return true
	return false


## A visitor just arrived: a keeper who is off wandering goes back to the stall now.
func visitor_arrived() -> void:
	if stall == null or keeper == null or not is_instance_valid(keeper) or at_post or on_trip:
		return
	keeper.start_shift_now()


## If the keeper is at his post and idle, a low shelf sends him for more (a sale in progress finishes first).
func check_restock() -> void:
	if stall == null or keeper == null or not is_instance_valid(keeper) or not at_post or on_trip:
		return
	if needs_restock() and not Shop.sale_in_progress():
		keeper.begin_restock()


# ------------------------------------------------------------------ the sign on the stall

## Which frame of the stall's stock overlay shows the shelf: 0 empty, 1 about 25%, 2 about 50%, 3 about 75% and more (any stock at all shows at least 1).
func stock_frame() -> int:
	if stock <= 0:
		return 0
	var frac := float(stock) / float(cap())
	return 3 if frac >= 0.625 else (2 if frac >= 0.375 else 1)


## Shows the sign that matches the state: closed, back soon, sold out; none while open.
func refresh_overlay() -> void:
	if stall == null or not is_instance_valid(stall):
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
	stall.show_overlay(want)
	stall.show_stock_frame(stock_frame())


# ------------------------------------------------------------------ placing and removing the stall

## A stall was placed (or loaded): its keeper appears at the staff tile.
func on_placed(po: PlacedObject, with_effect := true) -> void:
	stall = po
	at_post = false
	on_trip = false
	_ensure_keeper(with_effect)
	refresh_overlay()
	changed.emit()
	if keeper != null and with_effect:
		keeper.start_shift_now()
	if with_effect:
		Hints.fire("stall_placed")


## The stall was moved (Phase 3): same stall, same shelf, same keeper; he goes to the new post.
func on_moved(po: PlacedObject) -> void:
	if po != stall:
		return
	at_post = false
	refresh_overlay()
	changed.emit()
	if keeper != null and is_instance_valid(keeper):
		keeper.start_shift_now()


## The stall is being removed: the keeper goes, the shelf goes back into the store.
func on_removed(po: PlacedObject) -> void:
	if po != stall:
		return
	if keeper != null and is_instance_valid(keeper):
		Economy.add_stock(keeper.kiosk_load)
		keeper.kiosk_load = 0
		Residents.remove_keeper(keeper)
	keeper = null
	if stock > 0:
		Economy.add_stock(stock)
	stock = 0
	stall = null
	at_post = false
	on_trip = false
	Shop.stall_gone()
	changed.emit()


func _ensure_keeper(with_effect: bool) -> void:
	for p in Residents.people():
		if Residents.is_building_resident(p.archetype) and str(Residents.archetype(p.archetype).get("building", "")) == stall.def_id:
			keeper = p
			return
	var arch := str(Content.placeables.get(stall.def_id, {}).get("staff", "dirk"))
	var c := post_cell()
	if c == IslandMap.NO_CELL:
		return
	var e := Residents.archetype(arch)
	keeper = Residents.spawn_person(str(e.get("name", "Dirk")), 0.5, arch, terrarium.map.anchor(c), arch)
	if with_effect:
		terrarium.spawn_fx("sparkle", keeper.position)
	keeper.place_by_clock()


## After a save was loaded: the shelf is as saved; the keeper is there if the stall is.
func after_load() -> void:
	if stall != null:
		_ensure_keeper(false)
		refresh_overlay()
	changed.emit()


func reset_scene() -> void:
	stall = null
	keeper = null
	stock = 0
	at_post = false
	on_trip = false


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	_roll_day()
	return {"stock": stock, "earned_today": earned_today, "day": _day}


func set_state(d: Dictionary) -> void:
	stock = int(d.get("stock", 0))
	earned_today = int(d.get("earned_today", 0))
	_day = int(d.get("day", -1))
	if stall != null:
		stock = mini(stock, cap())
	else:
		stock = 0


func debug_text() -> String:
	return "Stall: %s. Shelf %d/%d, store %d, earned today %d." % [state_text(), stock, cap(), Economy.stock, earned_today_value()]
