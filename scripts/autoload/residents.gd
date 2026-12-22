extends Node
## Everyone who lives on the island: Miso (the starting resident) and the people who moved in.
##
## The data comes from res://content/residents/: residents.json (the starting resident and the POOL of people who can
## move in), jobs.json (what each resident does for a living) and activities.json (what anyone does in
## their free time). See JOBS_GUIDE.md. The registry here is what the rest of the game asks: who lives
## here, who was clicked, what to save, how attractive the island is. People are created by `adopt` (a welcomed
## candidate), `spawn_person` (loading a save, debug) and `spawn_starter` (Miso, on every new island).
##
## `Resident.archetype` is the id of the resident's entry (the starting resident's or a pool entry).

signal changed
## The hidden island appeal changed (a service worker went on or off duty).
signal appeal_changed(value: float)
## Someone went into the building, came out, fell asleep or woke up: what the windows show may have changed.
signal occupancy_changed

const PATH := "res://content/residents/residents.json"
const JOBS_PATH := "res://content/residents/jobs.json"
const ACTIVITIES_PATH := "res://content/residents/activities.json"
const PERIODS := ["night", "dawn", "day", "dusk"]

## pool entry id -> Dictionary (the JSON entry): everyone who can arrive on the bus.
var pool := {}
## The starting resident (Miso): not in the pool, so never offered, and never asked to leave.
var starting := {}
## Dirk and anyone else who belongs to a building (see residents.json): not in the pool, not counted as a resident.
var building_residents := {}
const STARTER := "miso"
## job id -> Dictionary, activity id -> Dictionary (the JSON entries).
var jobs := {}
var activities := {}
## Every resident node, in the order they arrived.
var members: Array[Resident] = []

var terrarium: Terrarium
var _next_id := 1
var fresh := {}  ## resident id -> true: moved in and the player has not opened their card yet (the "new" badge; not saved)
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
	starting = d.get("starting", {})
	building_residents = d.get("building_residents", {})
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
	var entries := pool.duplicate()
	entries.merge(starting)
	entries.merge(building_residents)
	for id in entries:
		if str(id).begins_with("_"):
			continue
		var e: Dictionary = entries[id]
		if not jobs.has(str(e.get("job", ""))):
			push_warning("Residents: '%s' has job '%s', which is not in jobs.json." % [id, e.get("job", "")])
		for act in e.get("activities", {}):
			if not activities.has(str(act)):
				push_warning("Residents: '%s' prefers activity '%s', which is not in activities.json." % [id, act])


## The entry (the starting resident's or a pool entry) for an archetype id; empty for visitors and unknown ids.
func archetype(id: String) -> Dictionary:
	if starting.has(id):
		return starting[id]
	if building_residents.has(id):
		return building_residents[id]
	return pool.get(id, {})


## "Farmer", "Fisher", ...: what the resident is, for lists and tooltips.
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
## A job with `by_spot` (fishing) has different numbers per kind of spot ("cliff" or "dock"): `spot_kind` picks
## them; empty = the resident's own preference ("spot_preference" in residents.json: dock, cliff or any; any
## counts as dock, the richer one). The resident's own overrides win over both.
func job_for(id: String, spot_kind := "") -> Dictionary:
	var e := archetype(id)
	var jid := str(e.get("job", ""))
	if not jobs.has(jid):
		return {}
	var j: Dictionary = (jobs[jid] as Dictionary).duplicate()
	var by: Dictionary = j.get("by_spot", {})
	if not by.is_empty():
		if spot_kind == "":
			spot_kind = "cliff" if str(e.get("spot_preference", "any")) == "cliff" else "dock"
		j.merge(by.get(spot_kind, {}), true)
	var over: Dictionary = e.get("job_overrides", {})
	for k in over:
		j[k] = over[k]
	j["id"] = jid
	return j


func activity(id: String) -> Dictionary:
	return activities.get(id, {})


