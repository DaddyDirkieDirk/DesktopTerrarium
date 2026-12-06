class_name Terrarium
extends Node2D
## The floating island: isometric grid, auto-spawning flora, tools, species
## combinations and (behind a flag) manual placement.
##
## Performance: nothing here runs per frame. Plants, spawning and combinations
## advance on a slow tick (Tuning.SIM_TICK); the island only repaints when
## something visible changes.

signal toast(text: String)
signal hover_info(text: String)
signal mode_changed
signal manual_placement_changed
signal windmill_clicked
## The island was (re)laid out: its scale, position, outline and dock anchor changed.
signal layout_changed

const GRID := Tuning.GRID
const TILE := Tuning.TILE
const NO_CELL := Vector2i(-1, -1)

## "water" or "remove". Ignored while `held` is set.
var tool := "water"
## Species currently being placed (dragged from the palette), or null.
var held: SpeciesData = null
## Player-placed plants/critters and the scoop (see Tuning.ALLOW_MANUAL_PLACEMENT).
var allow_manual_placement := Tuning.ALLOW_MANUAL_PLACEMENT:
	set(value):
		allow_manual_placement = value
		if not value:
			cancel_held()
			if tool == "remove":
				tool = "water"
		manual_placement_changed.emit()
		mode_changed.emit()
## Set by the HUD: Callable(Vector2) -> bool, true if the point is over UI.
var ui_blocker := Callable()
var hover := NO_CELL

var island_seed := 0
var plants := {}  # Vector2i -> Plant
var decor_nodes: Array[Decor] = []
var windmill: Windmill
## Land mask, cliff edges, obstacle layer, pathfinding, fishing spots and outline.
var map := IslandMap.new()
## Bumped on every layout change so the window shape knows to recompute.
var layout_version := 0
## The obstacle layer (see IslandMap.blocked): cells walkers cannot enter and nothing spawns on.
var blocked: Dictionary:
	get:
		return map.blocked
var creatures: Array[Creature] = []
var combo_progress := {}  # combination id -> seconds
var cat: Cat

var _drag := false
var _entities: Node2D
var _tick: Timer
var _last_tick_ms := 0
var _sparkle_t := 0.0
var _spawn_timer := 0.0
var _creature_timer := 0.0
var _spawn_counter := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_entities = Node2D.new()
	_entities.y_sort_enabled = true
	add_child(_entities)
	windmill = Windmill.new()
	_entities.add_child(windmill)
	_tick = Timer.new()
	_tick.wait_time = Tuning.SIM_TICK
	_tick.autostart = true
	_tick.timeout.connect(_on_tick)
	add_child(_tick)
	_last_tick_ms = Time.get_ticks_msec()


# ---------------------------------------------------------------- grid math

func corner(x: float, y: float) -> Vector2:
	return IslandMap.corner(x, y)


func cell_to_pos(c: Vector2i) -> Vector2:
	return IslandMap.cell_to_pos(c)


func pos_to_cell(p: Vector2) -> Vector2i:
	return IslandMap.pos_to_cell(p)


## True if the cell is land (not open sky, and inside the grid).
func is_land(c: Vector2i) -> bool:
	return map.is_land(c)


## Lowest point of the rocky underside, in island-local coordinates.
func tip() -> Vector2:
	return map.underside_apex


## Window y where the dock should start so it overlaps the rock tip.
func dock_top_y() -> float:
	return to_global(tip()).y - Tuning.DOCK_OVERLAP


## The window's visible-and-clickable shape (island-local): the convex hull of the land,
## its headroom, the cliff band, the rock and the fishing gear (see IslandMap).
## On Windows everything outside it is not drawn, so it is deliberately generous.
## Only the empty corners cost clicks on windows behind.
func mask_polygon() -> PackedVector2Array:
	return map.hull


# ---------------------------------------------------------------- land & layout

## Installs a land mask, then scales and positions the island to fill the window.
func set_land(mask: PackedByteArray) -> void:
	map.setup(mask, island_seed)
	_apply_layout()


func _apply_layout() -> void:
	var b := map.bounds
	var room := Vector2(Tuning.WINDOW_SIZE.x - 2.0 * Tuning.WINDOW_MARGIN,
		Tuning.TIP_MAX_Y - Tuning.WINDOW_MARGIN)
	# Always 1:1 (crisp pixels). The generator only makes islands that fit; an old save whose
	# island is bigger than the room is just centred and its far edges may be clipped.
	scale = Vector2.ONE
	position = Vector2(
		Tuning.WINDOW_CENTER_X - (b.position.x + b.size.x * 0.5),
		Tuning.WINDOW_MARGIN + (room.y - b.size.y) * 0.5 - b.position.y).round()
	if windmill != null and map.site != IslandMap.NO_CELL:
		windmill.position = cell_to_pos(map.site)
	Wind.set_island(global_position, global_scale.x)
	layout_version += 1
	layout_changed.emit()
	queue_redraw()


# ---------------------------------------------------------------- queries

