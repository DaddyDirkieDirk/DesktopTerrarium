extends Node
## The Groundskeeper's stand: its keeper (Gunther) LAYS the ground the player paints. Painting only places ORDERS (one per tile, paid at once);
## the keeper walks onto the ordered tiles one by one (nearest first), works for GROUND_SECONDS on each, the tile changes and he hops.
## Same shape as the workshop: orders wait while he sleeps, he heads out from his post, and he walks back when the queue is empty.
##
## Event driven: no timer or polling here. A tile with an order is drawn tinted in the colour of its future ground (one overlay node,
## redrawn only when the orders change). A tile that stops being paintable before he gets there (a building was put on it) is refunded.

signal changed

const TINT_ALPHA := 0.5

class Overlay extends Node2D:
	## The ordered tiles: the future ground's colour on the tile and a dashed-looking edge. Redrawn only when the orders change.
	func _draw() -> void:
		var g: Node = Groundskeeper
		for c in g.orders:
			var poly: PackedVector2Array = g.terrarium.map.cell_polygon(c)
			if poly.size() < 3:
				continue
			var col: Array = (Content.ground_types.get(g.orders[c], {}) as Dictionary).get("color", [0.5, 0.5, 0.5])
			draw_colored_polygon(poly, Color(float(col[0]), float(col[1]), float(col[2]), TINT_ALPHA))
			var closed := poly.duplicate()
			closed.append(poly[0])
			draw_polyline(closed, Color(0.85, 0.7, 0.4, 0.9), 1.0)

var terrarium: Terrarium
var building: PlacedObject
var keeper: Person
var at_post := false  ## set by the keeper: standing at his post
var on_trip := false  ## set by the keeper: out laying ground
var laid_total := 0
var orders := {}  ## Vector2i -> ground type id (in the order they were given)

var _overlay: Overlay
var _saved_orders: Array = []


func attach(t: Terrarium) -> void:
	terrarium = t
	_overlay = Overlay.new()
	_overlay.z_index = 4
	t.add_child(_overlay)


# ------------------------------------------------------------------ the building

func exists() -> bool:
	return building != null and is_instance_valid(building)


func post_cell() -> Vector2i:
	if not exists():
		return IslandMap.NO_CELL
	for a in Occupancy.access_cells(Content.placeable_def(building.def_id), building.tile, building.orientation):
		if str(a["tag"]) == "stand":
			return a["cell"]
	return IslandMap.NO_CELL


func state_text() -> String:
	if not exists():
		return "No stand"
	if keeper == null or not is_instance_valid(keeper) or keeper.is_sleeping():
		return "Asleep, orders wait for the morning"
	if on_trip:
		return "Out laying ground"
	if not at_post:
		return "Away from the stand"
	return "About to head out" if not orders.is_empty() else "At the stand, no orders"


# ------------------------------------------------------------------ orders

## The player paints tile `c` with ground `id`. Returns {ok, reason}. A tile that already has an order for another type is changed over (the old
## price comes back); an order for the ground the tile already has is simply taken back.
func order(c: Vector2i, id: String) -> Dictionary:
	if not exists() or terrarium == null:
		return {"ok": false, "reason": "no_stand"}
	var problem := terrarium.ground_problem(c, id)
	if orders.has(c):
		if str(orders[c]) == id:
			return {"ok": false, "reason": "already"}
		if problem == "" or problem == "already":
			_refund(c)
			orders.erase(c)
			if problem == "already":  # the tile is that ground already: the order is just taken back
				_orders_changed()
				return {"ok": true, "reason": ""}
	elif problem != "":
		return {"ok": false, "reason": problem}
	var cost := _cost(id)
	if cost > 0 and not Economy.can_afford(cost):
		if orders.has(c):
			_orders_changed()
		return {"ok": false, "reason": "not_enough_money"}
	if cost > 0:
		Economy.spend(cost)
	orders[c] = id
	_orders_changed()
	wake_keeper()
	return {"ok": true, "reason": ""}


## Would an order for `c` do something (a free tile that can take it, or a tile whose order can be changed over)?
func can_order(c: Vector2i, id: String) -> bool:
	if terrarium == null:
		return false
	var problem := terrarium.ground_problem(c, id)
	if orders.has(c):
		return str(orders[c]) != id and (problem == "" or problem == "already")
	return problem == ""


func _cost(id: String) -> int:
	return int((Content.ground_types.get(id, {}) as Dictionary).get("cost", 0))


func _refund(c: Vector2i) -> void:
	var cost := _cost(str(orders[c]))
	if cost > 0:
		Economy.add_money(cost)


