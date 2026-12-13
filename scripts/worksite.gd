class_name Worksite
extends RefCounted
## One placed worksite object (a farm plot, later a beehive ...): which def it is, who owns it, where it stands and
## its working state. Pure data plus the rules of its behaviour; the manager (autoload Worksites) places and
## removes it, CropView nodes draw its crops and the terrarium draws its ground plate.
## The tiles it covers hold the WORKSITE occupant in the occupancy layer; its crops are part of its own state.

enum { EMPTY, TILLED, PLANTED }

var id := ""  # def id, e.g. "farm_plot"
var def := {}  # the JSON def (content/worksites/worksites.json)
var owner := ""  # the resident's archetype id
var tile := Vector2i.ZERO  # footprint origin (smallest x and y)
var orientation := 0
var cells: Array[Vector2i] = []
var stand := Vector2i(-1, -1)  # the worker's stand tile (tagged STAND)
## Per tile: {"s": EMPTY|TILLED|PLANTED, "g": growth 0..3, "w": water 0..1}
var crops: Array[Dictionary] = []
## The nodes that draw it (CropView per tile, or the body of an upright object): they all have refresh().
var views: Array = []
## Taken up while the player moves it (Worksites.lift): not on the island for the moment, nobody can use it.
var lifted := false
## Working state of the 'collect' behaviour: {"fill": seconds since last collected}.
var state := {}


func job_id() -> String:
	return str(def.get("job", ""))


func behaviour() -> String:
	return str(def.get("behaviour", "crops"))


## 'ground' (a flat plate drawn with the island tiles) or 'object' (an upright object in its own node).
func layer() -> String:
	return str(def.get("layer", "ground"))


## Fresh working state: empty crops, or an unfilled hive.
func blank_crops() -> void:
	crops.clear()
	state = {}
	if behaviour() == "collect":
		state = {"fill": 0.0}
		return
	if behaviour() == "campfire":
		state = {"cooking": false}
		return
	if behaviour() == "coop":
		state = {"eggs": 0, "chickens": 0, "inside": 0}
		return
	for c in cells:
		# Mushrooms are always "planted": a tile just starts again at the first stage after it was picked.
		crops.append({"s": PLANTED if behaviour() == "mushrooms" else EMPTY, "g": 0.0, "w": 0.0})


## Centre of the footprint on the ground, island-local px.
func center() -> Vector2:
	var sum := Vector2.ZERO
	for c in cells:
		sum += IslandMap.cell_to_pos(c)
	return sum / float(maxi(1, cells.size()))


## +1 / -1: which way a worker standing on `stand` faces to look at the object.
func facing_from_stand() -> float:
	var dx := center().x - IslandMap.cell_to_pos(stand).x
	return -1.0 if dx < -0.5 else 1.0


# ------------------------------------------------------------------ the 'crops' behaviour

func _cfg(key: String, fallback: float) -> float:
	return float(def.get("crop", {}).get(key, fallback))


func _is_ripe(c: Dictionary) -> bool:
	return int(c["s"]) == PLANTED and float(c["g"]) >= 3.0


## The next step the worker should do: {"id", "status", "duration"} or {} if there is nothing to do right now
## (the crops are growing). Harvest first, then till, plant and water.
func next_task() -> Dictionary:
	if behaviour() == "collect":
		return _collect_task()
	if behaviour() == "mushrooms":
		return _mush_task()
	if behaviour() == "campfire":
		return _fire_task()
	if behaviour() == "coop":
		return _coop_task()
	var step := ""
	var any_empty := false
	var any_tilled := false
	var any_dry := false
	var any_ripe := false
	for c in crops:
		match int(c["s"]):
			EMPTY:
				any_empty = true
			TILLED:
				any_tilled = true
			PLANTED:
				if _is_ripe(c):
					any_ripe = true
				elif float(c["w"]) <= 0.0:
					any_dry = true
	if any_ripe:
		step = "harvest"
	elif any_empty:
		step = "till"
	elif any_tilled:
		step = "plant"
	elif any_dry:
		step = "water"
	if step == "":
		return {}
	var t: Dictionary = def.get("tasks", {}).get(step, {})
	var d: Array = t.get("duration", [6, 10])
	return {"id": step, "status": str(t.get("status", step.capitalize())),
		"duration": randf_range(float(d[0]), float(d[1]))}