func is_reserved(c: Vector2i) -> bool:
	return map.is_reserved(c)


func is_free_for_plant(c: Vector2i) -> bool:
	return is_land(c) and not plants.has(c) and not blocked.has(c) and not is_reserved(c) \
			and not map.is_diagonal(c)


## Free cells in row-major order (deterministic).
func free_plant_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in map.land_cells:
		if is_free_for_plant(c):
			out.append(c)
	return out


## Species that may appear on a brand-new island (starters only), sorted by id.
func starter_species(kind: int) -> Array[SpeciesData]:
	var out: Array[SpeciesData] = []
	for sp in Content.sorted_species():
		if sp.kind == kind and sp.starter and sp.spawn_weight > 0.0:
			out.append(sp)
	return out


## Species that may spawn over time: discovered ones with a spawn weight.
func spawnable_species(kind: int) -> Array[SpeciesData]:
	var out: Array[SpeciesData] = []
	for sp in Content.sorted_species():
		if sp.kind == kind and sp.spawn_weight > 0.0 and Journal.is_discovered(sp.id):
			out.append(sp)
	return out


## True if putting `sp` on `c` would sit it next to a combination partner.
func would_trigger_combo(sp: SpeciesData, c: Vector2i) -> bool:
	for comb in Content.combinations:
		var partner := ""
		if comb.species_a == sp.id:
			partner = comb.species_b
		elif comb.species_b == sp.id:
			partner = comb.species_a
		if partner == "":
			continue
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var other: Plant = plants.get(c + Vector2i(dx, dy))
				if other != null and other.species.id == partner:
					return true
	return false


# ---------------------------------------------------------------- entities

func add_entity(sp: SpeciesData, c: Vector2i, state: Dictionary = {}) -> Node2D:
	if sp.kind == SpeciesData.Kind.PLANT:
		var p := Plant.new()
		p.species = sp
		p.cell = c
		p.position = map.anchor(c)
		p.set_state(state)
		_entities.add_child(p)
		plants[c] = p
		return p
	var cr := Creature.new()
	cr.species = sp
	cr.terrarium = self
	cr.cell = c
	cr.position = map.anchor(c) + Vector2(randf_range(-8, 8), randf_range(-4, 4))
	_entities.add_child(cr)
	creatures.append(cr)
	return cr


func add_decor(kind: String, c: Vector2i, variant: int) -> Decor:
	var d := Decor.new()
	d.kind = kind
	d.variant = variant
	d.cell = c
	d.position = map.anchor(c) + (Vector2.ZERO if map.is_diagonal(c) else Decor.offset_for(kind, variant))
	_entities.add_child(d)
	decor_nodes.append(d)
	if Decor.is_blocking(kind):
		map.set_blocked(c, true)
	return d


func try_place(sp: SpeciesData, c: Vector2i) -> bool:
	if not is_land(c):
		return false
	if sp.kind == SpeciesData.Kind.PLANT:
		if plants.has(c) or blocked.has(c):
			toast.emit("That spot is already taken.")
			return false
		add_entity(sp, c, {"water": 0.5})
	else:
		if creatures.size() >= Tuning.MAX_CREATURES_MANUAL:
			toast.emit("The island is full of critters.")
			return false
		add_entity(sp, c)
	spawn_fx("sparkle", cell_to_pos(c))
	return true


func remove_plant(p: Plant) -> void:
	plants.erase(p.cell)
	p.queue_free()


func remove_creature(cr: Creature) -> void:
	creatures.erase(cr)
	cr.queue_free()


func creature_at(c: Vector2i) -> Creature:
	for cr in creatures:
		if cr.cell == c:
			return cr
	return null


func entities_of(species_id: String) -> Array:
	var out := []
	for p in plants.values():
		if p.species.id == species_id:
			out.append(p)
	for cr in creatures:
		if cr.species.id == species_id:
			out.append(cr)
	return out


## `opts` can set Fx properties: {"color": Color, "text": String, "dir": float}.
func spawn_fx(kind: String, pos: Vector2, opts: Dictionary = {}) -> void:
	var f := Fx.new()
	f.kind = kind
	f.position = pos
	for key in opts:
		f.set(key, opts[key])
	add_child(f)


## Replaces everything with a freshly generated island.
func new_island(seed_value: int) -> void:
	clear_all()
	island_seed = seed_value
	set_land(IslandShape.generate(seed_value))
	IslandGenerator.generate(seed_value, self)
	windmill.set_tier(0)
	_ensure_cat({})
	queue_redraw()


