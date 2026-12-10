class_name Terrarium
extends Node2D
## The floating island: isometric grid, auto-spawning flora, tools, species
## combinations and (behind a flag) manual placement.
##
## Performance: nothing here runs per frame. Weeds, spawning and combinations
## advance on a slow tick (Tuning.SIM_TICK); the island only repaints when
## something visible changes.

signal toast(text: String)
signal hover_info(text: String)
signal mode_changed
signal manual_placement_changed
## The island was (re)laid out: its scale, position, outline and dock anchor changed.
signal layout_changed
## The player clicked the home building.
signal home_clicked
## The shop window was clicked: the HUD shows the stock readout.
signal shop_clicked

const GRID := Tuning.GRID
const TILE := Tuning.TILE
const NO_CELL := Vector2i(-1, -1)
## The cat's claim on a fishing spot (the other fishers use their instance id).
const CAT_CLAIM := "cat"

## "water" or "remove". Ignored while `held` is set.
var tool := "water"
## Species currently being placed (dragged from the palette), or null.
var held: SpeciesData = null
## Player-placed weeds/critters and the scoop (see Tuning.ALLOW_MANUAL_PLACEMENT).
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
var weeds := {}  # Vector2i -> Weed
var decor_nodes: Array[Decor] = []
var lanterns: Array[Lantern] = []
## Placement rules for the objects that exist so far (see Occupancy.def and IslandMap.can_place).
## A weed never displaces another weed and never blocks walking.
static var TRASH_DEF := Occupancy.def("trash", Occupancy.Occ.TRASH, Vector2i.ONE, {"blocks": false, "displaces_weeds": false})
## Litter left by visitors (cell -> Trash), capped by trash_cap().
var trash := {}
## Weed target override for the debug panel (-1 = the formula).
var weed_target_override := -1
var _regrow_in := -1.0
static var WEED_DEF := Occupancy.def("weed", Occupancy.Occ.WEED, Vector2i.ONE, {"blocks": false, "displaces_weeds": false})
## A lamp post: walkable (it is a thin post), removes weeds under it.
static var LANTERN_DEF := Occupancy.def("lantern", Occupancy.Occ.LANTERN, Vector2i.ONE, {"blocks": false})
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
var _spawn_timer := 0.0
var _creature_timer := 0.0
var _spawn_counter := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_entities = Node2D.new()
	_entities.y_sort_enabled = true
	add_child(_entities)
	add_child(DebugOverlay.new())
	_tick = Timer.new()
	_tick.wait_time = Tuning.SIM_TICK
	_tick.autostart = true
	_tick.timeout.connect(_on_tick)
	add_child(_tick)
	_last_tick_ms = Time.get_ticks_msec()
	Home.counts_provider = home_counts
	Home.changed.connect(_apply_home_layout)
	Visits.attach(self)
	Shop.attach(self)
	Residents.attach(self)
	TimeSystem.event_fired.connect(_on_time_event)
	Worksites.attach(self)
	Animals.attach(self)
	Worksites.changed.connect(queue_redraw)
	Worksites.placed.connect(func(ws: Worksite) -> void: spawn_fx("sparkle", ws.center()))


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
	_place_home()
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
	Wind.set_island(global_position, global_scale.x)
	layout_version += 1
	layout_changed.emit()
	queue_redraw()


# ---------------------------------------------------------------- queries

func is_reserved(c: Vector2i) -> bool:
	return map.is_reserved(c)


func is_free_for_weed(c: Vector2i) -> bool:
	return map.can_place(WEED_DEF, c)["ok"]


## Free cells in row-major order (deterministic).
func free_weed_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in map.land_cells:
		if is_free_for_weed(c):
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
		for dx in range(-Tuning.COMBO_RADIUS, Tuning.COMBO_RADIUS + 1):
			for dy in range(-Tuning.COMBO_RADIUS, Tuning.COMBO_RADIUS + 1):
				var other: Weed = weeds.get(c + Vector2i(dx, dy))
				if other != null and other.species.id == partner:
					return true
	return false


# ---------------------------------------------------------------- entities

