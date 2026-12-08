extends Node
## Everyone who lives on the island: the cat and the people who moved in.
##
## The archetypes (what kinds of people there are, when they are active, what they do) come from
## res://content/residents/residents.json (see its _readme). The registry here is what the rest of the
## game asks: who lives here, who was clicked, what to save. The cat registers herself when she is
## created; people are created by `adopt` (a welcomed candidate), `spawn_person` (loading a save, debug).

signal changed

const PATH := "res://content/residents/residents.json"

## archetype id -> Dictionary (the JSON entry)
var archetypes := {}
## Every resident node (the cat first), in the order they arrived.
var members: Array[Resident] = []

var terrarium: Terrarium
var _next_id := 1
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_load()


func attach(t: Terrarium) -> void:
	terrarium = t


func _load() -> void:
	archetypes.clear()
	if FileAccess.file_exists(PATH):
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(PATH)) == OK and json.data is Dictionary:
			var a: Dictionary = json.data.get("archetypes", {})
			for id in a:
				archetypes[str(id)] = a[id]
		else:
			push_warning("Residents: %s is not valid JSON (line %d: %s)." % [PATH, json.get_error_line(), json.get_error_message()])
	if archetypes.is_empty():
		archetypes["gardener"] = {"name": "Gardener", "activities": [{"type": "wander", "weight": 1}]}


func archetype(id: String) -> Dictionary:
	return archetypes.get(id, {})


func archetype_name(id: String) -> String:
	if id == "cat":
		return "Cat"
	if id == "":
		return "Visitor"
	return str(archetype(id).get("name", id.capitalize()))


## A random archetype id, from the given generator (so a visit's rolls stay in one stream).
func random_archetype(rng: RandomNumberGenerator) -> String:
	var ids: Array = archetypes.keys()
	ids.sort()
	return str(ids[rng.randi() % ids.size()])


func hue_for(id: String, rng: RandomNumberGenerator) -> float:
	var h: Array = archetype(id).get("hue", [])
	if h.size() == 2:
		return rng.randf_range(float(h[0]), float(h[1]))
	return rng.randf()


# ------------------------------------------------------------------ registry

func register(r: Resident) -> void:
	if not members.has(r):
		members.append(r)
		changed.emit()


func unregister(r: Resident) -> void:
	if members.has(r):
		members.erase(r)
		changed.emit()


func people() -> Array[Person]:
	var out: Array[Person] = []
	for m in members:
		if m is Person:
			out.append(m)
	return out


func people_count() -> int:
	return people().size()


## The resident under a point (island-local), cat included; the nearest to the viewer wins.
func hit(local_pos: Vector2) -> Resident:
	var best: Resident = null
	for m in members:
		if is_instance_valid(m) and m.hit_test(local_pos):
			if best == null or m.position.y >= best.position.y:
				best = m
	return best


func _new_id() -> String:
	var id := "r%d" % _next_id
	_next_id += 1
	return id


# ------------------------------------------------------------------ people

## A welcomed candidate becomes a resident of their archetype.
func adopt(p: Person) -> void:
	p.role = Person.Role.RESIDENT
	if p.archetype == "" or not archetypes.has(p.archetype):
		p.archetype = random_archetype(_rng)
	p.resident_id = _new_id()
	register(p)
	p.start_wandering()
	p.queue_redraw()


## A new resident standing at `pos` (island-local).
func spawn_person(vname: String, hue: float, arch: String, pos: Vector2, id := "", look := "") -> Person:
	var p := Person.new()
	p.terrarium = terrarium
	p.display_name = vname
	p.hue = hue
	p.look = look if look != "" else look_for_name(vname)
	p.archetype = arch if archetypes.has(arch) else random_archetype(_rng)
	p.role = Person.Role.RESIDENT
	p.resident_id = id if id != "" else _new_id()
	p.position = pos
	terrarium._entities.add_child(p)
	register(p)
	p.start_wandering()
	return p


