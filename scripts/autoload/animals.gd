extends Node
## The animals that live at home objects (chickens at the coop), defined in content/creatures/creatures.json. Not residents.
##
## A home object's def lists how many it spawns ('animals': {'chicken': 3}, at most Tuning.ANIMALS_MAX_PER_HOME); they are created when
## it is placed and removed with it. This autoload also gives them cheap pathfinding: ONE AStarGrid2D of the cells animals may walk on
## (land only: never the dock platform or approach, the building footprint or a blocking object), rebuilt only when a worksite
## is placed or removed or the island changes, and a small cache of finished paths, so the cost of an animal is one decision every
## few seconds (one cached lookup, rarely one A* search on a small grid) and a redraw per frame only while it walks.
## At dawn it also makes the coop lay its eggs.

signal clucked(a: Animal)

const PATH := "res://content/creatures/creatures.json"
const CACHE_MAX := 256

var defs := {}
var animals: Array[Animal] = []
var terrarium: Terrarium

var _nav: AStarGrid2D
var _stops: Array[Vector2i] = []
var _doors := {}  # home -> the cell beside it where its animals go in and out
var _cache := {}
var _dirty := true
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	var f := FileAccess.get_file_as_string(PATH) if FileAccess.file_exists(PATH) else ""
	var json := JSON.new()
	if f == "" or json.parse(f) != OK or not json.data is Dictionary:
		push_warning("Animals: %s missing or not valid JSON." % PATH)
		return
	defs = (json.data as Dictionary).get("creatures", {})


func attach(t: Terrarium) -> void:
	terrarium = t
	Worksites.placed.connect(_on_placed)
	Worksites.removed.connect(_on_removed)
	TimeSystem.event_fired.connect(_on_event)
	t.layout_changed.connect(func() -> void: _dirty = true)


func def(kind: String) -> Dictionary:
	return defs.get(kind, {})


# ------------------------------------------------------------------ lifecycle

func _on_placed(ws: Worksite) -> void:
	_dirty = true
	var want: Dictionary = ws.def.get("animals", {})
	for kind in want:
		if not defs.has(str(kind)):
			push_warning("Animals: %s wants unknown creature '%s'." % [ws.id, kind])
			continue
		for i in clampi(int(want[kind]), 0, Tuning.ANIMALS_MAX_PER_HOME):
			spawn(ws, str(kind))


func _on_removed(ws: Worksite) -> void:
	_dirty = true
	for a in animals.duplicate():
		if a.home == ws:
			animals.erase(a)
			a.queue_free()
	_doors.erase(ws)
	ws.set_coop_counts(0, 0)


## A new animal of `kind` at `ws`, standing at the home's door (or from `saved`). Null if the home is full or the kind unknown.
func spawn(ws, kind: String, saved := {}, a: Animal = null) -> Animal:
	if terrarium == null or not defs.has(kind) or count_at(ws) >= Tuning.ANIMALS_MAX_PER_HOME:
		return null
	if a == null:
		a = Animal.new()
	a.terrarium = terrarium
	a.kind = kind
	a.home = ws
	var sl: Dictionary = def(kind).get("sleep", {})
	if saved.has("bed_offset"):
		a.bed_offset = float(saved["bed_offset"])
		a.wake_offset = float(saved.get("wake_offset", 0.0))
	else:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([terrarium.island_seed, ws.tile, kind, count_at(ws), "animal"])
		a.bed_offset = rng.randf_range(-float(sl.get("bed_offset", 20.0)), float(sl.get("bed_offset", 20.0)))
		a.wake_offset = rng.randf_range(-float(sl.get("wake_offset", 15.0)), float(sl.get("wake_offset", 15.0)))
	var door := door_cell(ws)
	if saved.has("x"):
		a.position = Vector2(float(saved["x"]), float(saved["y"]))
	elif door != IslandMap.NO_CELL:
		a.position = terrarium.map.anchor(door)
	else:
		a.position = ws.center()
	a.inside = bool(saved.get("inside", false))
	animals.append(a)
	terrarium._entities.add_child(a)
	if a.inside or a.asleep_by_clock():
		a.place_by_clock()
	notify(ws)
	return a