func add_entity(sp: SpeciesData, c: Vector2i, state: Dictionary = {}) -> Node2D:
	if sp.kind == SpeciesData.Kind.WEED:
		var p := Weed.new()
		p.species = sp
		p.cell = c
		p.variant = Weed.variant_for(c)
		p.position = map.anchor(c)
		if sp.shape == "tuft" and not map.is_diagonal(c):
			p.position += Weed.tuft_offset(p.variant)
		p.set_state(state)
		_entities.add_child(p)
		weeds[c] = p
		map.occ.set_occupant(c, Occupancy.Occ.WEED, p)
		return p
	var cr := Creature.new()
	cr.species = sp
	cr.terrarium = self
	cr.cell = c
	cr.position = map.anchor(c) + Vector2(randf_range(-8, 8), randf_range(-4, 4)) * Tuning.TILE_SIZE / 32.0
	_entities.add_child(cr)
	creatures.append(cr)
	return cr


func add_decor(kind: String, c: Vector2i, variant: int) -> Decor:
	var d := Decor.new()
	d.kind = kind
	d.variant = variant
	d.cell = c
	d.position = map.anchor(c)
	_entities.add_child(d)
	decor_nodes.append(d)
	map.occ.set_occupant(c, Occupancy.Occ.DECOR, d)
	if Decor.is_blocking(kind):
		map.set_blocked(c, true)
	return d


func try_place(sp: SpeciesData, c: Vector2i) -> bool:
	if not is_land(c):
		return false
	if sp.kind == SpeciesData.Kind.WEED:
		if not is_free_for_weed(c):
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


## Free land tiles (not water, cliff, reserved or built on): the base of the weed target.
func free_land_count() -> int:
	var n := 0
	for c in map.land_cells:
		if not map.is_reserved(c) and not map.blocked.has(c):
			n += 1
	return n


## How many weeds the island should have: Tuning.WEED_TARGET_FRAC of the free land tiles, at least WEED_TARGET_MIN.
func weed_target() -> int:
	if weed_target_override >= 0:
		return weed_target_override
	return maxi(Tuning.WEED_TARGET_MIN, int(free_land_count() * Tuning.WEED_TARGET_FRAC))


func trash_cap() -> int:
	return maxi(Tuning.TRASH_CAP_MIN, int(map.land_cells.size() * Tuning.TRASH_CAP_FRAC))


## Drops litter on `c` (or the nearest free walkable tile). False when the cap is reached or nothing fits.
func add_trash(c: Vector2i) -> bool:
	if trash.size() >= trash_cap():
		return false
	var at := c
	if not map.can_place(TRASH_DEF, at)["ok"]:
		at = IslandMap.NO_CELL
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var n := c + Vector2i(dx, dy)
				if at == IslandMap.NO_CELL and map.can_place(TRASH_DEF, n)["ok"]:
					at = n
		if at == IslandMap.NO_CELL:
			return false
	var t := Trash.new()
	t.cell = at
	t.position = map.anchor(at)
	_entities.add_child(t)
	trash[at] = t
	map.occ.set_occupant(at, Occupancy.Occ.TRASH, t)
	return true


## Debug: grow one weed now (ignores the timer, still respects the target).
func debug_regrow() -> void:
	_spawn_one_weed()


## Debug: drop litter on a random walkable tile.
func debug_add_trash() -> void:
	var w := map.walkable_cells()
	if not w.is_empty():
		add_trash(w[randi() % w.size()])


func debug_clear_trash() -> void:
	for t in trash.values():
		remove_trash(t)


func remove_trash(t: Trash) -> void:
	trash.erase(t.cell)
	map.occ.clear_occupant(t.cell)
	t.queue_free()


## A cell a service worker can work on: the nearest weed ("weed") or litter ("trash") nobody else is heading for.
## It is claimed for `owner_id` (release with release_target). NO_CELL when there is none.
func pick_target(kind: String, from: Vector2, owner_id) -> Vector2i:
	var pool: Dictionary = weeds if kind == "weed" else trash
	var best := NO_CELL
	var best_d := INF
	for c in pool:
		if map.occ.claimed_by(c) != null:
			continue
		var d := from.distance_squared_to(map.anchor(c))
		if d < best_d:
			best_d = d
			best = c
	if best != NO_CELL:
		map.occ.claim(best, owner_id)
	return best