## Preference multiplier of an activity for a resident: first, second and third favourite (residents.json `favourites`, in
## order) use Tuning.FAVOURITE_WEIGHTS, everything else Tuning.FAVOURITE_BASE.
func favourite_weight(arch: String, activity_id: String) -> float:
	var favs: Array = archetype(arch).get("favourites", [])
	var i := favs.find(activity_id)
	if i >= 0 and i < Tuning.FAVOURITE_WEIGHTS.size():
		return Tuning.FAVOURITE_WEIGHTS[i]
	return Tuning.FAVOURITE_BASE


## Can this activity happen right now? `requires` in activities.json: "dock" (the island has a dock to sit on), "coop" (a coop is
## placed), "night" (after dark). Unavailable ones are skipped when choosing and the others renormalise.
func activity_available(a: Dictionary, t: Terrarium) -> bool:
	for req in a.get("requires", []):
		match str(req):
			"dock":
				if t == null or not t.map.fishing_spots.any(func(s: Dictionary) -> bool: return str(s.get("kind", "")) == "dock"):
					return false
			"coop":
				if Worksites.count_of("coop") <= 0:
					return false
			"night":
				if not TimeSystem.is_night():
					return false
	return true


## Weight multiplier of an activity at a time of day (TimeSystem.Period).
func suitability(a: Dictionary, period: int) -> float:
	var s: Dictionary = a.get("suitability", {})
	return float(s.get(PERIODS[clampi(period, 0, 3)], 1.0))


## One line about a resident's job for tooltips and the debug panel.
func job_summary(id: String) -> String:
	var j := job_for(id)
	if j.is_empty():
		return "No job"
	if str(j.get("kind", "")) == "shop":
		return "%s (runs the stall)" % j.get("name", "")
	if str(j.get("kind", "")) == "builder":
		return "%s (builds what you order)" % j.get("name", "")
	if str(j.get("kind", "")) == "service":
		return "%s (service, appeal %.1f)" % [j.get("name", ""), float(j.get("appeal", 0.0))]
	return "%s (resource, %d per cycle)" % [j.get("name", ""), int(j.get("yield", 1))]


## A random pool entry id (repeats allowed; debug use), from the given generator.
func random_archetype(rng: RandomNumberGenerator) -> String:
	var ids: Array = pool.keys()
	ids.sort()
	return "" if ids.is_empty() else str(ids[rng.randi() % ids.size()])


## Pool entry id -> the bus count when that person was declined or left. They are not offered again until
## `Tuning.CANDIDATE_RETURN_BUSES` more buses have come.
var declined := {}


## Residents who count: everyone living here except the building's own people (the shopkeeper).
func resident_count() -> int:
	var n := 0
	for m in members:
		if not (m is Person and building_residents.has((m as Person).archetype)):
			n += 1
	return n


## Does a resident (not a building keeper) live here whose job makes `res`? That unlocks the stall that sells it.
func has_resource_job(res: String) -> bool:
	for p in people():
		if p.role == Person.Role.RESIDENT and not is_building_resident(p.archetype) and str(job_for(p.archetype).get("resource", "")) == res:
			return true
	return false


func is_building_resident(arch: String) -> bool:
	return building_residents.has(arch)


func is_full() -> bool:
	return resident_count() >= resident_cap()


## How many residents the island takes: the main building's places plus the free places of every other building (beds of houses, spots beyond
## a keeper), never more than Tuning.MAX_RESIDENTS.
func resident_cap() -> int:
	var extra := terrarium.house_beds() if terrarium != null else 0
	return mini(Home.resident_cap() + extra, Tuning.MAX_RESIDENTS)