func count_at(ws) -> int:
	var n := 0
	for a in animals:
		if a.home == ws:
			n += 1
	return n


## An animal went in or out: tell the home so it can show its night or day look.
func notify(ws) -> void:
	if not ws is Worksite:  # the animal house has no night look to switch
		return
	var total := 0
	var inside := 0
	for a in animals:
		if a.home == ws:
			total += 1
			if a.inside:
				inside += 1
	ws.set_coop_counts(total, inside)


func clear_all() -> void:
	for a in animals:
		if is_instance_valid(a):
			a.queue_free()
	animals.clear()
	_doors.clear()
	_dirty = true


## Everyone is in bed or out as the clock says (after loading, and after the clock moved while the game was closed).
func place_all_by_clock() -> void:
	for a in animals:
		a.place_by_clock()


# ------------------------------------------------------------------ eggs

func _on_event(e: String) -> void:
	if e == "dawn":
		lay_eggs()


## The coops lay their eggs now (at dawn; also a debug button).
func lay_eggs() -> void:
	for ws in Worksites.instances:
		if ws.behaviour() == "coop":
			ws.lay_eggs(count_at(ws))


# ------------------------------------------------------------------ clicks

func hit(local_pos: Vector2) -> Animal:
	var best: Animal = null
	for a in animals:
		if is_instance_valid(a) and a.hit_test(local_pos):
			if best == null or a.position.y >= best.position.y:
				best = a
	return best


# ------------------------------------------------------------------ pathfinding (rebuilt only when the layout changes)

## Whether animals may walk on `c`: land that is not the dock, its approach, the home building's plot or a blocked tile.
func _walkable(c: Vector2i) -> bool:
	var m := terrarium.map
	return m.is_land(c) and not m.blocked.has(c) and not m.occ.has_any_ground(c)


func _ensure() -> void:
	if not _dirty or terrarium == null:
		return
	_dirty = false
	_cache.clear()
	_doors.clear()
	var m := terrarium.map
	var g := Tuning.GRID
	_nav = AStarGrid2D.new()
	_nav.region = Rect2i(0, 0, g, g)
	_nav.cell_size = Vector2.ONE
	_nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_nav.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_nav.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_nav.update()
	_stops.clear()
	for y in g:
		for x in g:
			var c := Vector2i(x, y)
			var ok := _walkable(c)
			_nav.set_point_solid(c, not ok)
			# They may CROSS tiles with interaction tags, but never stop on one (nor on a worksite object).
			if ok and not m.occ.has_any_tag(c) and m.occ.occupant_type(c) != Occupancy.Occ.WORKSITE:
				_stops.append(c)
	# Anyone standing where the layout just changed under them is moved to the nearest cell they may stand on.
	for a in animals:
		if is_instance_valid(a) and not a.inside and _nav.is_in_boundsv(a.cell) and _nav.is_point_solid(a.cell):
			var best := IslandMap.NO_CELL
			var bd := 1000000
			for s in _stops:
				var d := (s - a.cell).length_squared()
				if d < bd:
					bd = d
					best = s
			if best != IslandMap.NO_CELL:
				a.position = m.anchor(best)
				a.cell = best


## The cell beside a home object where its animals go in and out: a walkable neighbour, preferably one with no tag.
func door_cell(ws) -> Vector2i:
	if ws == null or terrarium == null:
		return IslandMap.NO_CELL
	_ensure()
	if _doors.has(ws):
		return _doors[ws]
	var best := IslandMap.NO_CELL
	var best_score := 1000000
	for c in ws.cells:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if ws.cells.has(n) or not _nav.is_in_boundsv(n) or _nav.is_point_solid(n):
				continue
			var score := 0 if not terrarium.map.occ.has_any_tag(n) else 1
			if score < best_score:
				best_score = score
				best = n
	_doors[ws] = best
	return best


