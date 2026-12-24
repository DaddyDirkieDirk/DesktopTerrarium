extends Node
## The pets bought at the animal house (placeable "animal_house"). Which pets exist and what they cost: the entries with a `pet` block in
## content/creatures/creatures.json. One of each. A bought pet is owned for good; the node (scripts/pet.gd) lives in Animals.animals, so
## clicks, hover text and sleeping work like the chickens'. Saved under `pets` in the save (an optional key).

signal changed

const HOUSE := "animal_house"

var terrarium: Terrarium
var owned: Array[String] = []


func attach(t: Terrarium) -> void:
	terrarium = t


## A new island: no pets (Animals.clear_all frees the nodes).
func reset() -> void:
	owned.clear()
	changed.emit()


## The placed animal house, or null.
func house() -> PlacedObject:
	return terrarium.placed_of(HOUSE) if terrarium != null else null


## Every pet there is to buy, in file order.
func kinds() -> Array[String]:
	var out: Array[String] = []
	for id in Animals.defs:
		if (Animals.defs[id] as Dictionary).has("pet"):
			out.append(str(id))
	return out


func cost(kind: String) -> int:
	return int((Animals.def(kind).get("pet", {}) as Dictionary).get("cost", 0))


func pet_name(kind: String) -> String:
	return str(Animals.def(kind).get("name", kind.capitalize()))


func node_of(kind: String) -> Pet:
	for a in Animals.animals:
		if a is Pet and a.kind == kind and is_instance_valid(a):
			return a
	return null


func can_buy(kind: String) -> bool:
	return house() != null and kinds().has(kind) and not owned.has(kind) and Economy.can_afford(cost(kind))


func buy(kind: String) -> bool:
	if not can_buy(kind) or not Economy.spend(cost(kind)):
		return false
	owned.append(kind)
	sync()
	var p := node_of(kind)
	if p != null:
		terrarium.spawn_fx("sparkle", p.position)
	Chronicle.note("pet_arrived", 1, {"name": pet_name(kind).to_lower()})
	terrarium.toast.emit("A %s moved in." % pet_name(kind).to_lower())
	changed.emit()
	SaveSystem.save_game()
	return true


## Every owned pet has a node while the house stands. `saved` = the saved animal states.
func sync(saved: Array = []) -> void:
	var h := house()
	if h == null:
		return
	for kind in owned:
		if node_of(kind) != null:
			continue
		var state := {}
		for e in saved:
			if str(e.get("kind", "")) == kind:
				state = e
		Animals.spawn(h, kind, state, Pet.new())


func get_state() -> Dictionary:
	var list := []
	for a in Animals.animals:
		if a is Pet:
			list.append(a.get_state())
	return {"owned": owned.duplicate(), "list": list}


## Call after the island and Animals are loaded.
func set_state(d: Dictionary) -> void:
	owned.clear()
	for k in d.get("owned", []):
		if kinds().has(str(k)):
			owned.append(str(k))
	sync(d.get("list", []))
	changed.emit()