## Who lives in which building (Person -> PlacedObject); anyone not in it lives in the main building. Places are given out in a fixed order:
## first to residents whose job is in a building's `prefers_jobs`, then to everyone else in the order they moved in, buildings by id. The
## starting resident (Miso) and the keepers are never in it. Worked out when asked (bedtime, the book): the answer only changes when residents or
## buildings do, and it is a handful of loops over at most ten people.
func home_assignments() -> Dictionary:
	var out := {}
	if terrarium == null:
		return out
	var free := {}  # building -> places left
	var homes: Array[PlacedObject] = []
	for h in terrarium.houses():
		if terrarium.house_door(h) != IslandMap.NO_CELL:
			homes.append(h)
			free[h] = terrarium.resident_places(h)
	if homes.is_empty():
		return out
	var rest: Array[Person] = []
	for q in people():
		if building_residents.has(q.archetype) or starting.has(q.archetype):
			continue
		var job := str(archetype(q.archetype).get("job", ""))
		var mine: PlacedObject = null
		for h in homes:
			if int(free[h]) > 0 and (Content.placeables[h.def_id].get("prefers_jobs", []) as Array).has(job):
				mine = h
				break
		if mine != null:
			out[q] = mine
			free[mine] = int(free[mine]) - 1
		else:
			rest.append(q)
	for q in rest:
		for h in homes:
			if int(free[h]) > 0:
				out[q] = h
				free[h] = int(free[h]) - 1
				break
	return out


## The building a keeper belongs to (their entry's `building`), if it stands; null otherwise.
func keeper_building(p: Person) -> PlacedObject:
	if terrarium == null or not building_residents.has(p.archetype):
		return null
	return terrarium.placed_of(str(archetype(p.archetype).get("building", "")))


## The building this person sleeps in, or null: the main building. A keeper sleeps in their own building when it `sleeps` "here" (stall keepers
## sleep in the main building without taking one of its places); everyone else as home_assignments() says.
func house_for(p: Person) -> PlacedObject:
	if terrarium == null:
		return null
	if building_residents.has(p.archetype):
		var b := keeper_building(p)
		if b != null and str(Content.placeables[b.def_id].get("sleeps", "home")) == "here" and terrarium.house_door(b) != IslandMap.NO_CELL:
			return b
		return null
	return home_assignments().get(p, null)


## Everyone who lives in a building, its keeper first ("Residents 1/2" on its page).
func occupants(po: PlacedObject) -> Array[Person]:
	var out: Array[Person] = []
	for q in people():
		if building_residents.has(q.archetype) and keeper_building(q) == po:
			out.append(q)
	var homes := home_assignments()
	for q in people():
		if homes.get(q, null) == po:
			out.append(q)
	return out


## Residents who live in the main building (keepers not counted), against its places.
func main_building_count() -> int:
	return resident_count() - home_assignments().size()


## Where this person goes to bed: the door (or stand tile) of their building, or the main building's entrance (NO_CELL if neither exists).
func bed_cell(p: Person) -> Vector2i:
	var h := house_for(p)
	if h != null:
		return terrarium.house_door(h)
	return terrarium.map.entrance if terrarium != null else IslandMap.NO_CELL


## Whether a pool entry may be offered now: not living here, not waiting at the door, not on cooldown, and
## the island meets its `arrival` requirements.
func can_be_offered(id: String) -> bool:
	for p in people():
		if p.archetype == id:
			return false
	if Visits.candidate_node != null and Visits.candidate_node.archetype == id:
		return false
	if declined.has(id) and Visits.bus_count - int(declined[id]) < Tuning.CANDIDATE_RETURN_BUSES:
		return false
	return Home.meets(archetype(id).get("arrival", {}))


## Weighted pick among the people who may be offered: `weight` on the pool entry (default 1), doubled when
## nobody on the island does their job yet. "" if nobody can be offered.
func pick_candidate(rng: RandomNumberGenerator) -> String:
	var ids: Array = pool.keys().filter(can_be_offered)
	ids.sort()
	var jobs_here := {}
	for m in members:
		jobs_here[str(archetype(m.archetype).get("job", ""))] = true
	var total := 0.0
	var weights := []
	for id in ids:
		var e := archetype(id)
		var w := maxf(0.0, float(e.get("weight", 1.0)))
		if not jobs_here.has(str(e.get("job", ""))):
			w *= 2.0
		weights.append(w)
		total += w
	if total <= 0.0:
		return ""
	var roll := rng.randf() * total
	for i in ids.size():
		roll -= weights[i]
		if roll <= 0.0:
			return str(ids[i])
	return str(ids[ids.size() - 1])