func release_target(c: Vector2i, owner_id) -> void:
	map.occ.release(c, owner_id)


## Trims the weed or sweeps up the litter on `c` if it is still there. True if something was removed.
func work_target(kind: String, c: Vector2i) -> bool:
	if kind == "weed" and weeds.has(c):
		remove_weed(weeds[c])
		return true
	if kind == "trash" and trash.has(c):
		remove_trash(trash[c])
		return true
	return false


func remove_weed(p: Weed) -> void:
	weeds.erase(p.cell)
	map.occ.clear_occupant(p.cell)
	p.queue_free()


## Puts a lamp post on `c` if the placement rules allow it (a weed there is removed). False if not.
func add_lantern(c: Vector2i, lit := false) -> bool:
	var r := map.can_place(LANTERN_DEF, c)
	if not r["ok"]:
		return false
	var w: Weed = weeds.get(c)
	if w != null:
		remove_weed(w)
	var l := Lantern.new()
	l.cell = c
	l.position = map.anchor(c)
	l.lit = lit
	_entities.add_child(l)
	lanterns.append(l)
	map.occ.set_occupant(c, Occupancy.Occ.LANTERN, l)
	return true


## The unlit lantern nearest to `from` that no lamplighter is heading for (or null). Only dusk and night: they go out at dawn.
func pick_unlit_lantern(from := Vector2.ZERO) -> Lantern:
	if TimeSystem.period() != TimeSystem.Period.DUSK and TimeSystem.period() != TimeSystem.Period.NIGHT:
		return null
	var options: Array[Lantern] = []
	for l in lanterns:
		if not l.lit and not l.targeted:
			options.append(l)
	var best: Lantern = null
	for l in options:
		if best == null or l.position.distance_squared_to(from) < best.position.distance_squared_to(from):
			best = l
	return best


## Dawn puts every lantern out (one event, no polling).
func _on_time_event(event: String) -> void:
	if event != "dawn":
		return
	for l in lanterns:
		l.lit = false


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
	for p in weeds.values():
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
	Visits.reset_all()
	Residents.reset_all()
	_ensure_cat({})
	queue_redraw()


## The cat lives on every island. `state` is its saved state, or empty for a new cat.
func _ensure_cat(state: Dictionary) -> void:
	if cat != null:
		Residents.unregister(cat)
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
	cat.reclaim_fish_spot()
	Residents.register(cat)


## The walkable, weed-free, unreserved cell closest to `c` (or just the nearest walkable one).
func open_cell_near(c: Vector2i) -> Vector2i:
	var best := IslandMap.NO_CELL
	var best_d := INF
	for l in free_weed_cells():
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
			if c != from and is_free_for_weed(c):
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
		if map.occ.claimed_by(s["cell"]) != null or not map.is_reachable(from, s["cell"]):
			continue
		anywhere.append(s)
		var d: Vector2i = (s["cell"] - from).abs()
		if maxi(d.x, d.y) > 2:
			elsewhere.append(s)
	var pool := elsewhere if not elsewhere.is_empty() else anywhere
	if pool.is_empty():
		return {}
	var s: Dictionary = pool.pick_random()
	map.occ.claim(s["cell"], CAT_CLAIM)
	return {"cell": s["cell"], "facing": s["facing"], "offset": s["offset"]}


## Picks a free fishing spot (cliff edge or dock) for a resident and CLAIMS it, so nobody else uses it until
## `release_fishing_spot`. `pref` is "dock", "cliff" or "any": a soft preference, used when such a spot is free,
## otherwise any free spot will do. Returns the spot ({cell, facing, offset, pos, kind}) or {} if none is free
## and reachable from `from`.
func claim_fishing_spot(owner_id, pref: String, from: Vector2i) -> Dictionary:
	var free: Array[Dictionary] = []
	for s in map.fishing_spots:
		if map.occ.claimed_by(s["cell"]) == null:
			free.append(s)
	free.shuffle()
	for want in ([pref, ""] if pref == "dock" or pref == "cliff" else [""]):
		for s in free:
			if want != "" and s["kind"] != want:
				continue
			if map.is_reachable(from, s["cell"]) and map.occ.claim(s["cell"], owner_id):
				return s
	return {}


