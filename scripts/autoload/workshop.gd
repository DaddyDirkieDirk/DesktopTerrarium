extends Node
## The workshop (Phase 7): its keeper Markus BUILDS everything the player places. The player picks a spot with the ghost (and pays), the order
## goes into a queue, the tiles are reserved (Occ.PENDING, so nothing else can be placed there), and Markus walks to the spots one by one, works
## for BUILD_SECONDS at each and then the object appears. Without a workshop work objects are placed instantly (Phase 6) and decorations cannot
## be bought.
##
## Event driven: no timer or polling here. Orders come from the placement mode and the book, Markus reports back when he reaches his post,
## finishes a spot or goes to bed. A spot that has become invalid when he arrives cancels the order and refunds it.
##
## A job is a Dictionary: {kind: "place" | "worksite", id, owner (worksites), tile: Vector2i, o, cost, cells: Array[Vector2i]}.

signal changed

class Marker extends Node2D:
	## The "to be built" sign: the footprint outlined and a faint copy of the sprite. Drawn once, never redrawn.
	var cells: Array[Vector2i] = []
	var map: IslandMap
	var art := {}
	var anchor_px := Vector2(8, 16)

	func _draw() -> void:
		for c in cells:
			var poly := map.cell_polygon(c)
			draw_colored_polygon(poly, Color(0.85, 0.7, 0.4, 0.22))
			var closed := poly.duplicate()
			closed.append(poly[0])
			draw_polyline(closed, Color(0.85, 0.7, 0.4, 0.9), 1.0)
		var tex := PlacedObject.atlas_texture(art)
		if tex != null:
			var r: Array = art.get("rect", [0, 0, 16, 16])
			var pos := PlacedObject.world_pos(map, cells)
			var rect := Rect2(pos - anchor_px, Vector2(float(r[2]), float(r[3])))
			draw_texture_rect_region(tex, rect, Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])), Color(1, 1, 1, 0.35))

var terrarium: Terrarium
var building: PlacedObject
var keeper: Person
var jobs: Array[Dictionary] = []
## Set by the keeper: standing at his post, and away building.
var at_post := false
var on_trip := false
var built_total := 0  ## how many things Markus has built (debug / the page)
var inventory := {}  ## decoration id -> count: removed or bought but unplaced decorations (placing one costs nothing)

var _markers := {}  ## job uid -> Marker
var _next_uid := 1
var _saved_jobs: Array = []


func attach(t: Terrarium) -> void:
	terrarium = t


# ------------------------------------------------------------------ the building

func exists() -> bool:
	return building != null and is_instance_valid(building)