## Marks a resident to move out on the next bus (or now, if `now`). The starting resident cannot be asked to leave (see can_leave).
func ask_to_leave(p: Person, now := false) -> void:
	if p == null or p.role != Person.Role.RESIDENT or not can_leave(p):
		return
	p.asked_to_leave = true
	changed.emit()
	if now:
		release(p)


## Whether this resident can be asked to move out (everyone but the starting resident).
func can_leave(p: Person) -> bool:
	return not starting.has(p.archetype) and not building_residents.has(p.archetype)


func cancel_leave(p: Person) -> void:
	p.asked_to_leave = false
	changed.emit()


## The resident stops living here and walks to the dock; what they carry goes into the store first.
func release(p: Person) -> void:
	if p.role != Person.Role.RESIDENT:
		return
	if p.carry > 0:
		Economy.add_stock(p.carry, p.carry_resource())
		p.carry = 0
	set_on_duty(p, 0.0)
	declined[p.archetype] = Visits.bus_count
	unregister(p)
	Worksites.release_owner(p.archetype)
	p.asked_to_leave = false
	p.role = Person.Role.VISITOR
	p.stay_left = 0.0
	Visits.visitors.append(p)
	p.left.connect(Visits._on_left)
	p.leave()
	if terrarium != null:
		terrarium.toast.emit("%s is moving out." % p.display_name)
	changed.emit()


## Called when the bus pulls in: everyone who was asked to leave goes now.
func release_asked() -> void:
	for p in people():
		if p.asked_to_leave:
			release(p)


## True if this entry has a character sheet (res://art/characters).
func has_sheet(id: String) -> bool:
	return str(archetype(id).get("sheet", "")) != ""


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

## True while the jobs that make `res` should not start: that pile of the store is full and has not yet dropped below the resume
## threshold (Economy). Other resources and service jobs ignore it.
func resource_jobs_paused(res: String) -> bool:
	return Economy.jobs_paused(res)


## A resident finished a resource cycle worth `units`: it goes into their hands. They hand it in
## at the door (Resident.hand_over) before resting or doing anything but more of the same job.
## Returns how many they could take.
func produce(p: Resident, units: int) -> int:
	return p.receive(units)


## Debug: everyone hands in what they carry right now, wherever they stand.
func debug_deliver_all() -> void:
	for m in members:
		if is_instance_valid(m):
			m.hand_over()


## Debug: everyone is given `units` to carry (up to what they can hold).
func debug_give_carry(units: int) -> void:
	for m in members:
		if is_instance_valid(m):
			m.receive(units)



# ------------------------------------------------------------------ offline production

## Units per game second this resident brings in while the game is closed: their job's yield per cycle, divided by
## the mean cycle length, times the share of time they spend on it (Tuning.OFFLINE_WORK_FRACTION) times the
## share of the day their chronotype is up. Zero for service jobs and for people without a job. Closed form, so
## it costs nothing per frame and does not depend on frame timing.
func offline_rate(r: Resident) -> float:
	var job := job_for(r.archetype)
	if job.is_empty() or str(job.get("kind", "")) != "resource":
		return 0.0
	if not (job.get("worksites", {}) as Dictionary).is_empty() and Worksites.for_owner(r.archetype) == null:
		return 0.0  # no object placed yet: nothing to work at
	# A coop's output is set by the hens, not by how fast the collector works: one day's laying per game day.
	for ws in Worksites.instances:
		if ws.owner == r.archetype and ws.behaviour() == "coop":
			return float(ws.daily_units()) / maxf(Settings.day_minutes() * 60.0, 1.0)
	var c: Array = job.get("cycle", [20, 40])
	var cycle := (float(c[0]) + float(c[1])) * 0.5 + Tuning.OFFLINE_CYCLE_OVERHEAD
	var active := Schedule.active_share(str(archetype(r.archetype).get("chronotype", "any")))
	return float(job.get("yield", 1)) / maxf(cycle, 1.0) * Tuning.OFFLINE_WORK_FRACTION * active