func release_fishing_spot(spot: Dictionary, owner_id) -> void:
	if not spot.is_empty():
		map.occ.release(spot["cell"], owner_id)


## A cosy cell on the keep-clear ring around the home building (beside the door) for napping, or an
## open cell near the middle of the island if there is no ring.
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
	for p in weeds.values():
		p.queue_free()
	for cr in creatures:
		cr.queue_free()
	for d in decor_nodes:
		d.queue_free()
	for l in lanterns:
		l.queue_free()
	for t in trash.values():
		t.queue_free()
	trash.clear()
	weeds.clear()
	creatures.clear()
	decor_nodes.clear()
	lanterns.clear()
	map.occ.clear_occupants()
	Worksites.reset_scene()
	map.clear_blocked()
	Visits.reset_scene()
	Residents.reset_scene()
	combo_progress.clear()
	_spawn_timer = 0.0
	_regrow_in = -1.0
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
		# The island is only redrawn if the highlight is (or was) showing: hovering over bare ground draws nothing.
		var was_shown := hover != NO_CELL and (held != null or weeds.has(hover))
		hover = new_hover
		if was_shown or (hover != NO_CELL and (held != null or weeds.has(hover))):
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
		# The waiting candidate (and his "!") beats everything else under the cursor, buildings and animals included.
		var waiting: Person = Visits.candidate_node
		if held == null and waiting != null and is_instance_valid(waiting) and waiting.hit_test(get_local_mouse_position()):
			waiting.clicked()
			return
		var animal: Animal = Animals.hit(get_local_mouse_position()) if held == null else null
		if animal != null:
			animal.clicked()
			return
		# The cat is taller than a tile, so test its body before looking at the cell.
		var resident: Resident = Residents.hit(get_local_mouse_position()) if held == null else null
		if resident != null:
			resident.clicked()
			return
		var person: Person = Visits.hit_visitor(get_local_mouse_position()) if held == null else null
		if person != null:
			person.clicked()
			return
		if held == null and home_building != null and home_building.visible \
				and home_building.shop_hit_test(get_local_mouse_position()):
			shop_clicked.emit()
			return
		if held == null and home_building != null and home_building.visible \
				and home_building.hit_test(get_local_mouse_position()):
			home_clicked.emit()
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
		elif weeds.has(c):
			remove_weed(weeds[c])
		queue_redraw()
		return
	if cr != null:
		cr.react()
	if tool == "water" and weeds.has(c):
		var p: Weed = weeds[c]
		p.water_it()
		spawn_fx("drops", p.position)


# ---------------------------------------------------------------- simulation

func _on_tick() -> void:
	var now := Time.get_ticks_msec()
	# Clamp so a laptop sleep does not count as play time (offline catch-up does that).
	var real := minf((now - _last_tick_ms) / 1000.0, 5.0)
	_last_tick_ms = now
	Home.advance(real)  # construction runs on real play time, not game speed
	Visits.advance(real)
	var dt := real * TimeSystem.speed()
	_sim_step(dt)
	_update_combos(dt, real)
	_update_hover()
	_emit_info()


func _sim_step(dt: float, with_crops := true) -> void:
	var light := TimeSystem.light_level()
	var day := TimeSystem.daylight()
	var boost := 1.0  # growth multiplier: building perks may later
	for p in weeds.values():
		p.simulate(dt, light, day, boost)
	if with_crops:
		Worksites.advance(dt)
	_spawn_step(dt)


## Catch up on time the game was closed (weeds and spawning; creatures just stay put).
func simulate_offline(seconds: float) -> void:
	var remaining := seconds
	while remaining > 0.0:
		var dt := minf(Tuning.OFFLINE_STEP, remaining)
		TimeSystem.advance(dt)
		_sim_step(dt, false)
		remaining -= dt
	Worksites.advance(seconds)  # the crops grow in one closed-form step
	queue_redraw()