## The cat lives on every island. `state` is its saved state, or empty for a new cat.
func _ensure_cat(state: Dictionary) -> void:
	if cat != null:
		cat.queue_free()
	cat = Cat.new()
	cat.terrarium = self
	cat.position = cell_to_pos(open_cell_near(Vector2i(roundi(map.centroid_cell.x), roundi(map.centroid_cell.y))))
	var saved := state.duplicate()
	if saved.has("x") and saved.has("y"):
		var at := Vector2(float(saved["x"]), float(saved["y"]))
		if not map.walkable_at(at):
			# The island changed shape (or an obstacle appeared): stand somewhere sensible.
			saved.erase("x")
			saved.erase("y")
			saved.erase("state")
		elif int(saved.get("state", -1)) == Cat.State.FISH and not map.is_fish_pos(at):
			saved.erase("state")  # a fishing session at a spot that no longer exists
		else:
			cat.position = at
	cat.set_state(saved)
	_entities.add_child(cat)


## The walkable, plant-free, unreserved cell closest to `c` (or just the nearest walkable one).
func open_cell_near(c: Vector2i) -> Vector2i:
	var best := IslandMap.NO_CELL
	var best_d := INF
	for l in free_plant_cells():
		var d := Vector2(l - c).length_squared()
		if d < best_d:
			best_d = d
			best = l
	return best if best != IslandMap.NO_CELL else map.nearest_walkable(c)


# ---------------------------------------------------------------- cat spots

## A random free, reachable cell near `from` for the cat to stroll to ({from} if none).
func cat_wander_cell(from: Vector2i, radius: int) -> Vector2i:
	var options: Array[Vector2i] = []
	for dx in range(-radius, radius + 1):
		for dy in range(-radius, radius + 1):
			var c := from + Vector2i(dx, dy)
			if c != from and is_free_for_plant(c):
				options.append(c)
	options.shuffle()
	for c in options:
		if map.is_reachable(from, c):
			return c
	return from


## Where the cat sits to fish: one of the island's cliff-edge fishing spots, with open sky
## on the side she faces. Prefers a spot away from where she is, so she actually goes
## somewhere. Empty if none can be reached.
func cat_edge_spot(from: Vector2i) -> Dictionary:
	var elsewhere: Array[Dictionary] = []
	var anywhere: Array[Dictionary] = []
	for s in map.fish_spots:
		if not map.is_reachable(from, s["cell"]):
			continue
		anywhere.append(s)
		var d: Vector2i = (s["cell"] - from).abs()
		if maxi(d.x, d.y) > 2:
			elsewhere.append(s)
	var pool := elsewhere if not elsewhere.is_empty() else anywhere
	if pool.is_empty():
		return {}
	var s: Dictionary = pool.pick_random()
	return {"cell": s["cell"], "facing": s["facing"], "offset": s["offset"]}


## A cosy cell right beside the windmill (the clear ring around it) for napping, or an open
## cell near the middle of the island if the island has no windmill ring.
func cat_nap_spot() -> Dictionary:
	var ring := map.ring_cells()
	if not ring.is_empty():
		return {"cell": ring.pick_random(), "facing": [-1.0, 1.0].pick_random(), "offset": Vector2.ZERO}
	var c := open_cell_near(Vector2i(roundi(map.centroid_cell.x), roundi(map.centroid_cell.y)))
	if c == IslandMap.NO_CELL:
		return {}
	return {"cell": c, "facing": [-1.0, 1.0].pick_random(), "offset": Vector2.ZERO}


## Waypoints for walking from `from` to `to` around cliffs and obstacles ([] if unreachable).
func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	return map.find_path(from, to)


func clear_all() -> void:
	for p in plants.values():
		p.queue_free()
	for cr in creatures:
		cr.queue_free()
	for d in decor_nodes:
		d.queue_free()
	plants.clear()
	creatures.clear()
	decor_nodes.clear()
	map.clear_blocked()
	combo_progress.clear()
	_spawn_timer = 0.0
	_creature_timer = 0.0
	_spawn_counter = 0


# ---------------------------------------------------------------- modes

func begin_place(sp: SpeciesData) -> void:
	if not allow_manual_placement:
		return
	held = sp
	_drag = true
	mode_changed.emit()


func set_tool(t: String) -> void:
	if t == "remove" and not allow_manual_placement:
		t = "water"
	tool = t
	held = null
	_drag = false
	mode_changed.emit()


func cancel_held() -> void:
	if held != null:
		held = null
		_drag = false
		mode_changed.emit()
		queue_redraw()


# ---------------------------------------------------------------- input

func _over_ui(p: Vector2) -> bool:
	return ui_blocker.is_valid() and ui_blocker.call(p)


func _cell_at_mouse() -> Vector2i:
	var c := pos_to_cell(get_local_mouse_position())
	return c if is_land(c) else NO_CELL