func cells_tagged(tag: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not exists():
		return out
	for a in Occupancy.access_cells(Content.placeable_def(building.def_id), building.tile, building.orientation):
		if str(a["tag"]) == tag:
			out.append(a["cell"])
	return out


func post_cell() -> Vector2i:
	var c := cells_tagged("stand")
	return c[0] if not c.is_empty() else IslandMap.NO_CELL


func state() -> String:
	if not exists():
		return "none"
	if keeper == null or not is_instance_valid(keeper) or keeper.is_sleeping():
		return "asleep"
	if on_trip:
		return "building"
	if not at_post:
		return "away"
	return "waiting" if not jobs.is_empty() else "idle"


func state_text() -> String:
	match state():
		"building":
			return "Out building"
		"waiting":
			return "About to head out"
		"idle":
			return "In the workshop, no orders"
		"asleep":
			return "Asleep, orders wait for the morning"
		"away":
			return "Away from the workshop"
	return "No workshop"


func inv_count(id: String) -> int:
	return int(inventory.get(id, 0))


func inv_add(id: String, n := 1) -> void:
	inventory[id] = inv_count(id) + n
	changed.emit()


## Takes one out of the inventory (false if there is none).
func inv_take(id: String) -> bool:
	if inv_count(id) <= 0:
		return false
	inventory[id] = inv_count(id) - 1
	if inventory[id] <= 0:
		inventory.erase(id)
	changed.emit()
	return true


## Decorations are sold here and built by the keeper; with no workshop they cannot be bought.
func handles(id: String) -> bool:
	return exists() and str((Content.placeables.get(id, {}) as Dictionary).get("category", "")) == "decoration"


## The catalogue: decoration ids in file order.
func catalogue() -> Array[String]:
	var out: Array[String] = []
	for id in Content.placeables:
		if str(Content.placeables[id].get("category", "")) == "decoration":
			out.append(str(id))
	return out


# ------------------------------------------------------------------ orders

func is_work(job: Dictionary) -> bool:
	return str(job["kind"]) == "worksite" or str(job.get("what", "")) == "worksite"


func def_of(job: Dictionary) -> Dictionary:
	return Worksites.place_def(str(job["id"])) if is_work(job) else Content.placeable_def(str(job["id"]))


func job_name(job: Dictionary) -> String:
	if is_work(job):
		return str(Worksites.defs.get(str(job["id"]), {}).get("name", job["id"])).to_lower()
	return str(Content.placeables.get(str(job["id"]), {}).get("name", job["id"])).to_lower()


## A decoration order (already paid by the placement mode).
func queue_place(id: String, tile: Vector2i, o: int, cost: int, from_inventory := false) -> Dictionary:
	return _queue({"kind": "place", "id": id, "owner": "", "tile": tile, "o": o, "cost": cost, "inv": from_inventory})


## A work object order for `owner` (free).
func queue_worksite(wid: String, owner: String, tile: Vector2i, o: int) -> Dictionary:
	return _queue({"kind": "worksite", "id": wid, "owner": owner, "tile": tile, "o": o, "cost": 0})


func _queue(job: Dictionary) -> Dictionary:
	job["uid"] = _next_uid
	_next_uid += 1
	var cells: Array[Vector2i] = Occupancy.footprint_cells(def_of(job), job["tile"], int(job["o"]))
	job["cells"] = cells
	if str(job["kind"]) != "remove":
		_reserve(job)
	else:
		job["from_cells"] = cells
	jobs.append(job)
	changed.emit()
	check_jobs()
	return job


func _reserve(job: Dictionary) -> void:
	if terrarium == null:
		return
	for c in job["cells"]:
		terrarium.map.occ.set_occupant(c, Occupancy.Occ.PENDING, null)
	var m := Marker.new()
	m.map = terrarium.map
	m.cells = job["cells"]
	if not is_work(job):
		var e: Dictionary = Content.placeables.get(str(job["id"]), {})
		m.art = e.get("art", {})
		var r: Array = (m.art as Dictionary).get("rect", [0, 0, 16, 16])
		var an: Array = e.get("anchor", [r[2] / 2, r[3]])
		m.anchor_px = Vector2(float(an[0]), float(an[1]))
	m.z_index = 5
	terrarium.add_child(m)
	_markers[int(job["uid"])] = m


func _release(job: Dictionary) -> void:
	if terrarium != null:
		for c in job["cells"]:
			if terrarium.map.occ.occupant_type(c) == Occupancy.Occ.PENDING:
				terrarium.map.occ.clear_occupant(c)
	if _markers.has(int(job["uid"])):
		var m: Node = _markers[int(job["uid"])]
		_markers.erase(int(job["uid"]))
		if is_instance_valid(m):
			m.queue_free()


func has_job(job: Dictionary) -> bool:
	return jobs.has(job)


func next_job() -> Dictionary:
	return jobs[0] if not jobs.is_empty() else {}


func pending_for(owner: String, def_id: String) -> int:
	var n := 0
	for j in jobs:
		if str(j["kind"]) == "worksite" and str(j["owner"]) == owner and str(j["id"]) == def_id:
			n += 1
	return n


## Where Markus stands to build `job`: the free walkable tile beside its footprint that is nearest to `from`.
func stand_for(job: Dictionary, from: Vector2i, at_old_spot := false) -> Vector2i:
	var best := IslandMap.NO_CELL
	var best_d := 1 << 30
	var own: Array = job["from_cells"] if at_old_spot else job["cells"]
	for c in own:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if own.has(n) or not terrarium.map.is_walkable(n) or terrarium.map.is_blocked(n) or terrarium.map.occ.is_occupied(n):
				continue
			var dist := absi(n.x - from.x) + absi(n.y - from.y)
			if dist < best_d:
				best_d = dist
				best = n
	return best

## Put a decoration away: Markus walks over, takes it up and half its price comes back.
func queue_remove_placed(po: PlacedObject) -> Dictionary:
	if not exists() or targeted(po):
		return {}
	return _queue({"kind": "remove", "what": "place", "id": po.def_id, "owner": "", "tile": po.tile, "o": po.orientation, "cost": 0, "target": po})


## Put a spare work object away (the ones nobody owns). No refund; it was free.
func queue_remove_worksite(ws: Worksite) -> Dictionary:
	if not exists() or targeted(ws) or ws.owner != "":
		return {}
	return _queue({"kind": "remove", "what": "worksite", "id": ws.id, "owner": "", "tile": ws.tile, "o": ws.orientation, "cost": 0, "target": ws})


## Move a decoration or a work object: Markus walks to it, picks it up (it keeps its state), carries it and puts it down at the new spot. Free; if the new spot is no
## longer valid when he gets there it goes back where it was. Until he has picked it up it stays where it is, and the new tiles are reserved.
func queue_move(obj: Object, tile: Vector2i, o: int) -> Dictionary:
	if not exists() or targeted(obj):
		return {}
	var work := obj is Worksite
	var j := {"kind": "move", "what": "worksite" if work else "place", "id": (obj as Worksite).id if work else (obj as PlacedObject).def_id,
		"owner": (obj as Worksite).owner if work else "", "tile": tile, "o": o, "cost": 0, "target": obj,
		"from_tile": (obj as Worksite).tile if work else (obj as PlacedObject).tile, "from_o": (obj as Worksite).orientation if work else (obj as PlacedObject).orientation}
	var from_cells: Array[Vector2i] = []
	from_cells.assign((obj as Worksite).cells if work else (obj as PlacedObject).cells)
	j["from_cells"] = from_cells
	return _queue(j)


## Something already has an order on it.
func targeted(obj: Object) -> bool:
	for j in jobs:
		if j.get("target") == obj:
			return true
	return false


## Markus does the first half of a removal or a move: the object is taken up. A removal is then done; a move goes on to the new spot.
func pickup(job: Dictionary) -> void:
	var tgt = job.get("target")
	if not jobs.has(job) or tgt == null or not is_instance_valid(tgt):
		jobs.erase(job)
		_release(job)
		changed.emit()
		return
	if str(job["kind"]) == "move":  # lifted, not destroyed: stock, crops, chickens' home all stay with it
		if is_work(job):
			Worksites.lift(tgt as Worksite)
		else:
			terrarium.lift_placed(tgt as PlacedObject)
			terrarium.spawn_fx("dust", (tgt as PlacedObject).position)
		job["held"] = tgt
	elif is_work(job):
		Worksites.remove(tgt as Worksite)
	else:
		var po := tgt as PlacedObject
		var back := int(floor(float(int(Content.placeables.get(po.def_id, {}).get("cost", 0))) * Tuning.REFUND_FRACTION))
		terrarium.remove_placed(po)
		terrarium.spawn_fx("dust", po.position)
		if str(job["kind"]) == "remove" and back > 0:
			Economy.add_money(back)
	if str(job["kind"]) == "remove":
		jobs.erase(job)
		_release(job)
		SaveSystem.save_game()
	else:
		job["picked"] = true
		job.erase("target")
	changed.emit()


func needs_pickup(job: Dictionary) -> bool:
	return (str(job["kind"]) == "remove" or str(job["kind"]) == "move") and not bool(job.get("picked", false))


## Markus reached the spot and finished: the object appears (or, if the spot is no longer valid, the order is refunded).
func finish(job: Dictionary) -> bool:
	var i := jobs.find(job)
	if i < 0 or terrarium == null:
		return false
	jobs.remove_at(i)
	_release(job)
	var def := def_of(job)
	if str(job["kind"]) == "move" and job.has("held"):
		_finish_move(job, def)
		return true
	var r := terrarium.map.can_place_plus(def, job["tile"], int(job["o"]), terrarium.people_cells())
	if not r["ok"] and str(job["kind"]) == "move":
		var back := terrarium.map.can_place_plus(def, job["from_tile"], int(job["from_o"]), terrarium.people_cells())
		if back["ok"]:
			terrarium.place_object(str(job["id"]), job["from_tile"], int(job["from_o"]))
			terrarium.toast.emit("Markus could not use the new spot, so the %s is back where it was." % job_name(job))
		else:
			Economy.add_money(int(Content.placeables.get(str(job["id"]), {}).get("cost", 0)))
			terrarium.toast.emit("Markus could not place the %s again; its price was refunded." % job_name(job))
		changed.emit()
		return false
	if not r["ok"]:
		_refund(job)
		terrarium.toast.emit("Markus could not build the %s there: %s." % [job_name(job), Placement.reason_text(str(r["reason"])).to_lower()])
		changed.emit()
		return false
	if is_work(job):
		var owner := str(job["owner"])
		var here := false
		for p in Residents.people():
			if p.archetype == owner:
				here = true
		terrarium.place_worksite(str(job["id"]), owner if here else "", job["tile"], int(job["o"]), r)
	else:
		terrarium.place_object(str(job["id"]), job["tile"], int(job["o"]))
	built_total += 1
	changed.emit()
	return true


## Markus puts down what he carried (a decoration or work object, still the same object): at the new spot, or back at the old one if the new one is taken.
func _finish_move(job: Dictionary, def: Dictionary) -> void:
	var held = job["held"]
	if held == null or not is_instance_valid(held):
		changed.emit()
		return
	var to_tile: Vector2i = job["tile"]
	var to_o := int(job["o"])
	var r := terrarium.map.can_place_plus(def, to_tile, to_o, terrarium.people_cells())
	if not r["ok"]:
		to_tile = job["from_tile"]
		to_o = int(job["from_o"])
		r = terrarium.map.can_place_plus(def, to_tile, to_o, terrarium.people_cells())
		terrarium.toast.emit("Markus could not use the new spot, so the %s is back where it was." % job_name(job))
	_drop_held(held, to_tile, to_o, r)
	built_total += 1
	changed.emit()


## Puts a lifted object down. If even the spot it came from is gone, it is removed (a decoration goes to the inventory).
func _drop_held(held: Object, tile: Vector2i, o: int, r: Dictionary) -> void:
	if held is Worksite:
		if bool(r["ok"]):
			Worksites.drop(held as Worksite, tile, o, r)
			terrarium._make_room(r["cells"])
			terrarium.spawn_fx("dust", terrarium.map.anchor((r["cells"] as Array)[0]))
			SaveSystem.save_game()
		else:
			Worksites.remove(held as Worksite)
	else:
		var po := held as PlacedObject
		if bool(r["ok"]):
			terrarium.drop_placed(po, tile, o)
		else:
			var id := po.def_id
			terrarium.remove_placed(po)
			inv_add(id)


func _refund(job: Dictionary) -> void:
	if bool(job.get("inv", false)):  # it was paid with an inventory item: the item comes back
		inv_add(str(job["id"]))
	elif int(job.get("cost", 0)) > 0:
		Economy.add_money(int(job["cost"]))


## The player cancels an order: the spot is freed and the price comes back in full.
func cancel_job(job: Dictionary) -> void:
	var i := jobs.find(job)
	if i < 0:
		return
	jobs.remove_at(i)
	_release(job)
	if job.has("held") and is_instance_valid(job["held"]):  # already picked up: it goes back where it was
		var def := def_of(job)
		_drop_held(job["held"], job["from_tile"], int(job["from_o"]), terrarium.map.can_place_plus(def, job["from_tile"], int(job["from_o"]), terrarium.people_cells()))
	else:
		_refund(job)
	changed.emit()
	SaveSystem.save_game()


## If Markus is at his post and idle (and awake), he heads out.
func check_jobs() -> void:
	if not exists() or keeper == null or not is_instance_valid(keeper) or not at_post or on_trip or jobs.is_empty():
		return
	if keeper.is_sleeping():
		return
	keeper.begin_build()


func keeper_changed() -> void:
	changed.emit()
	check_jobs()


# ------------------------------------------------------------------ placing and removing the workshop

func on_placed(po: PlacedObject, with_effect := true) -> void:
	building = po
	at_post = false
	on_trip = false
	_ensure_keeper(with_effect)
	changed.emit()
	if keeper != null and with_effect:
		keeper.start_shift_now()


## The workshop was moved (Phase 3): same orders, same keeper; he goes to the new post.
func on_moved(po: PlacedObject) -> void:
	if po != building:
		return
	at_post = false
	changed.emit()
	if keeper != null and is_instance_valid(keeper):
		keeper.start_shift_now()


## The workshop is being removed: every order is refunded and Markus goes.
func on_removed(po: PlacedObject) -> void:
	if po != building:
		return
	for j in jobs.duplicate():
		jobs.erase(j)
		_release(j)
		_refund(j)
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
	var arch := str(Content.placeables.get(building.def_id, {}).get("staff", "markus"))
	var c := post_cell()
	if c == IslandMap.NO_CELL:
		return
	var e := Residents.archetype(arch)
	keeper = Residents.spawn_person(str(e.get("name", "Markus")), 0.5, arch, terrarium.map.anchor(c), arch)
	if with_effect:
		terrarium.spawn_fx("sparkle", keeper.position)
	keeper.place_by_clock()


func after_load() -> void:
	if exists():
		_ensure_keeper(false)
	var saved := _saved_jobs
	_saved_jobs = []
	for d in saved:
		var job := {"kind": str(d.get("kind", "place")), "id": str(d.get("id", "")), "owner": str(d.get("owner", "")),
			"tile": Vector2i(int(d["tile"][0]), int(d["tile"][1])), "o": int(d.get("o", 0)), "cost": int(d.get("cost", 0)), "inv": bool(d.get("inv", false))}
		if job["kind"] == "remove" or job["kind"] == "move":
			_load_edit_job(job, d)
			continue
		var ok := exists() and terrarium != null and (Worksites.defs.has(job["id"]) if is_work(job) else Content.placeables.has(job["id"]))
		if ok:
			var r := terrarium.map.can_place(def_of(job), job["tile"], int(job["o"]))
			ok = bool(r["ok"])
		if ok:
			_queue(job)
		else:
			_refund(job)
	changed.emit()

## A saved removal or move: find its object again by tile. A move whose object was already taken up is placed at the new spot, or back at the old one.
func _load_edit_job(job: Dictionary, d: Dictionary) -> void:
	if not exists() or terrarium == null:
		return
	job["what"] = str(d.get("what", "place"))
	var ft := Vector2i(int(d["from_tile"][0]), int(d["from_tile"][1]))
	if bool(d.get("picked", false)):
		var r := terrarium.map.can_place(def_of(job), job["tile"], int(job["o"]))
		if bool(r["ok"]):
			job["picked"] = true
			job["from_tile"] = ft
			job["from_o"] = int(d.get("from_o", 0))
			_queue(job)
		else:
			terrarium.place_object(str(job["id"]), ft, int(d.get("from_o", 0)))
		return
	var tgt: Object = null
	if is_work(job):
		for ws in Worksites.instances:
			if ws.id == job["id"] and ws.tile == ft:
				tgt = ws
	else:
		for po in terrarium.placed:
			if po.def_id == job["id"] and po.tile == ft:
				tgt = po
	if tgt == null:
		return
	job["target"] = tgt
	if job["kind"] == "move":
		job["from_tile"] = ft
		job["from_o"] = int(d.get("from_o", 0))
		var fc: Array[Vector2i] = []
		fc.assign(tgt.cells)
		job["from_cells"] = fc
	_queue(job)


func reset_scene() -> void:
	for j in jobs.duplicate():
		_release(j)
	jobs.clear()
	inventory.clear()
	_markers.clear()
	building = null
	keeper = null
	at_post = false
	on_trip = false


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	var out := []
	for j in jobs:
		if str(j["kind"]) == "remove" or str(j["kind"]) == "move":
			if not is_instance_valid(j.get("held")) and not is_instance_valid(j.get("target")):
				continue
			var t: Vector2i = j["from_tile"] if j.has("from_tile") else j["tile"]
			out.append({"kind": j["kind"], "what": j["what"], "id": j["id"], "tile": [j["tile"].x, j["tile"].y], "o": j["o"], "cost": 0,
				"target_tile": [t.x, t.y], "picked": false, "from_tile": [t.x, t.y], "from_o": int(j.get("from_o", 0))})
			continue
		out.append({"kind": j["kind"], "id": j["id"], "owner": j["owner"], "tile": [j["tile"].x, j["tile"].y], "o": j["o"], "cost": j["cost"], "inv": bool(j.get("inv", false))})
	return {"jobs": out, "built": built_total, "inventory": inventory.duplicate()}


func set_state(d: Dictionary) -> void:
	_saved_jobs = d.get("jobs", [])
	inventory.clear()
	for k in d.get("inventory", {}):
		if int(d["inventory"][k]) > 0:
			inventory[str(k)] = int(d["inventory"][k])
	built_total = int(d.get("built", 0))


func debug_text() -> String:
	return "Workshop: %s. %d order(s) waiting, %d built." % [state_text(), jobs.size(), built_total]