func _spawn_step(dt: float) -> void:
	# One regrowth timer for weeds: a random interval each time, toward the target.
	_spawn_timer += dt
	if _regrow_in < 0.0:
		_regrow_in = _next_rng().randf_range(Tuning.WEED_REGROW_MIN, Tuning.WEED_REGROW_MAX)
	while _spawn_timer >= _regrow_in:
		_spawn_timer -= _regrow_in
		_regrow_in = _next_rng().randf_range(Tuning.WEED_REGROW_MIN, Tuning.WEED_REGROW_MAX)
		_spawn_one_weed()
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


func _spawn_one_weed() -> void:
	if weeds.size() >= weed_target():  # seedlings count too
		return
	var pool := spawnable_species(SpeciesData.Kind.WEED)
	if pool.is_empty():
		return
	var rng := _next_rng()
	var sp := IslandGenerator.pick_weighted(rng, pool)
	var c := _pick_spawn_cell(rng, sp)
	if c != NO_CELL:
		add_entity(sp, c, {"water": 0.5})


func _pick_spawn_cell(rng: RandomNumberGenerator, sp: SpeciesData) -> Vector2i:
	var parents: Array[Weed] = []
	for p in weeds.values():
		if p.species.id == sp.id and p.stage() >= 2:
			parents.append(p)
	parents.sort_custom(func(a: Weed, b: Weed) -> bool:
		return a.cell.x * GRID + a.cell.y < b.cell.x * GRID + b.cell.y)
	if not parents.is_empty() and rng.randf() < Tuning.SPAWN_SPREAD_CHANCE:
		var parent: Weed = parents[rng.randi_range(0, parents.size() - 1)]
		var near: Array[Vector2i] = []
		var r := Tuning.SPAWN_SPREAD_RADIUS
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var c := parent.cell + Vector2i(dx, dy)
				if is_free_for_weed(c):
					near.append(c)
		if not near.is_empty():
			return near[rng.randi_range(0, near.size() - 1)]
	var free := free_weed_cells()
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
	var critter: Animal = Animals.hit(get_local_mouse_position()) if not _over_ui(get_viewport().get_mouse_position()) else null
	if critter != null:
		return critter.status_text()
	var res: Resident = Residents.hit(get_local_mouse_position()) if not _over_ui(get_viewport().get_mouse_position()) else null
	if res != null:
		if res is Cat:
			return "%s - %s. Click to say hi." % [res.display_name, res.status_text()]
		return res.status_text()
	var who: Person = Visits.hit_visitor(get_local_mouse_position()) if not _over_ui(get_viewport().get_mouse_position()) else null
	if who != null:
		return who.status_text()
	if home_building != null and home_building.visible and not _over_ui(get_viewport().get_mouse_position()) \
			and home_building.shop_hit_test(get_local_mouse_position()):
		return "Shop window. Click to see the stock."
	if home_building != null and home_building.visible and not _over_ui(get_viewport().get_mouse_position()) \
			and home_building.hit_test(get_local_mouse_position()):
		return "%s. Click to open." % Home.current().get("name", "Home")
	if hover != NO_CELL:
		var cr := creature_at(hover)
		if cr != null:
			return "%s - %s. Click to say hi." % [cr.species.display_name, cr.status()]
		if weeds.has(hover):
			var p: Weed = weeds[hover]
			return p.info_text()
	if tool == "remove":
		return "Scoop: click a weed or critter to remove it."
	return "Watering can: click a weed to water it. Click critters to say hi."


func _update_combos(dt: float, _real_dt: float) -> void:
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
			if maxi(d.x, d.y) <= Tuning.COMBO_RADIUS and _combo_ready(a) and _combo_ready(b):
				return [a, b]
	return []


func _combo_ready(e: Node2D) -> bool:
	if e is Weed:
		return e.stage() >= 1 and e.wilt < 0.5
	return true