func _update_hover() -> void:
	var new_hover := NO_CELL
	if not _over_ui(get_viewport().get_mouse_position()):
		new_hover = _cell_at_mouse()
	if new_hover != hover:
		hover = new_hover
		queue_redraw()
		_emit_info()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_update_hover()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			cancel_held()
		elif event.keycode == KEY_M:
			allow_manual_placement = not allow_manual_placement
			toast.emit("Manual placement: %s" % ("on" if allow_manual_placement else "off"))
		return
	if not event is InputEventMouseButton:
		return
	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		cancel_held()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return

	if mb.pressed:
		if _over_ui(mb.position):
			return
		# The cat is taller than a tile, so test its body before looking at the cell.
		if held == null and cat != null and cat.hit_test(get_local_mouse_position()):
			cat.react()
			return
		if held == null and windmill != null and windmill.hit_test(get_local_mouse_position()):
			windmill_clicked.emit()
			return
		var c := _cell_at_mouse()
		if c != NO_CELL:
			_click(c)
	elif _drag and held != null:
		# Released a drag that started on a palette button.
		_drag = false
		if _over_ui(mb.position):
			return  # plain click on the button: stay in click-to-place mode
		var c := _cell_at_mouse()
		if c != NO_CELL:
			try_place(held, c)
		held = null
		mode_changed.emit()
		queue_redraw()


func _click(c: Vector2i) -> void:
	if held != null:
		try_place(held, c)
		return
	var cr := creature_at(c)
	if tool == "remove" and allow_manual_placement:
		if cr != null:
			remove_creature(cr)
		elif plants.has(c):
			remove_plant(plants[c])
		queue_redraw()
		return
	if cr != null:
		cr.react()
	if tool == "water" and plants.has(c):
		var p: Plant = plants[c]
		p.water_it()
		spawn_fx("drops", p.position)


# ---------------------------------------------------------------- simulation

func _on_tick() -> void:
	var now := Time.get_ticks_msec()
	# Clamp so a laptop sleep does not count as play time (offline catch-up does that).
	var real := minf((now - _last_tick_ms) / 1000.0, 5.0)
	_last_tick_ms = now
	var dt := real * TimeSystem.speed()
	_sim_step(dt)
	_update_combos(dt, real)
	_update_hover()
	_emit_info()


func _sim_step(dt: float) -> void:
	var light := TimeSystem.light_level()
	var day := TimeSystem.daylight()
	var boost := windmill.growth_mult() if windmill != null else 1.0
	for p in plants.values():
		p.simulate(dt, light, day, boost)
	if windmill != null:
		windmill.produce(dt)
	_spawn_step(dt)


## Catch up on time the game was closed (plants and spawning; creatures just stay put).
func simulate_offline(seconds: float) -> void:
	var remaining := seconds
	while remaining > 0.0:
		var dt := minf(Tuning.OFFLINE_STEP, remaining)
		TimeSystem.advance(dt)
		_sim_step(dt)
		remaining -= dt
	queue_redraw()


func _spawn_step(dt: float) -> void:
	_spawn_timer += dt
	while _spawn_timer >= Tuning.SPAWN_INTERVAL:
		_spawn_timer -= Tuning.SPAWN_INTERVAL
		_spawn_one_plant()
	_creature_timer += dt
	while _creature_timer >= Tuning.CREATURE_SPAWN_INTERVAL:
		_creature_timer -= Tuning.CREATURE_SPAWN_INTERVAL
		_spawn_one_creature()


## One RNG stream per spawn event, so results depend on the seed and the spawn
## count rather than on frame timing.
func _next_rng() -> RandomNumberGenerator:
	_spawn_counter += 1
	_rng.seed = island_seed * 1000003 + _spawn_counter
	return _rng


func _spawn_one_plant() -> void:
	if plants.size() >= int(map.land_cells.size() * Tuning.MAX_PLANTS_FRAC):
		return
	var pool := spawnable_species(SpeciesData.Kind.PLANT)
	if pool.is_empty():
		return
	var rng := _next_rng()
	var sp := IslandGenerator.pick_weighted(rng, pool)
	var c := _pick_spawn_cell(rng, sp)
	if c != NO_CELL:
		add_entity(sp, c, {"water": 0.5})


func _pick_spawn_cell(rng: RandomNumberGenerator, sp: SpeciesData) -> Vector2i:
	var parents: Array[Plant] = []
	for p in plants.values():
		if p.species.id == sp.id and p.stage() >= 2:
			parents.append(p)
	parents.sort_custom(func(a: Plant, b: Plant) -> bool:
		return a.cell.x * GRID + a.cell.y < b.cell.x * GRID + b.cell.y)
	if not parents.is_empty() and rng.randf() < Tuning.SPAWN_SPREAD_CHANCE:
		var parent: Plant = parents[rng.randi_range(0, parents.size() - 1)]
		var near: Array[Vector2i] = []
		var r := Tuning.SPAWN_SPREAD_RADIUS
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var c := parent.cell + Vector2i(dx, dy)
				if is_free_for_plant(c):
					near.append(c)
		if not near.is_empty():
			return near[rng.randi_range(0, near.size() - 1)]
	var free := free_plant_cells()
	if free.is_empty():
		return NO_CELL
	return free[rng.randi_range(0, free.size() - 1)]