## Production for `game_seconds` of time away (the caller applies the efficiency and the maximum duration).
## First everyone hands in what they carry, then each resident makes their share; the store takes what fits.
## Returns {"carried": units handed in, "made": units made (before the cap), "stored": total that went in,
## "lost": made - what fit, "by": [{"name", "units"}]}. Sales, buses and construction do not run offline.
func simulate_offline(game_seconds: float) -> Dictionary:
	var carried := 0
	for m in members:
		if is_instance_valid(m) and m.carry > 0:
			var put := Economy.add_stock(m.carry, m.carry_resource())
			m.carry -= put
			carried += put
			m.queue_redraw()
	var made := {}
	var total := 0
	for m in members:
		if not is_instance_valid(m):
			continue
		var n := int(offline_rate(m) * maxf(game_seconds, 0.0))
		if n > 0:
			made[m] = n
			total += n
	var stored := 0
	var per_res := {}  # resource -> units made
	for m in made:
		per_res[m.carry_resource()] = int(per_res.get(m.carry_resource(), 0)) + int(made[m])
	for res in per_res:
		stored += Economy.add_stock(int(per_res[res]), str(res))
	var by: Array = []
	for m in made:
		# Everyone's share of what fitted, rounded down (the last bit goes to nobody in particular).
		by.append({"name": m.display_name, "units": int(float(made[m]) * float(stored) / float(total))})
	return {"carried": carried, "made": total, "stored": stored + carried, "lost": total - stored, "by": by}


## "Miso brought in 12 fish, Bram 5 ..." for the welcome-back message ("" if nothing).
func offline_text(report: Dictionary) -> String:
	if int(report["stored"]) <= 0 and int(report["lost"]) <= 0:
		return ""
	var parts := PackedStringArray()
	for e in report["by"]:
		if int(e["units"]) > 0:
			parts.append("%s %d" % [e["name"], e["units"]])
	var s := "%d things were brought in while you were away" % report["stored"]
	s += " (%s)" % ", ".join(parts) if not parts.is_empty() else ""
	if int(report["lost"]) > 0:
		s += ". The store filled up, so %d more had nowhere to go" % report["lost"]
	return s + "."


## Debug: one line per resident - job, what they carry, and what they would make per hour away.
func debug_text() -> String:
	var lines := PackedStringArray()
	var per_hour := 0.0
	for m in members:
		if not is_instance_valid(m):
			continue
		var rate := offline_rate(m) * 3600.0
		per_hour += rate
		lines.append("%s: %s, carries %d/%d, offline %.1f/h%s" % [m.display_name, job_summary(m.archetype),
			m.carry, m.carry_capacity(), rate, ", on break" if m is Person and (m as Person)._resting else ""])
		if m is Person:
			lines.append("   sleep: %s" % sleep_text(m as Person))
	lines.append("Offline total %.1f %s/h at full efficiency; away time counts x%.2f, at most %d h." % [per_hour, "units",
		Tuning.OFFLINE_EFFICIENCY, int(Tuning.OFFLINE_CAP_SECONDS / 3600.0)])
	return "\n".join(lines)

# ------------------------------------------------------------------ registry

func is_new(p: Person) -> bool:
	return fresh.has(p.resident_id)


func mark_seen(p: Person) -> void:
	if fresh.erase(p.resident_id):
		changed.emit()


func register(r: Resident) -> void:
	if not members.has(r):
		members.append(r)
		# Someone whose job needs a worksite (a farm plot ...) gets it placed now, or already has it from the save.
		if r is Person and (r as Person).role == Person.Role.RESIDENT:
			Worksites.ensure_for(r.archetype)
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