func _unlock(comb: CombinationData, pair: Array) -> void:
	combo_progress[comb.id] = 0.0
	var sp: SpeciesData = Content.species.get(comb.result_id)
	if sp == null:
		return
	Journal.discover(sp.id)
	var is_plant := sp.kind == SpeciesData.Kind.WEED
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
				if is_land(n) and not blocked.has(n) and not (need_free and not is_free_for_weed(n)):
					options.append(n)
		if not options.is_empty():
			return options.pick_random()
	return NO_CELL


# ---------------------------------------------------------------- saving

func get_state() -> Dictionary:
	var ents := []
	for p in weeds.values():
		ents.append({"s": p.species.id, "c": [p.cell.x, p.cell.y], "st": p.get_state()})
	for cr in creatures:
		ents.append({"s": cr.species.id, "c": [cr.cell.x, cr.cell.y]})
	var decor := []
	for d in decor_nodes:
		decor.append({"k": d.kind, "c": [d.cell.x, d.cell.y], "v": d.variant})
	var lanterns_state := []
	for l in lanterns:
		lanterns_state.append({"c": [l.cell.x, l.cell.y], "lit": l.lit})
	var trash_state := []
	for tc in trash:
		trash_state.append([tc.x, tc.y])
	return {
		"seed": island_seed,
		"land": IslandShape.encode(map.mask),
		"spawn_counter": _spawn_counter,
		"spawn_timer": _spawn_timer,
		"regrow_in": _regrow_in,
		"trash": trash_state,
		"creature_timer": _creature_timer,
		"entities": ents,
		"decor": decor,
		"lanterns": lanterns_state,
		"worksites": Worksites.get_state(),
		"combo_progress": combo_progress,
	}


func set_state(d: Dictionary) -> void:
	clear_all()
	island_seed = int(d.get("seed", 0))
	# Older saves have no mask: regenerate it from the seed (the island keeps what still fits).
	var saved_mask := IslandShape.decode(str(d.get("land", "")))
	var land := IslandShape.with_plots(saved_mask, island_seed) if not saved_mask.is_empty() else IslandShape.generate(island_seed)
	last_load = {"dropped": 0, "coast_changed": not saved_mask.is_empty() and land != saved_mask}
	set_land(land)
	_spawn_counter = int(d.get("spawn_counter", 0))
	_spawn_timer = float(d.get("spawn_timer", 0.0))
	_regrow_in = float(d.get("regrow_in", -1.0))
	_creature_timer = float(d.get("creature_timer", 0.0))
	for e in d.get("decor", []):
		var cc: Array = e.get("c", [])
		if cc.size() == 2:
			var c := Vector2i(int(cc[0]), int(cc[1]))
			var kind := str(e.get("k", "rock"))
			if (kind == "rock" or kind == "flower") and is_land(c) and not map.occ.is_occupied(c) \
					and not (Decor.is_blocking(kind) and (is_reserved(c) or map.keep_clear.has(c) or blocked.has(c))):
				add_decor(kind, c, int(e.get("v", 0)))
	for e in d.get("lanterns", []):
		var lc: Array = e.get("c", [])
		if lc.size() == 2:
			var day := TimeSystem.period() == TimeSystem.Period.DAY or TimeSystem.period() == TimeSystem.Period.DAWN
			add_lantern(Vector2i(int(lc[0]), int(lc[1])), bool(e.get("lit", false)) and not day)
	Worksites.set_state(d.get("worksites", {}))
	for e in d.get("entities", []):
		var sp: SpeciesData = Content.species.get(str(e.get("s", "")))
		var cc: Array = e.get("c", [])
		if sp == null or cc.size() != 2:
			continue
		var c := Vector2i(int(cc[0]), int(cc[1]))
		if not is_land(c) or (sp.kind == SpeciesData.Kind.WEED and not is_free_for_weed(c)):
			last_load["dropped"] = int(last_load["dropped"]) + 1
			continue
		add_entity(sp, c, e.get("st", {}))
	for tc in d.get("trash", []):  # after the weeds: occupancy is rebuilt from what was restored
		if tc is Array and tc.size() == 2:
			add_trash(Vector2i(int(tc[0]), int(tc[1])))
	combo_progress = d.get("combo_progress", {})
	_ensure_cat(d.get("cat", {}))  # saves from before the cat existed just get a new one
	queue_redraw()