func _spawn_one_creature() -> void:
	if creatures.size() >= Tuning.MAX_WILD_CREATURES:
		return
	var pool := spawnable_species(SpeciesData.Kind.CREATURE)
	if pool.is_empty():
		return
	var rng := _next_rng()
	var sp := IslandGenerator.pick_weighted(rng, pool)
	var cells := map.walkable_cells()
	if not cells.is_empty():
		add_entity(sp, cells[rng.randi_range(0, cells.size() - 1)])


func _emit_info() -> void:
	hover_info.emit(_info_text())


func _info_text() -> String:
	if held != null:
		return "Placing %s - click a tile (right-click or Esc to cancel)" % held.display_name
	if cat != null and not _over_ui(get_viewport().get_mouse_position()) \
			and cat.hit_test(get_local_mouse_position()):
		return "%s - %s. Click to say hi." % [cat.display_name, cat.status_text()]
	if hover != NO_CELL:
		var cr := creature_at(hover)
		if cr != null:
			return "%s - %s. Click to say hi." % [cr.species.display_name, cr.status()]
		if plants.has(hover):
			var p: Plant = plants[hover]
			return p.info_text()
	if tool == "remove":
		return "Scoop: click a plant or critter to remove it."
	return "Watering can: click a plant to water it. Click critters to say hi."


func _update_combos(dt: float, real_dt: float) -> void:
	for comb in Content.combinations:
		if Journal.is_discovered(comb.result_id):
			continue
		var pair := _find_pair(comb)
		var prog: float = combo_progress.get(comb.id, 0.0)
		if pair.is_empty():
			if prog > 0.0:
				combo_progress[comb.id] = maxf(0.0, prog - dt * Tuning.COMBO_DECAY)
			continue
		prog += dt
		combo_progress[comb.id] = prog
		_sparkle_t -= real_dt
		if _sparkle_t <= 0.0:
			_sparkle_t = 1.5
			spawn_fx("sparkle", (pair[0].position + pair[1].position) * 0.5)
		if prog >= comb.required_time:
			_unlock(comb, pair)


func _find_pair(comb: CombinationData) -> Array:
	var as_list := entities_of(comb.species_a)
	var bs_list := entities_of(comb.species_b)
	for a in as_list:
		for b in bs_list:
			if a == b:
				continue
			var d: Vector2i = (a.cell - b.cell).abs()
			if maxi(d.x, d.y) <= 1 and _combo_ready(a) and _combo_ready(b):
				return [a, b]
	return []


func _combo_ready(e: Node2D) -> bool:
	if e is Plant:
		return e.stage() >= 1 and e.wilt < 0.5
	return true


func _unlock(comb: CombinationData, pair: Array) -> void:
	combo_progress[comb.id] = 0.0
	var sp: SpeciesData = Content.species.get(comb.result_id)
	if sp == null:
		return
	Journal.discover(sp.id)
	var is_plant := sp.kind == SpeciesData.Kind.PLANT
	var spot := _free_cell_near(pair[0].cell, is_plant)
	var at: Vector2 = (pair[0].position + pair[1].position) * 0.5
	if spot != NO_CELL:
		add_entity(sp, spot, {"growth": 1.0, "water": 0.6} if is_plant else {})
		at = cell_to_pos(spot)
	spawn_fx("sparkle", at)
	toast.emit("New species discovered: %s!" % sp.display_name)


func _free_cell_near(c: Vector2i, need_free: bool) -> Vector2i:
	for r in range(1, GRID):
		var options: Array[Vector2i] = []
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var n := c + Vector2i(dx, dy)
				if is_land(n) and not blocked.has(n) and not (need_free and not is_free_for_plant(n)):
					options.append(n)
		if not options.is_empty():
			return options.pick_random()
	return NO_CELL


# ---------------------------------------------------------------- saving

func get_state() -> Dictionary:
	var ents := []
	for p in plants.values():
		ents.append({"s": p.species.id, "c": [p.cell.x, p.cell.y], "st": p.get_state()})
	for cr in creatures:
		ents.append({"s": cr.species.id, "c": [cr.cell.x, cr.cell.y]})
	var decor := []
	for d in decor_nodes:
		decor.append({"k": d.kind, "c": [d.cell.x, d.cell.y], "v": d.variant})
	return {
		"seed": island_seed,
		"land": IslandShape.encode(map.mask),
		"spawn_counter": _spawn_counter,
		"spawn_timer": _spawn_timer,
		"creature_timer": _creature_timer,
		"entities": ents,
		"decor": decor,
		"combo_progress": combo_progress,
		"cat": cat.get_state() if cat != null else {},
		"windmill": windmill.tier if windmill != null else 0,
	}


