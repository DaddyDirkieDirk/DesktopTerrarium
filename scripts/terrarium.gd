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
var house: House
var windmill: Windmill
var blocked := {}  # Vector2i -> true, cells taken by rocks / flower patches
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
	scale = Vector2.ONE * Tuning.ISLAND_SCALE
	_entities = Node2D.new()
	_entities.y_sort_enabled = true
	add_child(_entities)
	house = House.new()
	house.position = cell_to_pos(Tuning.HOUSE_CELL)
	_entities.add_child(house)
	windmill = Windmill.new()
	windmill.position = cell_to_pos(Tuning.WINDMILL_CELL)
	_entities.add_child(windmill)
	_tick = Timer.new()
	_tick.wait_time = Tuning.SIM_TICK
	_tick.autostart = true
	_tick.timeout.connect(_on_tick)
	add_child(_tick)
	_last_tick_ms = Time.get_ticks_msec()


# ---------------------------------------------------------------- grid math

func corner(x: float, y: float) -> Vector2:
	return Vector2((x - y) * TILE.x * 0.5, (x + y) * TILE.y * 0.5)


func cell_to_pos(c: Vector2i) -> Vector2:
	return corner(c.x, c.y)


func pos_to_cell(p: Vector2) -> Vector2i:
	var a := p.x / (TILE.x * 0.5)
	var b := p.y / (TILE.y * 0.5)
	return Vector2i(roundi((a + b) * 0.5), roundi((b - a) * 0.5))


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < GRID and c.y < GRID


func clamp_cell(c: Vector2i) -> Vector2i:
	return Vector2i(clampi(c.x, 0, GRID - 1), clampi(c.y, 0, GRID - 1))


## Lowest point of the rocky underside, in island-local coordinates.
func tip() -> Vector2:
	return corner(GRID - 0.5, GRID - 0.5) + Vector2(0, Tuning.THICKNESS + Tuning.UNDERSIDE_DEPTH)


## Window y where the dock should start so it overlaps the rock tip.
func dock_top_y() -> float:
	return to_global(tip()).y - Tuning.DOCK_OVERLAP


## The window's visible-and-clickable shape (island-local), clockwise:
## [left top, apex, right top, right low, rock tip, left low].
## On Windows everything outside it is not drawn, so it is deliberately generous:
## headroom for tall plants and the cat, and room beside and under the side corners
## for the fishing rod and line. Only the empty corners cost clicks on windows behind.
func mask_polygon() -> PackedVector2Array:
	var top := corner(-0.5, -0.5)
	var right := corner(GRID - 0.5, -0.5)
	var left := corner(-0.5, GRID - 0.5)
	var side := Tuning.MASK_SIDE_PAD
	var low := Tuning.THICKNESS + Tuning.MASK_LINE_DEPTH
	return PackedVector2Array([
		left + Vector2(-side, -Tuning.MASK_CORNER_HEAD),
		top + Vector2(0, -Tuning.OBJECT_PAD),
		right + Vector2(side, -Tuning.MASK_CORNER_HEAD),
		right + Vector2(side, low),
		tip(),
		left + Vector2(-side, low)])


# ---------------------------------------------------------------- queries

func is_reserved(c: Vector2i) -> bool:
	return Tuning.RESERVED_CELLS.has(c)


func is_free_for_plant(c: Vector2i) -> bool:
	return in_bounds(c) and not plants.has(c) and not blocked.has(c) and not is_reserved(c)


## Free cells in row-major order (deterministic).
func free_plant_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in GRID:
		for y in GRID:
			var c := Vector2i(x, y)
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
		p.position = cell_to_pos(c)
		p.set_state(state)
		_entities.add_child(p)
		plants[c] = p
		return p
	var cr := Creature.new()
	cr.species = sp
	cr.terrarium = self
	cr.cell = c
	cr.position = cell_to_pos(c) + Vector2(randf_range(-8, 8), randf_range(-4, 4))
	_entities.add_child(cr)
	creatures.append(cr)
	return cr


func add_decor(kind: String, c: Vector2i, variant: int) -> Decor:
	var d := Decor.new()
	d.kind = kind
	d.variant = variant
	d.cell = c
	d.position = cell_to_pos(c) + Decor.offset_for(kind, variant)
	_entities.add_child(d)
	decor_nodes.append(d)
	if Decor.is_blocking(kind):
		blocked[c] = true
	return d


func try_place(sp: SpeciesData, c: Vector2i) -> bool:
	if not in_bounds(c):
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
	cat.position = cell_to_pos(Tuning.CAT_START_CELL)
	cat.set_state(state)
	_entities.add_child(cat)


# ---------------------------------------------------------------- cat spots

## A random free cell near `from` for the cat to stroll to.
func cat_wander_cell(from: Vector2i, radius: int) -> Vector2i:
	var options: Array[Vector2i] = []
	for dx in range(-radius, radius + 1):
		for dy in range(-radius, radius + 1):
			var c := from + Vector2i(dx, dy)
			if c != from and in_bounds(c) and is_free_for_plant(c):
				options.append(c)
	return options.pick_random() if not options.is_empty() else from


## Where the cat sits to fish: the two side corners, where a line hangs in open air.
## Prefers the corner she is not already at, so she actually goes somewhere.
func cat_edge_spot(from: Vector2i) -> Dictionary:
	var spots := [
		{"cell": Tuning.FISH_CELL_LEFT, "facing": -1.0, "offset": Vector2(-30, 0)},
		{"cell": Tuning.FISH_CELL_RIGHT, "facing": 1.0, "offset": Vector2(30, 0)},
	]
	var elsewhere := spots.filter(func(s: Dictionary) -> bool:
		var d: Vector2i = (s["cell"] - from).abs()
		return maxi(d.x, d.y) > 1)
	return (elsewhere if not elsewhere.is_empty() else spots).pick_random()