## Does the step. Returns the units it produced (harvest, picking, collecting). `room` = how many units the worker can still
## carry: a coop gives no more eggs than that and keeps the rest for next time.
func apply_task(task: Dictionary, room := 1000000) -> int:
	if behaviour() == "collect":
		return _collect_apply()
	if behaviour() == "mushrooms":
		return _mush_apply()
	if behaviour() == "campfire":
		return _fire_apply()
	if behaviour() == "coop":
		return _coop_apply(room)
	var units := 0
	for c in crops:
		match str(task.get("id", "")):
			"till":
				if int(c["s"]) == EMPTY:
					c["s"] = TILLED
			"plant":
				if int(c["s"]) == TILLED:
					c["s"] = PLANTED
					c["g"] = 0.0
					c["w"] = 0.0
			"water":
				if int(c["s"]) == PLANTED:
					c["w"] = 1.0
			"harvest":
				if _is_ripe(c):
					units += int(def.get("crop", {}).get("yield_per_tile", 2))
					c["s"] = EMPTY
					c["g"] = 0.0
					c["w"] = 0.0
	refresh_views()
	return units


## Grows the crops by `dt` game seconds. Closed form (water runs out part way, growth is slower when dry), so a long
## time away is one call. Returns true if any crop crossed into a new look (so something needs a repaint).
func advance(dt: float) -> bool:
	if behaviour() == "collect":
		return _collect_advance(dt)
	if behaviour() == "mushrooms":
		return _mush_advance(dt)
	if behaviour() == "campfire" or behaviour() == "coop":
		return false  # nothing grows or fills by itself: the fire changes when someone cooks, the coop at dawn (see lay_eggs)
	var stage_s := maxf(1.0, _cfg("stage_seconds", 20.0))
	var drain := 1.0 / maxf(1.0, _cfg("water_seconds", 90.0))
	var dry := _cfg("dry_rate", 0.25)
	var changed := false
	for i in crops.size():
		var c := crops[i]
		if int(c["s"]) != PLANTED or float(c["g"]) >= 3.0:
			continue
		var before := int(float(c["g"]))
		var wet := minf(dt, float(c["w"]) / drain)
		var dry_t := dt - wet
		c["g"] = minf(3.0, float(c["g"]) + (wet + dry * dry_t) / stage_s)
		c["w"] = maxf(0.0, float(c["w"]) - dt * drain)
		if int(float(c["g"])) != before or float(c["g"]) >= 3.0 and before < 3:
			changed = true
	if changed:
		refresh_views()
	return changed


func refresh_views() -> void:
	for v in views:
		if is_instance_valid(v):
			v.refresh()


# ------------------------------------------------------------------ the 'collect' behaviour (beehive)

func _collect_cfg(key: String, fallback: float) -> float:
	return float(def.get("collect", {}).get(key, fallback))


## True when there is something to collect (the hive is full).
func is_ready() -> bool:
	if behaviour() == "mushrooms":
		return crops.any(func(c: Dictionary) -> bool: return _mush_grown(c))
	return behaviour() == "collect" and float(state.get("fill", 0.0)) >= _collect_cfg("fill_seconds", 180.0)


func _collect_task() -> Dictionary:
	if not is_ready():
		return {}
	var t: Dictionary = def.get("tasks", {}).get("collect", {})
	var d: Array = t.get("duration", [10, 16])
	return {"id": "collect", "status": str(t.get("status", "Tending the hive")),
		"duration": randf_range(float(d[0]), float(d[1])), "prop": str(t.get("prop", ""))}


func _collect_apply() -> int:
	if not is_ready():
		return 0
	state["fill"] = 0.0
	refresh_views()
	return int(_collect_cfg("yield", 3.0))


## Closed form: the hive fills for `dt` seconds (capped when full). True if it just became ready.
func _collect_advance(dt: float) -> bool:
	var was := is_ready()
	state["fill"] = minf(_collect_cfg("fill_seconds", 180.0), float(state.get("fill", 0.0)) + dt)
	if is_ready() != was:
		refresh_views()
		return true
	return false


# ------------------------------------------------------------------ the 'mushrooms' behaviour (the log)
# Each tile holds a mushroom group whose growth `g` runs from 0 to the number of stages in `mushrooms.stage_seconds` (one entry
# per step: [25, 30, 35] = 4 looks: 0 spores, 1 sprouts, 2 growing, 3 grown). A grown group waits to be picked, and a picked tile
# starts again at 0. Growth is closed form, so time away is one call. No watering, no wind.

func _mush_seconds() -> Array:
	return def.get("mushrooms", {}).get("stage_seconds", [30, 30, 30])


## The growth value of a fully grown group (= the number of steps).
func _max_growth() -> float:
	return float(_mush_seconds().size()) if behaviour() == "mushrooms" else 3.0


func _mush_grown(c: Dictionary) -> bool:
	return float(c["g"]) >= _max_growth() - 0.0001