func set_state(d: Dictionary) -> void:
	clear_all()
	island_seed = int(d.get("seed", 0))
	# Older saves have no mask: regenerate it from the seed (the island keeps what still fits).
	var saved_mask := IslandShape.decode(str(d.get("land", "")))
	set_land(saved_mask if not saved_mask.is_empty() else IslandShape.generate(island_seed))
	_spawn_counter = int(d.get("spawn_counter", 0))
	_spawn_timer = float(d.get("spawn_timer", 0.0))
	_creature_timer = float(d.get("creature_timer", 0.0))
	for e in d.get("decor", []):
		var cc: Array = e.get("c", [])
		if cc.size() == 2:
			var c := Vector2i(int(cc[0]), int(cc[1]))
			var kind := str(e.get("k", "tuft"))
			if is_land(c) and not (Decor.is_blocking(kind) and (is_reserved(c) or map.keep_clear.has(c) or blocked.has(c))):
				add_decor(kind, c, int(e.get("v", 0)))
	for e in d.get("entities", []):
		var sp: SpeciesData = Content.species.get(str(e.get("s", "")))
		var cc: Array = e.get("c", [])
		if sp == null or cc.size() != 2:
			continue
		var c := Vector2i(int(cc[0]), int(cc[1]))
		if not is_land(c) or (sp.kind == SpeciesData.Kind.PLANT and (plants.has(c) or is_reserved(c) or blocked.has(c))):
			continue
		add_entity(sp, c, e.get("st", {}))
	combo_progress = d.get("combo_progress", {})
	_ensure_cat(d.get("cat", {}))  # saves from before the cat existed just get a new one
	windmill.set_tier(int(d.get("windmill", 0)))
	queue_redraw()


## Brings an older save (a square island of `old_grid` x `old_grid` cells) onto a freshly generated
## island of the same seed. Plants and critters keep their species and growth and move to the
## nearest free land to where they were, around the middle of the new island; rocks, flowers and
## grass are scattered afresh; the cat is placed anew (her mood and stamina are kept).
## Returns {"kept": plants carried over, "dropped": plants with no room left}.
func migrate_state(d: Dictionary, old_grid: int) -> Dictionary:
	clear_all()
	island_seed = int(d.get("seed", 0))
	set_land(IslandShape.generate(island_seed))
	_spawn_counter = int(d.get("spawn_counter", 0))
	_spawn_timer = float(d.get("spawn_timer", 0.0))
	_creature_timer = float(d.get("creature_timer", 0.0))
	var shift := map.centroid_cell - Vector2((old_grid - 1) * 0.5, (old_grid - 1) * 0.5)
	var kept := 0
	var dropped := 0
	var creature_entries := []
	for e in d.get("entities", []):
		var sp: SpeciesData = Content.species.get(str(e.get("s", "")))
		var cc: Array = e.get("c", [])
		if sp == null or cc.size() != 2:
			continue
		if sp.kind != SpeciesData.Kind.PLANT:
			creature_entries.append([sp, cc])
			continue
		var want := Vector2i((Vector2(float(cc[0]), float(cc[1])) + shift).round())
		var cell := _nearest_free_plant_cell(want)
		if cell == NO_CELL:
			dropped += 1
			continue
		add_entity(sp, cell, e.get("st", {}))
		kept += 1
	IslandGenerator.scatter_decor(island_seed, self)
	for entry in creature_entries:
		var cc: Array = entry[1]
		var want := Vector2i((Vector2(float(cc[0]), float(cc[1])) + shift).round())
		var cell := map.nearest_walkable(want)
		if cell != NO_CELL:
			add_entity(entry[0], cell)
	combo_progress = d.get("combo_progress", {})
	var cat_state: Dictionary = d.get("cat", {}).duplicate()
	for key in ["x", "y", "state", "tx", "ty", "spot", "pending", "left"]:
		cat_state.erase(key)
	_ensure_cat(cat_state)
	windmill.set_tier(int(d.get("windmill", 0)))
	queue_redraw()
	return {"kept": kept, "dropped": dropped}


## The free plant cell nearest `c` (NO_CELL if the island is full).
func _nearest_free_plant_cell(c: Vector2i) -> Vector2i:
	var best := NO_CELL
	var best_d := INF
	for l in map.land_cells:
		if not is_free_for_plant(l):
			continue
		var dist := Vector2(l - c).length_squared()
		if dist < best_d:
			best_d = dist
			best = l
	return best


# ---------------------------------------------------------------- drawing

const _GRASS_A := Color(0.45, 0.66, 0.34)
const _GRASS_B := Color(0.49, 0.70, 0.37)
const _WALL_RIGHT := Color(0.38, 0.27, 0.18)
const _WALL_LEFT := Color(0.47, 0.34, 0.22)
const _ROCK_RIGHT := Color(0.33, 0.27, 0.25)
const _ROCK_LEFT := Color(0.42, 0.35, 0.32)


## Stable 0..1 value per cell and slot, so the rock and roots look the same every launch.
func _hash(c: Vector2i, k: int) -> float:
	return float(((c.x * 73856093) ^ (c.y * 19349663) ^ (k * 83492791)) & 0xffff) / 65535.0