## A random cell within `radius` of `from` where an animal may stop. NO_CELL if there is none.
func pick_stop(from: Vector2i, radius: int) -> Vector2i:
	_ensure()
	var near: Array[Vector2i] = []
	for s in _stops:
		if s != from and maxi(absi(s.x - from.x), absi(s.y - from.y)) <= radius:
			near.append(s)
	if near.is_empty():
		return IslandMap.NO_CELL
	return near[_rng.randi() % near.size()]


## Waypoints (island-local, excluding the start) for walking from one cell to another, or empty if there is no way. Cached.
func path(from: Vector2i, to: Vector2i) -> PackedVector2Array:
	_ensure()
	if _nav == null or not _nav.is_in_boundsv(from) or not _nav.is_in_boundsv(to) or _nav.is_point_solid(to):
		return PackedVector2Array()
	var key := Vector4i(from.x, from.y, to.x, to.y)
	if _cache.has(key):
		return _cache[key]
	var out := PackedVector2Array()
	if not _nav.is_point_solid(from):
		var ids := _nav.get_id_path(from, to)
		for i in range(1, ids.size()):
			out.append(terrarium.map.anchor(ids[i]))
	if _cache.size() >= CACHE_MAX:
		_cache.clear()
	_cache[key] = out
	return out


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	var list := []
	for a in animals:
		if a is Pet:  # saved by Pets
			continue
		var e := a.get_state()
		e["tile"] = [a.home.tile.x, a.home.tile.y]
		list.append(e)
	var homes := []
	for ws in Worksites.instances:
		if not (ws.def.get("animals", {}) as Dictionary).is_empty():
			homes.append({"tile": [ws.tile.x, ws.tile.y], "n": count_at(ws)})
	return {"list": list, "homes": homes}


## After the worksites are restored: each home gets exactly the animals that were saved for it.
func set_state(d: Dictionary) -> void:
	if terrarium == null:
		return
	clear_all()
	var saved: Array = d.get("list", [])
	var homes: Array = d.get("homes", [])
	for ws in Worksites.instances:
		if (ws.def.get("animals", {}) as Dictionary).is_empty():
			continue
		var want := -1
		for h in homes:
			var t: Array = h.get("tile", [-1, -1])
			if Vector2i(int(t[0]), int(t[1])) == ws.tile:
				want = int(h.get("n", 0))
		if want < 0:  # no record for this home (an old save, a home placed again): the usual number
			_on_placed(ws)
			continue
		var made := 0
		for e in saved:
			var t: Array = e.get("tile", [-1, -1])
			if Vector2i(int(t[0]), int(t[1])) == ws.tile and made < want:
				spawn(ws, str(e.get("kind", "")), e)
				made += 1
		notify(ws)


# ------------------------------------------------------------------ debug

## Debug: one more animal of `kind` at the first home that takes it. Null if none can.
func debug_add(kind := "chicken") -> Animal:
	for ws in Worksites.instances:
		if (ws.def.get("animals", {}) as Dictionary).has(kind):
			var a := spawn(ws, kind)
			if a != null:
				return a
	return null


func debug_remove(kind := "chicken") -> void:
	for i in range(animals.size() - 1, -1, -1):
		if animals[i].kind == kind:
			var a := animals[i]
			animals.remove_at(i)
			var ws = a.home
			a.queue_free()
			if ws != null:
				notify(ws)
			return


func debug_bed_all() -> void:
	for a in animals:
		a.debug_bed()


func debug_wake_all() -> void:
	for a in animals:
		a.debug_wake()


## A one-shot event (someone feeds the chickens near `c`): every chicken within CHICKEN_FEED_RADIUS that is out and awake walks
## once to a spot near it. Nothing runs per frame; after the walk they carry on as before.
func call_chickens(c: Vector2i) -> void:
	for a in animals:
		if is_instance_valid(a) and a.kind == "chicken":
			a.come_to(c)


## The island layout changed (something was placed or removed): rebuild the chickens' walkable grid next time it is needed.
func refresh_layout() -> void:
	_dirty = true
