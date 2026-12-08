extends Node
## Everyone who lives on the island: the cat and the people who moved in.
##
## The data comes from res://content/residents/: residents.json (the cat and the POOL of people who can
## move in), jobs.json (what each resident does for a living) and activities.json (what anyone does in
## their free time). See JOBS_GUIDE.md. The registry here is what the rest of the game asks: who lives
## here, who was clicked, what to save, how attractive the island is. The cat registers herself when she
## is created; people are created by `adopt` (a welcomed candidate), `spawn_person` (loading a save,
## debug).
##
## `Resident.archetype` is the id of the resident's pool entry ("cat" for the cat).

signal changed
## The hidden island appeal changed (a service worker went on or off duty).
signal appeal_changed(value: float)

const PATH := "res://content/residents/residents.json"
const JOBS_PATH := "res://content/residents/jobs.json"
const ACTIVITIES_PATH := "res://content/residents/activities.json"
const PERIODS := ["night", "dawn", "day", "dusk"]

## pool entry id -> Dictionary (the JSON entry): everyone who can arrive on the bus.
var pool := {}
## The cat's entry (name, job, ...).
var cat_entry := {}
## job id -> Dictionary, activity id -> Dictionary (the JSON entries).
var jobs := {}
var activities := {}
## Every resident node (the cat first), in the order they arrived.
var members: Array[Resident] = []

var terrarium: Terrarium
var _next_id := 1
var _rng := RandomNumberGenerator.new()
## Person -> appeal value of the service job they are doing right now.
var _on_duty := {}


func _ready() -> void:
	_rng.randomize()
	_load()


func attach(t: Terrarium) -> void:
	terrarium = t


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("Residents: %s not found." % path)
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		push_warning("Residents: %s is not valid JSON (line %d: %s)." % [path, json.get_error_line(), json.get_error_message()])
		return {}
	return json.data


func _load() -> void:
	pool.clear()
	jobs.clear()
	activities.clear()
	var d := _read_json(PATH)
	cat_entry = d.get("cat", {"name": Tuning.CAT_NAME, "title": "Cat", "job": "fishing"})
	var p: Dictionary = d.get("pool", {})
	for id in p:
		pool[str(id)] = p[id]
	var j: Dictionary = _read_json(JOBS_PATH).get("jobs", {})
	for id in j:
		jobs[str(id)] = j[id]
	var a: Dictionary = _read_json(ACTIVITIES_PATH).get("activities", {})
	for id in a:
		activities[str(id)] = a[id]
	if activities.is_empty():
		activities["idle"] = {"name": "Idle", "status": "Relaxing", "place": "outdoor", "spot": "here", "duration": [6, 14]}
	for id in pool:
		var e: Dictionary = pool[id]
		if not jobs.has(str(e.get("job", ""))):
			push_warning("Residents: '%s' has job '%s', which is not in jobs.json." % [id, e.get("job", "")])
		for act in e.get("activities", {}):
			if not activities.has(str(act)):
				push_warning("Residents: '%s' prefers activity '%s', which is not in activities.json." % [id, act])


## The pool entry (or the cat's) for an archetype id; empty for visitors and unknown ids.
func archetype(id: String) -> Dictionary:
	return cat_entry if id == "cat" else pool.get(id, {})


## "Farmer", "Cat", ...: what the resident is, for lists and tooltips.
func archetype_name(id: String) -> String:
	if id == "":
		return "Visitor"
	var e := archetype(id)
	if e.has("title"):
		return str(e["title"])
	return str(job_for(id).get("title", id.capitalize()))


## The resident's personal name from the pool.
func entry_name(id: String) -> String:
	return str(archetype(id).get("name", id.capitalize()))


## The resident's job as a Dictionary: the job's data with the resident's own overrides applied. Includes
## "id". Empty if the resident has none.
func job_for(id: String) -> Dictionary:
	var e := archetype(id)
	var jid := str(e.get("job", ""))
	if not jobs.has(jid):
		return {}
	var j: Dictionary = (jobs[jid] as Dictionary).duplicate()
	var over: Dictionary = e.get("job_overrides", {})
	for k in over:
		j[k] = over[k]
	j["id"] = jid
	return j


func activity(id: String) -> Dictionary:
	return activities.get(id, {})


## Weight multiplier of an activity at a time of day (TimeSystem.Period).
func suitability(a: Dictionary, period: int) -> float:
	var s: Dictionary = a.get("suitability", {})
	return float(s.get(PERIODS[clampi(period, 0, 3)], 1.0))


## One line about a resident's job for tooltips and the debug panel.
func job_summary(id: String) -> String:
	var j := job_for(id)
	if j.is_empty():
		return "No job"
	if str(j.get("kind", "")) == "service":
		return "%s (service, appeal %.1f)" % [j.get("name", ""), float(j.get("appeal", 0.0))]
	return "%s (resource, %d per cycle)" % [j.get("name", ""), int(j.get("yield", 1))]


## A random pool entry id (repeats allowed; debug use), from the given generator.
func random_archetype(rng: RandomNumberGenerator) -> String:
	var ids: Array = pool.keys()
	ids.sort()
	return "" if ids.is_empty() else str(ids[rng.randi() % ids.size()])


## A pool entry nobody on the island is (and who is not already waiting at the door), or "" if everyone
## in the pool already lives here.
func pick_candidate(rng: RandomNumberGenerator) -> String:
	var taken := {}
	for p in people():
		taken[p.archetype] = true
	if Visits.candidate_node != null:
		taken[Visits.candidate_node.archetype] = true
	var ids: Array = pool.keys().filter(func(id: String) -> bool: return not taken.has(id))
	ids.sort()
	return "" if ids.is_empty() else str(ids[rng.randi() % ids.size()])


## The look a pool entry wears, or "" if it has none (or that art is missing).
func look_of(id: String) -> String:
	var l := str(archetype(id).get("look", ""))
	return l if looks().has(l) else ""


# ------------------------------------------------------------------ appeal

## A service worker went on duty (`value` > 0) or off (0). Event driven: nothing polls.
func set_on_duty(p: Person, value: float) -> void:
	var before := appeal()
	if value > 0.0:
		_on_duty[p] = value
	else:
		_on_duty.erase(p)
	if not is_equal_approx(before, appeal()):
		appeal_changed.emit(appeal())


## The hidden island appeal, 0..1: service workers on duty / Tuning.APPEAL_FULL. See Tuning.purchase_chance.
func appeal() -> float:
	var sum := 0.0
	for p in _on_duty:
		sum += float(_on_duty[p])
	return clampf(sum / Tuning.APPEAL_FULL, 0.0, 1.0)


# ------------------------------------------------------------------ production hooks

## True while resource jobs should not start (the store is full; Phase 3 sets this). Service jobs ignore it.
func resource_jobs_paused() -> bool:
	return false


## A resident finished a resource cycle worth `units`. For now they go straight to the fish count; Phase 2
## replaces this with the single pooled stock.
func produce(_p: Person, units: int) -> void:
	Inventory.add("fish", units)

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

## A welcomed candidate becomes a resident (their pool entry decides their job and day).
func adopt(p: Person) -> void:
	p.role = Person.Role.RESIDENT
	if p.archetype == "" or not pool.has(p.archetype):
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
	p.archetype = arch if pool.has(arch) else random_archetype(_rng)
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
	var look := look_of(a)
	spawn_person(entry_name(a), _rng.randf(), a, terrarium.map.anchor(terrarium.map.entrance), "",
		look if look != "" else pick_look(_rng))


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