# ---------------------------------------------------------------- drawing



## Stable 0..1 value per cell and slot, so the rock and roots look the same every launch.
func _hash(c: Vector2i, k: int) -> float:
	return IslandPlaceholder.hash01(c, k)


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
	var atlas := Art.sheet("tiles.atlas")

	# Land, back to front. Each tile: its cliff faces (on the sides that are open sky), then its
	# grass top, then the lip along the cliff edge. Real art for a piece replaces all of that.
	# The back-to-front order only changes with the island's shape, so it is worked out once.
	if _order_version != layout_version or _draw_order.size() != map.land_cells.size():
		_draw_order = map.land_cells.duplicate()
		_draw_order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return a.x + a.y < b.x + b.y or (a.x + a.y == b.x + b.y and a.x < b.x))
		_order_version = layout_version
	for c in _draw_order:
		var piece: String = map.pieces[c]
		var p := cell_to_pos(c)
		if atlas != null and _draw_atlas_tile(atlas, piece, c, p):
			continue
		IslandPlaceholder.draw_piece(self, piece, p, c.x + c.y, c)

	_draw_plot_placeholders(hx, hy)
	Worksites.draw_plates(self)

	# Placement / hover highlight.
	if hover != NO_CELL and (held != null or weeds.has(hover)):
		var c := cell_to_pos(hover)
		var tint := Color(1, 1, 1, 0.22)
		if held != null:
			var ok := not (held.kind == SpeciesData.Kind.WEED and not is_free_for_weed(hover))
			tint = Color(0.5, 1.0, 0.6, 0.35) if ok else Color(1.0, 0.4, 0.4, 0.35)
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -hy), c + Vector2(hx, 0), c + Vector2(0, hy), c + Vector2(-hx, 0)]), tint)
		if held != null:
			draw_circle(c + Vector2(0, -10), 7.0, Color(held.color, 0.7))


## Draws tile `piece` from the tile atlas (art/tiles/tiles_atlas.png). False if this piece has no
## art (a blank cell or an unknown name), so the code-drawn placeholder is used for it alone.
func _draw_atlas_tile(atlas: Art.Sheet, piece: String, c: Vector2i, p: Vector2) -> bool:
	var want := piece
	if piece == "interior":
		want = "interior_%d" % ((c.x + c.y) % 2)
		# About one interior tile in eight uses the third (rare) variant, if the art has one.
		var rare := atlas.index_of("interior_2")
		if _hash(c, 21) > 0.875 and rare >= 0 and not atlas.is_blank(rare):
			want = "interior_2"
	var i := atlas.index_of(want)
	if i < 0 or atlas.is_blank(i):
		return false
	return Art.draw(self, "tiles.atlas", i, p)


## The hanging rock: a cone from every cliff edge down to one point under the island,
## faceted, with roots trailing down the face. Placeholder for art/island/underside.png.
func _draw_underside(_hx: float, _hy: float, band: Vector2) -> void:
	var apex := map.underside_apex
	if Art.draw(self, "tiles.underside", 0, apex):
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
		draw_colored_polygon(PackedVector2Array([s["a"], s["b"], apex]), IslandPlaceholder.ROCK_RIGHT if s["right"] else IslandPlaceholder.ROCK_LEFT)
	# Facets with jittered points, lighter and darker, give it a chiselled look.
	for s in segs:
		var c: Vector2i = s["c"]
		var a: Vector2 = s["a"]
		var b: Vector2 = s["b"]
		var mid := a.lerp(b, 0.5)
		var spike := mid.lerp(apex, 0.55 + 0.2 * _hash(c, 3)) + Vector2((_hash(c, 4) - 0.5) * 14.0 * Tuning.TILE_SIZE / 32.0, 0)
		var base: Color = IslandPlaceholder.ROCK_RIGHT if s["right"] else IslandPlaceholder.ROCK_LEFT
		var shade := base.lightened(0.10) if _hash(c, 6) > 0.5 else base.darkened(0.12)
		draw_colored_polygon(PackedVector2Array([a, b, spike]), shade)
		# Roots trailing down the rock.
		if _hash(c, 7) > 0.55:
			var start := a.lerp(b, 0.3 + 0.4 * _hash(c, 8))
			var length := (16.0 + 26.0 * _hash(c, 9)) * Tuning.TILE_SIZE / 32.0
			var root := PackedVector2Array()
			var dir := (apex - start).normalized()
			var side := dir.orthogonal()
			for i in 5:
				var k := i / 4.0
				root.append(start + dir * k * length + side * sin(k * 3.0 + _hash(c, 10) * 6.0) * 2.0)
			draw_polyline(root, Color(0.30, 0.21, 0.14), 1.6)
			draw_circle(root[root.size() - 1], 1.6, Color(0.36, 0.5, 0.24))
	# Crack lines for texture.
	var crack := Color(0.22, 0.18, 0.17, 0.6)
	for i in segs.size():
		if i % 5 == 0:
			var s: Dictionary = segs[i]
			var m: Vector2 = (s["a"] as Vector2).lerp(s["b"], 0.5)
			draw_line(m + Vector2(0, 3), m.lerp(apex, 0.25) + Vector2((_hash(s["c"], 11) - 0.5) * 4.0, 0), crack, 1.5)