func _orders_changed() -> void:
	if _overlay != null:
		_overlay.queue_redraw()
	changed.emit()
	check_jobs()


func has_orders() -> bool:
	return not orders.is_empty()


## The ordered tile nearest to `from`, or NO_CELL.
func next_order(from: Vector2i) -> Vector2i:
	var best := IslandMap.NO_CELL
	var best_d := 1 << 30
	for c in orders:
		var d := absi(c.x - from.x) + absi(c.y - from.y)
		if d < best_d:
			best_d = d
			best = c
	return best


## The keeper stands on `c` and is done: the ground changes (or, if the tile cannot take it any more, the order is refunded).
func complete(c: Vector2i) -> void:
	if not orders.has(c) or terrarium == null:
		return
	var id := str(orders[c])
	if terrarium.ground_problem(c, id) != "":
		_refund(c)
		orders.erase(c)
		terrarium.toast.emit("Gunther could not lay the ground there, so its price was refunded.")
	else:
		orders.erase(c)
		terrarium.paint_ground([c], id, false)
		laid_total += 1
	_orders_changed()
	if orders.is_empty():
		SaveSystem.save_game()


# ------------------------------------------------------------------ the keeper

func check_jobs() -> void:
	if not exists() or keeper == null or not is_instance_valid(keeper) or not at_post or on_trip or orders.is_empty():
		return
	if keeper.is_sleeping():
		return
	keeper.begin_ground_work()


func keeper_changed() -> void:
	changed.emit()
	check_jobs()


## A new order while he is off wandering: he drops it and goes to work (asleep or heading to bed he does not).
func wake_keeper() -> void:
	if not exists() or keeper == null or not is_instance_valid(keeper) or at_post or on_trip or orders.is_empty():
		return
	keeper.start_shift_now()


# ------------------------------------------------------------------ placing and removing the stand

func on_placed(po: PlacedObject, with_effect := true) -> void:
	building = po
	at_post = false
	on_trip = false
	_ensure_keeper(with_effect)
	changed.emit()
	if keeper != null and with_effect:
		keeper.start_shift_now()


func on_moved(po: PlacedObject) -> void:
	if po != building:
		return
	at_post = false
	changed.emit()
	if keeper != null and is_instance_valid(keeper):
		keeper.start_shift_now()


## The stand is being removed: every order is refunded and the keeper goes.
func on_removed(po: PlacedObject) -> void:
	if po != building:
		return
	for c in orders.keys():
		_refund(c)
	orders.clear()
	_orders_changed()
	if keeper != null and is_instance_valid(keeper):
		Residents.remove_keeper(keeper)
	keeper = null
	building = null
	at_post = false
	on_trip = false
	changed.emit()


func _ensure_keeper(with_effect: bool) -> void:
	for p in Residents.people():
		if Residents.is_building_resident(p.archetype) and str(Residents.archetype(p.archetype).get("building", "")) == building.def_id:
			keeper = p
			return
	var arch := str(Content.placeables.get(building.def_id, {}).get("staff", "gunther"))
	var c := post_cell()
	if c == IslandMap.NO_CELL:
		return
	var e := Residents.archetype(arch)
	keeper = Residents.spawn_person(str(e.get("name", "Gunther")), 0.5, arch, terrarium.map.anchor(c), arch)
	if with_effect:
		terrarium.spawn_fx("sparkle", keeper.position)
	keeper.place_by_clock()


# ------------------------------------------------------------------ loading and saving

func after_load() -> void:
	if exists():
		_ensure_keeper(false)
	var saved := _saved_orders
	_saved_orders = []
	for d in saved:
		var c := Vector2i(int(d[0]), int(d[1]))
		var id := str(d[2])
		if exists() and terrarium != null and terrarium.ground_problem(c, id) == "":
			orders[c] = id  # already paid in the saved game
	_orders_changed()


func reset_scene() -> void:
	orders.clear()
	if _overlay != null:
		_overlay.queue_redraw()
	building = null
	keeper = null
	at_post = false
	on_trip = false


func get_state() -> Dictionary:
	var out := []
	for c in orders:
		out.append([c.x, c.y, str(orders[c])])
	return {"orders": out, "laid": laid_total}


func set_state(d: Dictionary) -> void:
	_saved_orders = d.get("orders", [])
	laid_total = int(d.get("laid", 0))


func debug_text() -> String:
	return "Groundskeeper: %s. %d tile(s) ordered, %d laid." % [state_text(), orders.size(), laid_total]