## The resident under a point (island-local); the nearest to the viewer wins.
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
	fresh[p.resident_id] = true
	roll_sleep_offsets(p)
	register(p)
	p._schedule_next()
	p.start_wandering()
	p.queue_redraw()


## Picks the resident's own bed and wake offsets (clock minutes) from a generator seeded by the island and their id, so
## the same resident on the same island always gets the same ones. Saved with them afterwards.
func roll_sleep_offsets(p: Person) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([terrarium.island_seed if terrarium != null else 0, p.resident_id, "sleep"])
	p.bed_offset = rng.randf_range(-Tuning.SLEEP_BED_OFFSET, Tuning.SLEEP_BED_OFFSET)
	p.wake_offset = rng.randf_range(-Tuning.SLEEP_WAKE_OFFSET, Tuning.SLEEP_WAKE_OFFSET)


## A new resident standing at `pos` (island-local). `offsets` = the saved [bed, wake] sleep offsets, if any.
func spawn_person(vname: String, hue: float, arch: String, pos: Vector2, id := "", carried := 0, leaving := false, offsets := []) -> Person:
	var p := Person.new()
	p.terrarium = terrarium
	p.display_name = vname
	p.hue = hue
	p.archetype = arch if pool.has(arch) or starting.has(arch) or building_residents.has(arch) else random_archetype(_rng)
	p.role = Person.Role.RESIDENT
	p.resident_id = id if id != "" else _new_id()
	p.position = pos
	p.carry = carried
	p.asked_to_leave = leaving
	if offsets.size() == 2:
		p.bed_offset = float(offsets[0])
		p.wake_offset = float(offsets[1])
	else:
		roll_sleep_offsets(p)
	terrarium._entities.add_child(p)
	register(p)
	p.start_wandering()
	return p


## The building's own person leaves with the building.
func remove_keeper(p: Person) -> void:
	if is_instance_valid(p):
		p.prepare_removal()
		unregister(p)
		p.queue_free()


## Debug: a new resident of `arch` ("" = random) at the door.
func debug_add(arch := "") -> void:
	if terrarium == null or terrarium.map.entrance == IslandMap.NO_CELL:
		return
	var a := arch if arch != "" else random_archetype(_rng)
	spawn_person(entry_name(a), _rng.randf(), a, terrarium.map.anchor(terrarium.map.entrance))


## The starting resident (Miso) on a new island: near the middle, as a normal resident. Does nothing if they are already here.
func spawn_starter() -> void:
	if terrarium == null or not starting.has(STARTER):
		return
	for p in people():
		if p.archetype == STARTER:
			return
	var c := terrarium.open_cell_near(Vector2i(roundi(terrarium.map.centroid_cell.x), roundi(terrarium.map.centroid_cell.y)))
	if c == IslandMap.NO_CELL:
		return
	var e := archetype(STARTER)
	spawn_person(str(e.get("name", "Miso")), 0.5, STARTER, terrarium.map.anchor(c), STARTER)


## After loading a save: the starting resident is always on the island (a save without them gets them back).
func ensure_starter() -> void:
	spawn_starter()


func debug_clear() -> void:
	reset_scene()
	Worksites.prune_orphans()
	spawn_starter()


# ------------------------------------------------------------------ scene reset, saving

## The island is being cleared or replaced: remove every person (the starting resident is made again by spawn_starter).
func reset_scene() -> void:
	fresh.clear()
	for p in people():
		p.queue_free()
	members.clear()
	changed.emit()


func reset_all() -> void:
	reset_scene()
	_next_id = 1
	declined.clear()


func get_state() -> Dictionary:
	var list := []
	for p in people():
		list.append(p.get_state())
	return {"people": list, "next_id": _next_id, "declined": declined}