func _draw() -> void:
	if map.land_cells.is_empty():
		return
	var hx := TILE.x * 0.5
	var hy := TILE.y * 0.5
	var band := Vector2(0, Tuning.THICKNESS)

	# Soft clouds under each fishing spot, where the line ends.
	for s in map.fish_spots:
		_draw_cloud(IslandMap.cloud_pos(s), -float(s["facing"]))

	_draw_underside(hx, hy, band)

	# Land, back to front. Each tile: its cliff faces (on the sides that are open sky), then its
	# grass top, then the lip along the cliff edge. Real art for a piece replaces all of that.
	var order: Array[Vector2i] = map.land_cells.duplicate()
	order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x + a.y < b.x + b.y or (a.x + a.y == b.x + b.y and a.x < b.x))
	for c in order:
		var piece: String = map.pieces[c]
		var p := cell_to_pos(c)
		var tex := IslandArt.tile(piece)
		if tex != null:
			draw_texture(tex, p - Vector2(hx, hy))
			continue
		var cut := map.diag_cut(c)
		if cut != Vector2.ZERO:
			_draw_diagonal_tile(c, cut, p, band)
			continue
		var top := p + Vector2(0, -hy)
		var right := p + Vector2(hx, 0)
		var bottom := p + Vector2(0, hy)
		var left := p + Vector2(-hx, 0)
		var se := not is_land(c + Vector2i(1, 0))
		var sw := not is_land(c + Vector2i(0, 1))
		var nw := not is_land(c + Vector2i(-1, 0))
		var ne := not is_land(c + Vector2i(0, -1))
		# Cliff faces: earth with a few strata lines and stones.
		if se:
			draw_colored_polygon(PackedVector2Array([right, bottom, bottom + band, right + band]), _WALL_RIGHT)
			_draw_strata(right, bottom, band, c, 1, _WALL_RIGHT)
		if sw:
			draw_colored_polygon(PackedVector2Array([bottom, left, left + band, bottom + band]), _WALL_LEFT)
			_draw_strata(bottom, left, band, c, 2, _WALL_LEFT)
		var col := _GRASS_A if (c.x + c.y) % 2 == 0 else _GRASS_B
		if piece != "interior":
			col = col.lightened(0.04)  # edge tiles read a little sunnier
		var pts := PackedVector2Array([top, right, bottom, left])
		draw_colored_polygon(pts, col)
		pts.append(pts[0])
		draw_polyline(pts, Color(0, 0, 0, 0.07), 1.0)
		if se:
			draw_polyline(PackedVector2Array([right, bottom]), Color(0.62, 0.82, 0.45), 3.0)
		if sw:
			draw_polyline(PackedVector2Array([bottom, left]), Color(0.62, 0.82, 0.45), 3.0)
		if ne:
			draw_polyline(PackedVector2Array([top, right]), Color(0.40, 0.58, 0.30), 2.0)
		if nw:
			draw_polyline(PackedVector2Array([left, top]), Color(0.40, 0.58, 0.30), 2.0)
		# Inner corner: a little shadow notch where the cliff turns.
		if piece.begins_with("inner_"):
			draw_circle(p + Vector2(0, hy * 0.55), 3.0, Color(0, 0, 0, 0.10))

	# Placement / hover highlight.
	if hover != NO_CELL and (held != null or plants.has(hover)):
		var c := cell_to_pos(hover)
		var tint := Color(1, 1, 1, 0.22)
		if held != null:
			var ok := not (held.kind == SpeciesData.Kind.PLANT and not is_free_for_plant(hover))
			tint = Color(0.5, 1.0, 0.6, 0.35) if ok else Color(1.0, 0.4, 0.4, 0.35)
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -hy), c + Vector2(hx, 0), c + Vector2(0, hy), c + Vector2(-hx, 0)]), tint)
		if held != null:
			draw_circle(c + Vector2(0, -10), 7.0, Color(held.color, 0.7))


## Placeholder for a diagonal piece: the half-diamond of land, with the cliff face on a flat
## (south-facing) cut. A cut facing east or west is edge-on in this view, so it is only a lip.
func _draw_diagonal_tile(c: Vector2i, cut: Vector2, p: Vector2, band: Vector2) -> void:
	var hx := TILE.x * 0.5
	var left := p + Vector2(-hx, 0)
	var right := p + Vector2(hx, 0)
	if cut.y > 0.0:
		var wall := _WALL_LEFT.lerp(_WALL_RIGHT, 0.5)
		draw_colored_polygon(PackedVector2Array([left, right, right + band, left + band]), wall)
		_draw_strata(left, right, band, c, 3, wall)
	var col := (_GRASS_A if (c.x + c.y) % 2 == 0 else _GRASS_B).lightened(0.04)
	var poly := map.cell_polygon(c)
	draw_colored_polygon(poly, col)
	var outline := poly.duplicate()
	outline.append(poly[0])
	draw_polyline(outline, Color(0, 0, 0, 0.07), 1.0)
	# The lip along the cut: bright on the visible (front or side) cliffs, dark on a back edge.
	var a := poly[poly.size() - 1]
	var b := poly[0]
	var n := poly.size()
	for i in n:
		var pa := poly[i]
		var pb := poly[(i + 1) % n]
		if absf((pa - p).dot(cut)) < 0.5 and absf((pb - p).dot(cut)) < 0.5:
			a = pa
			b = pb
	if cut.y < 0.0:
		draw_polyline(PackedVector2Array([a, b]), Color(0.40, 0.58, 0.30), 2.0)
	else:
		draw_polyline(PackedVector2Array([a, b]), Color(0.62, 0.82, 0.45), 3.0)