func _draw_cloud(c: Vector2, side: float) -> void:
	if Art.draw(self, "effects.cloud", 0, c, side < 0.0):
		return
	IslandPlaceholder.draw_cloud(self, c, side)


## Stand-in until the real art exists (Phase 3): the dock platform over the sky.
func _draw_plot_placeholders(hx: float, hy: float) -> void:
	# Drawn art for the whole dock (sheet "dock.platform", pivot at the platform's centre) wins over the placeholder.
	if map.pier_cell != IslandMap.NO_CELL and not map.pier_platform.is_empty():
		var mid := map.pier_cell + Vector2i(0, (Tuning.PIER_D + 1) >> 1)
		if Art.draw(self, "dock.platform", 0, cell_to_pos(mid)):
			return
	var th := Tuning.PIER_THICKNESS
	for c in map.pier_platform:
		var p := cell_to_pos(c)
		var top := PackedVector2Array([p + Vector2(0, -hy), p + Vector2(hx, 0), p + Vector2(0, hy), p + Vector2(-hx, 0)])
		draw_colored_polygon(PackedVector2Array([p + Vector2(-hx, 0), p + Vector2(0, hy), p + Vector2(0, hy + th),
			p + Vector2(-hx, th)]), Color(0.36, 0.25, 0.15))
		draw_colored_polygon(PackedVector2Array([p + Vector2(hx, 0), p + Vector2(0, hy), p + Vector2(0, hy + th),
			p + Vector2(hx, th)]), Color(0.29, 0.2, 0.12))
		draw_colored_polygon(top, Color(0.62, 0.46, 0.28))


# ---------------------------------------------------------------- home building

var _draw_order: Array[Vector2i] = []  # land cells back to front (see _draw)
var _order_version := -1
var home_building: HomeBuilding
## What the last set_state had to change for the two plots: {dropped: entities that lost their cell, coast_changed}.
var last_load := {"dropped": 0, "coast_changed": false}


## The building's working tiles (door, counter, serving and waiting spots, delivery point) follow the
## stage that stands now; the strips around the building are reserved for all of them.
func _apply_home_layout() -> void:
	if map.home_cell != IslandMap.NO_CELL:
		map.set_layout(Home.layout())


## Puts the home building on its plot (or removes it if the island has none).
func _place_home() -> void:
	if home_building == null:
		home_building = HomeBuilding.new()
		_entities.add_child(home_building)
	var has := map.home_cell != IslandMap.NO_CELL
	home_building.visible = has
	home_building.set_process(has)
	if has:
		home_building.position = HomeBuilding.stand_position(map.home_cell)
		_apply_home_layout()
	home_building.queue_redraw()


## What the building's requirements count (see Home.requirement_status).
func home_counts() -> Dictionary:
	return {"weeds": weeds.size(), "creatures": creatures.size()}


## The outline changed without a re-layout (the bus came or left): the window shape must be rebuilt.
func hull_changed() -> void:
	layout_version += 1