func _mush_task() -> Dictionary:
	if not is_ready():
		return {}
	var t: Dictionary = def.get("tasks", {}).get("collect", {})
	var d: Array = t.get("duration", [8, 12])
	return {"id": "collect", "status": str(t.get("status", "Picking mushrooms")),
		"duration": randf_range(float(d[0]), float(d[1])), "prop": str(t.get("prop", ""))}


## Picks every grown group (one unit group per tile: `mushrooms.yield_per_tile` units) and restarts those tiles.
func _mush_apply() -> int:
	var units := 0
	for c in crops:
		if _mush_grown(c):
			units += int(def.get("mushrooms", {}).get("yield_per_tile", 2))
			c["g"] = 0.0
	refresh_views()
	return units


func _mush_advance(dt: float) -> bool:
	var secs := _mush_seconds()
	var changed := false
	for c in crops:
		var g := float(c["g"])
		var before := int(g)
		var left := dt
		while left > 0.0 and g < float(secs.size()):
			var i := int(g)
			var step := maxf(1.0, float(secs[i]))
			var need := (float(i + 1) - g) * step
			if left >= need:
				g = float(i + 1)
				left -= need
			else:
				g += left / step
				left = 0.0
		c["g"] = g
		if int(g) != before:
			changed = true
	if changed:
		refresh_views()
	return changed


## Debug: every tile jumps to growth stage `stage` (0 to the last).
func debug_set_stage(stage: int) -> void:
	for c in crops:
		c["g"] = clampf(float(stage), 0.0, _max_growth())
	refresh_views()


# ------------------------------------------------------------------ the 'campfire' behaviour (the cook)
# The fire has two states, IDLE (embers) and COOKING (an animated flame overlay), switched by events only: the cook begins a
# cycle (`begin_task`) or ends it (`apply_task`) or is cut short (`cancel_task`). It produces its yield from nothing for now:
# the def's reserved `inputs` field is where ingredients will go later (nothing reads it yet).

func is_cooking() -> bool:
	return behaviour() == "campfire" and bool(state.get("cooking", false))


func _fire_task() -> Dictionary:
	var t: Dictionary = def.get("tasks", {}).get("cook", {})
	var d: Array = t.get("duration", [14, 20])
	return {"id": "cook", "status": str(t.get("status", "Cooking")),
		"duration": randf_range(float(d[0]), float(d[1])), "prop": str(t.get("prop", ""))}


func _fire_apply() -> int:
	_set_cooking(false)
	return int(def.get("cook", {}).get("yield", 3))


func _set_cooking(on: bool) -> void:
	if bool(state.get("cooking", false)) != on:
		state["cooking"] = on
		refresh_views()


## The worker has arrived and starts the task: the fire switches to COOKING.
func begin_task(_task: Dictionary) -> void:
	if behaviour() == "campfire":
		_set_cooking(true)


## The task was cut short (the worker was called away): back to IDLE, nothing produced.
func cancel_task() -> void:
	if behaviour() == "campfire":
		_set_cooking(false)


## The light this object gives, island-local: {"pos", "radius", "glow", "on"} (`on` while the fire is cooking), or {} if the
## def has no `light`. Night lighting can read it later; nothing does yet.
func light_source() -> Dictionary:
	var l: Dictionary = def.get("light", {})
	if l.is_empty():
		return {}
	var off: Array = l.get("offset", [0, 0])
	return {"pos": center() + Vector2(float(off[0]), float(off[1])), "radius": float(l.get("radius", 24.0)),
		"glow": str(l.get("glow", "")), "on": is_cooking()}


# ------------------------------------------------------------------ the 'coop' behaviour (egg collector)
# The coop holds eggs and looks NIGHT (all its animals are inside, the door closed), DAY_EMPTY or DAY_EGGS_READY. Everything is
# event driven: the Animals autoload tells it who is in (set_coop_counts) and at dawn to lay (lay_eggs); the collector takes the
# eggs (apply_task). Its animals live in Animals; the numbers here are derived and never saved except `eggs`.

enum CoopLook { NIGHT, DAY_EMPTY, DAY_EGGS_READY }


func _coop_cfg(key: String, fallback: float) -> float:
	return float(def.get("coop", {}).get(key, fallback))


func eggs() -> int:
	return int(state.get("eggs", 0))


func max_eggs() -> int:
	return int(_coop_cfg("max_eggs", 6.0))


## Dawn: each of the `chickens` lays `coop.eggs_per_chicken`; eggs wait until collected, never more than `coop.max_eggs`.
func lay_eggs(chickens: int) -> void:
	if behaviour() != "coop" or chickens <= 0:
		return
	var before := eggs()
	state["eggs"] = mini(max_eggs(), before + chickens * int(_coop_cfg("eggs_per_chicken", 2.0)))
	if eggs() != before:
		refresh_views()