## Horizontal strata lines and stones on a cliff face between top-edge points a and b.
func _draw_strata(a: Vector2, b: Vector2, band: Vector2, c: Vector2i, k: int, base: Color) -> void:
	var dark := base.darkened(0.25)
	for i in 2:
		var y := (i + 1) * Tuning.THICKNESS / 3.0
		draw_line(a + Vector2(0, y), b + Vector2(0, y), dark, 1.0)
	var t := 0.25 + 0.5 * _hash(c, k)
	var stone := a.lerp(b, t) + Vector2(0, Tuning.THICKNESS * (0.3 + 0.4 * _hash(c, k + 5)))
	draw_circle(stone, 2.2, base.lightened(0.18))


## The hanging rock: a cone from every cliff edge down to one point under the island,
## faceted, with roots trailing down the face. Placeholder for art/island/underside.png.
func _draw_underside(hx: float, hy: float, band: Vector2) -> void:
	var apex := map.underside_apex
	var tex := IslandArt.underside()
	if tex != null:
		draw_texture(tex, apex - Vector2(tex.get_width() * 0.5, tex.get_height()))
		return
	# One facet per outline edge that faces the viewer (or is edge-on). The outline is built from
	# the true cell shapes, so straight cliffs, steps and diagonals all join with no gaps.
	var segs: Array[Dictionary] = []
	for e in map.front_edges:
		var a: Vector2 = e["a"]
		var b: Vector2 = e["b"]
		var mid := (a + b) * 0.5
		segs.append({"a": a + band, "b": b + band, "right": (e["n"] as Vector2).x >= 0.0,
			"c": Vector2i(roundi(mid.x / 11.0), roundi(mid.y / 11.0))})
	# Solid cone first, so no sky shows between the facets.
	for s in segs:
		draw_colored_polygon(PackedVector2Array([s["a"], s["b"], apex]), _ROCK_RIGHT if s["right"] else _ROCK_LEFT)
	# Facets with jittered points, lighter and darker, give it a chiselled look.
	for s in segs:
		var c: Vector2i = s["c"]
		var a: Vector2 = s["a"]
		var b: Vector2 = s["b"]
		var mid := a.lerp(b, 0.5)
		var tip := mid.lerp(apex, 0.55 + 0.2 * _hash(c, 3)) + Vector2((_hash(c, 4) - 0.5) * 14.0, 0)
		var base: Color = _ROCK_RIGHT if s["right"] else _ROCK_LEFT
		var shade := base.lightened(0.10) if _hash(c, 6) > 0.5 else base.darkened(0.12)
		draw_colored_polygon(PackedVector2Array([a, b, tip]), shade)
		# Roots trailing down the rock.
		if _hash(c, 7) > 0.55:
			var start := a.lerp(b, 0.3 + 0.4 * _hash(c, 8))
			var length := 16.0 + 26.0 * _hash(c, 9)
			var root := PackedVector2Array()
			var dir := (apex - start).normalized()
			var side := dir.orthogonal()
			for i in 5:
				var k := i / 4.0
				root.append(start + dir * k * length + side * sin(k * 3.0 + _hash(c, 10) * 6.0) * 4.0)
			draw_polyline(root, Color(0.30, 0.21, 0.14), 1.6)
			draw_circle(root[root.size() - 1], 1.6, Color(0.36, 0.5, 0.24))
	# Crack lines for texture.
	var crack := Color(0.22, 0.18, 0.17, 0.6)
	for i in segs.size():
		if i % 5 == 0:
			var s: Dictionary = segs[i]
			var m: Vector2 = (s["a"] as Vector2).lerp(s["b"], 0.5)
			draw_line(m + Vector2(0, 3), m.lerp(apex, 0.25) + Vector2((_hash(s["c"], 11) - 0.5) * 8.0, 0), crack, 1.5)


## A small static cloud puff. `side` mirrors the shape (1 left, -1 right).
## Keep it inside Tuning.MASK_SIDE_PAD: on Windows anything outside the click-through
## shape is not drawn.
func _draw_cloud(c: Vector2, side: float) -> void:
	var puffs := [
		[Vector2(0, 0), 15.0], [Vector2(-13 * side, 5), 10.5],
		[Vector2(11 * side, 4.5), 11.0], [Vector2(1.5 * side, 8), 12.5]]
	for p in puffs:
		draw_circle(c + p[0], p[1], Color(1, 1, 1, 0.50))
	for p in puffs:
		draw_circle(c + p[0] + Vector2(0, -2), p[1] * 0.72, Color(1, 1, 1, 0.45))
