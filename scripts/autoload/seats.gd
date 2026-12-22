extends Node
## SEATS: places where a visitor can sit down for a moment. Any placeable can have them: a `seats` list in content/placeables/placeables.json
## (decorations and buildings alike). One entry = {offset [x, y] in the footprint, face (1 = faces right on screen, -1 = left), lift (px the sitter is
## raised to fit the chair), meal (true: a visitor who sits here eats a meal from the restaurant's pantry and pays, see Restaurant; false: only sits a while, decoration), chair (optional separate chair picture {atlas, rect, anchor})}. A seat never blocks walking.
##
## Each chair is its OWN little sprite on the island (y-sorted on its own, so a sitter and a building never fight over who is in front), made when the
## object is put down and freed when it is taken up. Offsets turn and faces flip when a building is mirrored (Occupancy.seat_cells).
##
## A seat is a Dictionary {po, cell, face, lift, meal, taken (the Person who has reserved it or null), chair (Sprite2D or null), index (in the
## placeable's list)}. An entry may have `level`: the seat only exists from that upgrade level on (the restaurant's second row of chairs). Event driven.

var terrarium: Terrarium
var seats: Array[Dictionary] = []


func attach(t: Terrarium) -> void:
	terrarium = t


## The object was put on the island (placed, loaded or dropped after a move) or upgraded: its seats and chairs appear. A seat with a `level`
## appears from that upgrade level on. Seats already there are kept (nobody sitting is disturbed), so calling it again after an upgrade only adds
## the new ones.
func register(po: PlacedObject) -> void:
	if terrarium == null:
		return
	var def := Content.placeable_def(po.def_id)
	var entry: Dictionary = Content.placeables.get(po.def_id, {})
	var raw: Array = entry.get("seats", [])
	var have := {}
	for s in seats:
		if s["po"] == po:
			have[int(s["index"])] = true
	for s in Occupancy.seat_cells(def, po.tile, po.orientation):
		var rs: Dictionary = raw[int(s["index"])]
		if have.has(int(s["index"])) or int(rs.get("level", 0)) > po.level:
			continue
		var seat := {"po": po, "cell": s["cell"], "face": int(s["face"]), "lift": float(s["lift"]), "meal": bool(s["meal"]),
			"taken": null, "chair": null, "index": int(s["index"])}
		var chair: Dictionary = rs.get("chair", {})
		if not chair.is_empty():
			seat["chair"] = _make_chair(chair, s["cell"], int(s["face"]))
		seats.append(seat)


func _make_chair(chair: Dictionary, cell: Vector2i, face: int) -> Sprite2D:
	var sp := Sprite2D.new()
	sp.texture = PlacedObject.atlas_texture(chair)
	var r: Array = chair.get("rect", [0, 0, 16, 16])
	var an: Array = chair.get("anchor", [int(r[2]) / 2, int(r[3])])
	sp.region_enabled = true
	sp.region_rect = Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
	sp.centered = false
	sp.offset = -Vector2(float(an[0]), float(an[1])) + Vector2(0, 1)
	sp.flip_h = face < 0
	sp.position = terrarium.map.anchor(cell) + Vector2(0, -1)  # one pixel behind a sitter in the y-sort
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	terrarium.add_sorted(sp)
	return sp


## The object was taken up or removed: its seats go, anyone sitting there stands up.
func unregister(po: PlacedObject) -> void:
	for s in seats.duplicate():
		if s["po"] != po:
			continue
		seats.erase(s)
		if is_instance_valid(s["chair"]):
			(s["chair"] as Node).queue_free()
		var who = s["taken"]
		if who != null and is_instance_valid(who):
			(who as Person).seat_lost()


func _is_free(s: Dictionary) -> bool:
	return s["taken"] == null or not is_instance_valid(s["taken"])


## Is there a free seat of this kind (meal or decoration)?
func has_free(meal: bool) -> bool:
	for s in seats:
		if bool(s["meal"]) == meal and _is_free(s):
			return true
	return false


## The free seat of this kind nearest to `from` ({} if none). It is not reserved yet: call reserve().
func free_seat(meal: bool, from: Vector2) -> Dictionary:
	var best := {}
	var best_d := INF
	for s in seats:
		if bool(s["meal"]) != meal or not _is_free(s):
			continue
		var d := terrarium.map.anchor(s["cell"]).distance_squared_to(from)
		if d < best_d:
			best_d = d
			best = s
	return best


func reserve(seat: Dictionary, p: Person) -> void:
	seat["taken"] = p


## Frees whatever seat `p` holds.
func release(p: Person) -> void:
	for s in seats:
		if s["taken"] == p:
			s["taken"] = null


func reset_scene() -> void:
	for s in seats:
		if is_instance_valid(s["chair"]):
			(s["chair"] as Node).queue_free()
	seats.clear()


func debug_text() -> String:
	var taken := 0
	for s in seats:
		if not _is_free(s):
			taken += 1
	return "Seats: %d, %d taken." % [seats.size(), taken]