## How many animals the coop has and how many are in it right now.
func set_coop_counts(total: int, inside: int) -> void:
	if behaviour() != "coop":
		return
	if int(state.get("chickens", 0)) != total or int(state.get("inside", 0)) != inside:
		state["chickens"] = total
		state["inside"] = inside
		refresh_views()


func coop_look() -> int:
	var total := int(state.get("chickens", 0))
	if total > 0 and int(state.get("inside", 0)) >= total:
		return CoopLook.NIGHT
	return CoopLook.DAY_EGGS_READY if eggs() > 0 else CoopLook.DAY_EMPTY


## Which egg overlay level (1..3, 0 = none) to show: a third of the maximum per level.
func egg_level() -> int:
	if eggs() <= 0:
		return 0
	return clampi(ceili(float(eggs()) / maxf(1.0, float(max_eggs())) * 3.0), 1, 3)


func _coop_task() -> Dictionary:
	if eggs() <= 0:
		return {}
	var t: Dictionary = def.get("tasks", {}).get("collect", {})
	var d: Array = t.get("duration", [8, 12])
	return {"id": "collect", "status": str(t.get("status", "Collecting eggs")),
		"duration": randf_range(float(d[0]), float(d[1])), "prop": str(t.get("prop", ""))}


## One unit per egg, as many as the worker can carry; the rest stay.
func _coop_apply(room: int) -> int:
	var take := mini(eggs(), maxi(room, 0))
	if take > 0:
		state["eggs"] = eggs() - take
		refresh_views()
	return take


## Units a day's laying is worth (for offline production): every chicken's eggs, never above the coop's maximum.
func daily_units() -> int:
	if behaviour() != "coop":
		return 0
	return mini(max_eggs(), int(state.get("chickens", 0)) * int(_coop_cfg("eggs_per_chicken", 2.0)))


# ------------------------------------------------------------------ ground plate

## The ground under the object, drawn by the terrarium with the island tiles (so characters walking over a
## walkable plot are drawn in front of it). Real art wins: sheet art.base[orientation], pivot at the footprint centre.
func draw_plate(ci: CanvasItem, map: IslandMap) -> void:
	if layer() != "ground":
		return
	var bases: Array = def.get("art", {}).get("base", [])
	var sheet_id := str(bases[orientation]) if orientation < bases.size() else ""
	if sheet_id != "" and Art.sheet(sheet_id) != null:
		Art.draw(ci, sheet_id, 0, center())
		return
	for i in cells.size():
		var poly := map.cell_polygon(cells[i])
		var s := int(crops[i]["s"]) if i < crops.size() else EMPTY
		var col := Color(0.52, 0.40, 0.26) if s == EMPTY else Color(0.38, 0.26, 0.17)
		ci.draw_colored_polygon(poly, col)
		ci.draw_polyline(_closed(poly), Color(0.30, 0.20, 0.12), 1.0)
		if s != EMPTY:
			# Furrows, parallel to the long side.
			var p := IslandMap.cell_to_pos(cells[i])
			for k in [-1, 0, 1]:
				var o := Vector2(k * 3.0, k * 1.5)
				ci.draw_line(p + o + Vector2(-4, 2), p + o + Vector2(4, -2), Color(0.28, 0.19, 0.12), 1.0)


static func _closed(poly: PackedVector2Array) -> PackedVector2Array:
	var out := poly.duplicate()
	out.append(poly[0])
	return out


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	var cs := []
	for c in crops:
		cs.append({"s": int(c["s"]), "g": float(c["g"]), "w": float(c["w"])})
	return {"id": id, "owner": owner, "tile": [tile.x, tile.y], "o": orientation,
		"stand": [stand.x, stand.y], "crops": cs, "state": state.duplicate()}


## Working state from a save (the placement itself is restored by the manager).
func restore(e: Dictionary) -> void:
	if behaviour() == "collect":
		state = {"fill": maxf(0.0, float(e.get("state", {}).get("fill", 0.0)))}
		return
	if behaviour() == "coop":  # only the eggs are saved; who is inside is derived from the animals
		state["eggs"] = clampi(int(e.get("state", {}).get("eggs", 0)), 0, max_eggs())
		return
	if behaviour() == "campfire":
		return  # always IDLE after loading
	set_crops(e.get("crops", []))


func set_crops(list: Array) -> void:
	for i in mini(list.size(), crops.size()):
		var e: Dictionary = list[i]
		crops[i] = {"s": clampi(int(e.get("s", 0)), 0, 2), "g": clampf(float(e.get("g", 0.0)), 0.0, _max_growth()),
			"w": clampf(float(e.get("w", 0.0)), 0.0, 1.0)}