func set_state(d: Dictionary) -> void:
	reset_scene()
	_next_id = int(d.get("next_id", 1))
	declined = (d.get("declined", {}) as Dictionary).duplicate()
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
		var offs: Array = [float(r["bed_offset"]), float(r["wake_offset"])] if r.has("bed_offset") and r.has("wake_offset") else []
		var person := spawn_person(str(r.get("name", "Resident")), float(r.get("hue", 0.5)), str(r.get("archetype", "")), at,
			str(r.get("id", "")), int(r.get("carry", 0)), bool(r.get("leaving", false)), offs)
		person.place_by_clock()  # whoever's bedtime it is starts in bed (no walk there is simulated)
	changed.emit()
	Worksites.prune_orphans()




# ------------------------------------------------------------------ sleep and the windows

func notify_occupancy() -> void:
	occupancy_changed.emit()


## On launch (and after the clock moved while the game was closed): everyone is in bed or up as the clock says.
func place_all_by_clock() -> void:
	for p in people():
		p.place_by_clock()


## True if someone is awake inside the main building and it is not full daylight (night, dusk, dawn): the windows are lit.
## `who` (an archetype id) asks about one resident only.
func lit_inside(who := "") -> bool:
	if TimeSystem.daylight() >= Tuning.WINDOW_LIT_MAX_DAYLIGHT:
		return false
	for p in people():
		if p.is_awake_inside() and (who == "" or p.archetype == who) and house_for(p) == null:  # in the main building, not another building
			return true
	return false


## True if someone is asleep inside (`who`: one archetype only).
func asleep_inside(who := "") -> bool:
	for p in people():
		if p.is_asleep_inside() and (who == "" or p.archetype == who) and house_for(p) == null:  # in the main building, not another building
			return true
	return false


## "day  bed 22:12  wake 06:41  (+12 / +11 min)  ASLEEP_INSIDE" for the debug panel.
func sleep_text(p: Person) -> String:
	return "%s  bed %s  wake %s  (offsets %+.0f / %+.0f min)  %s" % [str(archetype(p.archetype).get("chronotype", "any")),
		Schedule.clock_text(p.bed_time()), Schedule.clock_text(p.wake_time()), p.bed_offset, p.wake_offset, p.sleep_state_name()]


## Debug: bedtime or wake time now, for one resident or (null) for everyone.
func debug_bed(p: Person = null) -> void:
	for m in people():
		if p == null or m == p:
			m.debug_bed()


func debug_wake(p: Person = null) -> void:
	for m in people():
		if p == null or m == p:
			m.debug_wake()


## Debug: why each pool entry can or cannot be offered right now.
func offer_report() -> String:
	var parts := PackedStringArray()
	for id in pool:
		var why := "ok"
		if members.any(func(m: Resident) -> bool: return m.archetype == id):
			why = "lives here"
		elif Visits.candidate_node != null and Visits.candidate_node.archetype == id:
			why = "waiting"
		elif declined.has(id) and Visits.bus_count - int(declined[id]) < Tuning.CANDIDATE_RETURN_BUSES:
			why = "cooldown"
		elif not Home.meets(archetype(id).get("arrival", {})):
			why = "arrival"
		parts.append("%s=%s" % [id, why])
	return ", ".join(parts)


## Debug: pretend the game was closed for `hours` of real time (the efficiency and the maximum duration apply);
## production only - weeds and the clock are not moved. Returns the welcome-back text.
func debug_offline(hours: float) -> String:
	var counted := minf(hours * 3600.0, Tuning.OFFLINE_CAP_SECONDS) * Tuning.OFFLINE_EFFICIENCY
	var text := offline_text(simulate_offline(counted))
	if terrarium != null:
		terrarium.toast.emit(text if text != "" else "Nothing was produced.")
	return text


## "napping, reading, sketching": the resident's three favourite activities by display name (residents.json `favourites`).
func favourites_text(arch: String) -> String:
	var out := PackedStringArray()
	for id in archetype(arch).get("favourites", []):
		out.append(str(activity(str(id)).get("name", id)).to_lower())
	return ", ".join(out) if not out.is_empty() else "anything"