## A cosy empty cell close to the house for napping.
func cat_nap_spot() -> Dictionary:
	var free := free_plant_cells()
	var home := Tuning.HOUSE_CELL
	free.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - home).length_squared() < (b - home).length_squared())
	var c: Vector2i = free[randi_range(0, mini(2, free.size() - 1))] if not free.is_empty() else Tuning.CAT_START_CELL
	return {"cell": c, "facing": [-1.0, 1.0].pick_random(), "offset": Vector2.ZERO}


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
	blocked.clear()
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
	return c if in_bounds(c) else NO_CELL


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
	if plants.size() >= Tuning.MAX_PLANTS:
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
	add_entity(sp, Vector2i(rng.randi_range(0, GRID - 1), rng.randi_range(0, GRID - 1)))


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
				if in_bounds(n) and not (need_free and not is_free_for_plant(n)):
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
	_spawn_counter = int(d.get("spawn_counter", 0))
	_spawn_timer = float(d.get("spawn_timer", 0.0))
	_creature_timer = float(d.get("creature_timer", 0.0))
	for e in d.get("decor", []):
		var cc: Array = e.get("c", [])
		if cc.size() == 2:
			var c := Vector2i(int(cc[0]), int(cc[1]))
			if in_bounds(c):
				add_decor(str(e.get("k", "tuft")), c, int(e.get("v", 0)))
	for e in d.get("entities", []):
		var sp: SpeciesData = Content.species.get(str(e.get("s", "")))
		var cc: Array = e.get("c", [])
		if sp == null or cc.size() != 2:
			continue
		var c := Vector2i(int(cc[0]), int(cc[1]))
		if not in_bounds(c) or (sp.kind == SpeciesData.Kind.PLANT and plants.has(c)):
			continue
		add_entity(sp, c, e.get("st", {}))
	combo_progress = d.get("combo_progress", {})
	_ensure_cat(d.get("cat", {}))  # saves from before the cat existed just get a new one
	windmill.set_tier(int(d.get("windmill", 0)))
	queue_redraw()


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var top := corner(-0.5, -0.5)
	var right := corner(GRID - 0.5, -0.5)
	var left := corner(-0.5, GRID - 0.5)
	var front := corner(GRID - 0.5, GRID - 0.5)
	var band := Vector2(0, Tuning.THICKNESS)
	var bottom := tip()

	# Soft clouds beside the side corners, where the fishing line hangs.
	_draw_cloud(left + Vector2(-14, 50), 1.0)
	_draw_cloud(right + Vector2(14, 50), -1.0)

	_draw_underside(left + band, front + band, right + band, bottom)

	# Earth band under the grass (light comes from the top-left).
	draw_colored_polygon(PackedVector2Array([left, front, front + band, left + band]),
		Color(0.47, 0.34, 0.22))
	draw_colored_polygon(PackedVector2Array([front, right, right + band, front + band]),
		Color(0.38, 0.27, 0.18))

	# Grass tiles.
	var hx := TILE.x * 0.5
	var hy := TILE.y * 0.5
	for x in GRID:
		for y in GRID:
			var c := corner(x, y)
			var pts := PackedVector2Array([
				c + Vector2(0, -hy), c + Vector2(hx, 0), c + Vector2(0, hy), c + Vector2(-hx, 0)])
			var col := Color(0.45, 0.66, 0.34) if (x + y) % 2 == 0 else Color(0.49, 0.70, 0.37)
			draw_colored_polygon(pts, col)
			pts.append(pts[0])
			draw_polyline(pts, Color(0, 0, 0, 0.07), 1.0)
	# Lighter grass lip along the front edges, and a rim along the back ones.
	draw_polyline(PackedVector2Array([left, front, right]), Color(0.62, 0.82, 0.45), 3.0)
	draw_polyline(PackedVector2Array([left, top, right]), Color(0.40, 0.58, 0.30), 2.0)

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


func _draw_underside(left_b: Vector2, front_b: Vector2, right_b: Vector2, bottom: Vector2) -> void:
	# Jagged outer edges: fixed offsets, so the rock looks the same every launch.
	var jag := [-7.0, 9.0, -11.0, 5.0]
	var left_pts := PackedVector2Array([left_b, front_b, bottom])
	var right_pts := PackedVector2Array([front_b, right_b])
	for i in 4:
		var t := 0.8 - i * 0.2
		left_pts.append(left_b.lerp(bottom, t) + Vector2(-jag[i] - 3.0, jag[3 - i] * 0.6))
	for i in 4:
		var t := 0.2 + i * 0.2
		right_pts.append(right_b.lerp(bottom, t) + Vector2(jag[i] + 3.0, jag[3 - i] * 0.6))
	right_pts.append(bottom)
	draw_colored_polygon(left_pts, Color(0.42, 0.35, 0.32))
	draw_colored_polygon(right_pts, Color(0.33, 0.27, 0.25))
	# A few cracks for texture.
	var crack := Color(0.22, 0.18, 0.17, 0.6)
	draw_line(front_b + Vector2(-26, 4), front_b + Vector2(-30, 38), crack, 2.0)
	draw_line(front_b + Vector2(22, 6), front_b + Vector2(18, 30), crack, 2.0)
	draw_line(front_b + Vector2(-70, 2), front_b + Vector2(-62, 22), crack, 2.0)
	draw_line(front_b + Vector2(80, 2), front_b + Vector2(70, 20), crack, 2.0)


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
