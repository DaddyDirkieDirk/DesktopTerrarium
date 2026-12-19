extends Node
## The market stalls: the list of `Stall`s on the island (one per resource: the fish stall "market_stall", the produce stall and the goods stall).
## Each Stall holds its own shelf, keeper and queue (scripts/stall.gd); this autoload keeps the list, finds a stall by building, resource or keeper,
## and forwards every stall's `changed` as its own. Event driven: nothing runs on a timer.
##
## A stall unlocks when a resident whose job makes its resource lives on the island (see `unlocked`); the fish stall is there from the start.

signal changed

var terrarium: Terrarium
var stalls: Array[Stall] = []

## Saved shelves by stall id, waiting for the stall to be placed (a save is read before its objects are all back).
var _pending := {}


func _ready() -> void:
	Economy.stock_changed.connect(func(_s: int) -> void: check_restock())


func attach(t: Terrarium) -> void:
	terrarium = t


# ------------------------------------------------------------------ finding stalls

func any() -> bool:
	return not stalls.is_empty()


## The first stall in build order (the fish stall in practice), or null.
func first() -> Stall:
	return stalls[0] if not stalls.is_empty() else null


func stall_of(po: PlacedObject) -> Stall:
	for s in stalls:
		if s.po == po:
			return s
	return null


## The stall with this placeable id ("market_stall", "market_stall_produce", ...), or null.
func by_id(id: String) -> Stall:
	for s in stalls:
		if s.po.def_id == id:
			return s
	return null


## The stall that sells `res`, or null if there is none.
func for_resource(res: String) -> Stall:
	for s in stalls:
		if s.resource() == res:
			return s
	return null


func of_keeper(p: Person) -> Stall:
	for s in stalls:
		if s.keeper == p:
			return s
	return null


## The stall whose picture is under `local_pos` (island-local), or null. The last one built is on top.
func stall_at(local_pos: Vector2) -> Stall:
	for i in range(stalls.size() - 1, -1, -1):
		var s := stalls[i]
		if is_instance_valid(s.po) and s.po.hit_test(local_pos):
			return s
	return null


## Is a placeable id one of the stalls?
func is_stall_id(id: String) -> bool:
	return str(Content.placeables.get(id, {}).get("kind", "")) == "stall"


## May this stall be built now? The fish stall always; the others once a resident makes what it sells.
func unlocked(id: String) -> bool:
	var need := str(Content.placeables.get(id, {}).get("unlock_resource", ""))
	return need == "" or Residents.has_resource_job(need)


# ------------------------------------------------------------------ placing, moving and removing

## A placed stall exists (new or loaded): it gets its Stall and the shelf it had in the save.
func register(po: PlacedObject) -> Stall:
	var s := stall_of(po)
	if s != null:
		return s
	s = Stall.new(po)
	s.changed.connect(func() -> void: changed.emit())
	stalls.append(s)
	if _pending.has(po.def_id):
		s.set_state(_pending[po.def_id])
		_pending.erase(po.def_id)
	return s


## The player placed a stall: its keeper appears at the staff tile.
func on_placed(po: PlacedObject, with_effect := true) -> void:
	var s := register(po)
	s.at_post = false
	s.on_trip = false
	s.ensure_keeper(with_effect)
	s.refresh_overlay()
	changed.emit()
	if s.keeper != null and with_effect:
		s.keeper.start_shift_now()
	if with_effect:
		Hints.fire("stall_placed")


## The stall was moved: same stall, same shelf, same keeper; he goes to the new post.
func on_moved(po: PlacedObject) -> void:
	var s := stall_of(po)
	if s == null:
		return
	s.at_post = false
	s.refresh_overlay()
	changed.emit()
	if s.keeper != null and is_instance_valid(s.keeper):
		s.keeper.start_shift_now()


## The stall is being removed: the keeper goes, the shelf goes back into the store.
func on_removed(po: PlacedObject) -> void:
	var s := stall_of(po)
	if s == null:
		return
	Shop.stall_gone(s)
	s.shut_down()
	stalls.erase(s)
	changed.emit()


# ------------------------------------------------------------------ shared rules

## Any visitor from the bus is on the island: the keepers stay at their stalls (or go back) until they have all left.
func visitors_present() -> bool:
	for v in Visits.visitors:
		if is_instance_valid(v) and v.role == Person.Role.VISITOR:
			return true
	return false


## A visitor just arrived: every keeper who is off wandering goes back to his stall now.
func visitor_arrived() -> void:
	Restaurant.visitor_arrived()
	for s in stalls:
		s.visitor_arrived()


func check_restock() -> void:
	for s in stalls:
		s.check_restock()


## After a save was loaded: the shelves are as saved; each keeper is there with his stall.
func after_load() -> void:
	for s in stalls:
		s.ensure_keeper(false)
		s.refresh_overlay()
	changed.emit()


func reset_scene() -> void:
	stalls.clear()
	_pending.clear()


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	var out := {}
	for s in stalls:
		out[s.po.def_id] = s.get_state()
	return {"stalls": out}


func set_state(d: Dictionary) -> void:
	_pending = (d.get("stalls", {}) as Dictionary).duplicate(true)
	for s in stalls:
		if _pending.has(s.po.def_id):
			s.set_state(_pending[s.po.def_id])
			_pending.erase(s.po.def_id)
		s.refresh_overlay()


func debug_text() -> String:
	var parts := PackedStringArray()
	for s in stalls:
		parts.append(s.debug_text())
	return " ".join(parts) if not parts.is_empty() else "No stalls."