## Debug: a new resident of `arch` ("" = random) at the door.
func debug_add(arch := "") -> void:
	if terrarium == null or terrarium.map.entrance == IslandMap.NO_CELL:
		return
	var a := arch if arch != "" else random_archetype(_rng)
	var names: Array = Visits.NAMES
	spawn_person(str(names[_rng.randi() % names.size()]), hue_for(a, _rng), a,
		terrarium.map.anchor(terrarium.map.entrance), "", pick_look(_rng))


func debug_clear() -> void:
	reset_scene()


# ------------------------------------------------------------------ scene reset, saving

## The island is being cleared or replaced: remove every person (the cat is rebuilt by the terrarium).
func reset_scene() -> void:
	for p in people():
		p.queue_free()
	var keep: Array[Resident] = []
	for m in members:
		if not (m is Person):
			keep.append(m)
	members = keep
	changed.emit()


func reset_all() -> void:
	reset_scene()
	_next_id = 1


func get_state() -> Dictionary:
	var list := []
	for p in people():
		list.append(p.get_state())
	var cat_state := {}
	if terrarium != null and terrarium.cat != null:
		cat_state = terrarium.cat.get_state()
	return {"people": list, "next_id": _next_id, "cat": cat_state}


## `legacy` is the old Phase-3 list of residents (visits.residents) that earlier saves hold.
func set_state(d: Dictionary, legacy := []) -> void:
	reset_scene()
	_next_id = int(d.get("next_id", 1))
	if terrarium == null:
		return
	var list: Array = d.get("people", [])
	for r in list:
		var at := Vector2(float(r.get("x", 0.0)), float(r.get("y", 0.0)))
		if not terrarium.map.walkable_at(at):
			var c := terrarium.map.nearest_walkable(terrarium.pos_to_cell(at))
			if c == IslandMap.NO_CELL:
				continue
			at = terrarium.map.anchor(c)
		spawn_person(str(r.get("name", "Resident")), float(r.get("hue", 0.5)), str(r.get("archetype", "")), at,
			str(r.get("id", "")), str(r.get("look", "")))
	if list.is_empty():
		for r in legacy:
			var cc: Array = r.get("cell", [])
			var c2 := Vector2i(int(cc[0]), int(cc[1])) if cc.size() == 2 else terrarium.map.entrance
			c2 = terrarium.map.nearest_walkable(c2)
			if c2 != IslandMap.NO_CELL:
				spawn_person(str(r.get("name", "Resident")), float(r.get("hue", 0.5)), "",
					terrarium.map.anchor(c2))
	changed.emit()


## The cat's saved state from a whole save dictionary: `residents.cat` (version 5), or nothing (older
## saves keep her inside `terrarium.cat`, which Terrarium.set_state still reads).
func saved_cat(save: Dictionary) -> Dictionary:
	var res: Dictionary = save.get("residents", {})
	var c: Variant = res.get("cat", {})
	return c if c is Dictionary else {}


# ------------------------------------------------------------------ looks

## The looks people can have: every `people.<look>.idle` sheet declared in the art lists. Empty means no
## character art (people are then drawn with the code placeholder).
func looks() -> Array:
	var out: Array = []
	for id in Art.ids("people."):
		var parts := str(id).split(".")
		if parts.size() == 3 and parts[2] == "idle":
			out.append(parts[1])
	return out


## A look for a new person, preferring one nobody on the island (resident, candidate) has yet.
func pick_look(rng: RandomNumberGenerator) -> String:
	var all := looks()
	if all.is_empty():
		return ""
	var used := {}
	for p in people():
		used[p.look] = true
	if Visits.candidate_node != null:
		used[Visits.candidate_node.look] = true
	var free: Array = all.filter(func(l: String) -> bool: return not used.has(l))
	var pool: Array = free if not free.is_empty() else all
	return str(pool[rng.randi() % pool.size()])


## The same look every time for a given name (saves from before looks existed).
func look_for_name(vname: String) -> String:
	var all := looks()
	return "" if all.is_empty() else str(all[absi(vname.hash()) % all.size()])
