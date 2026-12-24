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
## A placed object or the home building appeared, moved, left or changed its picture (the cloud shadow redraws the part that sticks out).
signal objects_changed
## The player clicked the home building.
signal home_clicked
## A placed building (the market stall) was clicked: the book opens on its chapter.
signal building_clicked(id: String)
## Called on a click that is not on the UI (the HUD closes the open book with it).
var ui_outside_click := Callable()
var _home_hover := false
var _stall_hover: PlacedObject = null
var _workshop_hover := false
var _stand_hover := false
var _restaurant_hover := false
var _pet_house_hover := false
## The shop window was clicked: the HUD shows the stock readout.

const GRID := Tuning.GRID
const TILE := Tuning.TILE
const NO_CELL := Vector2i(-1, -1)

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
var lanterns: Array[Lantern] = []
## Placement rules for the objects that exist so far (see Occupancy.def and IslandMap.can_place).
## A weed never displaces another weed and never blocks walking.
static var TRASH_DEF := Occupancy.def("trash", Occupancy.Occ.TRASH, Vector2i.ONE, {"blocks": false, "displaces_weeds": false})
## Litter left by visitors (cell -> Trash), capped by trash_cap().
var trash := {}
## Weed target override for the debug panel (-1 = the formula).
var weed_target_override := -1
var _regrow_in := -1.0
## Debug panel: called with the cell of the next island click (then cleared).
var _debug_click := Callable()
static var WEED_DEF := Occupancy.def("weed", Occupancy.Occ.WEED, Vector2i.ONE, {"blocks": false, "displaces_weeds": false})
## A lamp post: walkable (it is a thin post), removes weeds under it.
## Land mask, cliff edges, obstacle layer, pathfinding, fishing spots and outline.
var map := IslandMap.new()
## Soft tile claims: characters prefer tiles nobody else uses (scripts/soft_claims.gd). Not saved.
var soft := SoftClaims.new()
## Placement mode (the ghost) and what the player placed (decorations; buildings and work objects use the same).
var placement: Placement
var edit: EditMode  ## Remove and Move modes (Phase 3)
var paint: GroundPaint  ## the Groundskeeper stand's paint mode
## The pooled speech bubbles (purchase, closed, sold out ...).
var bubbles: Bubbles
var placed: Array[PlacedObject] = []
signal placement_changed(active: bool)
## Remove or Move mode started or ended (the HUD shows the exit icon, the click-through shape covers the window).
signal edit_changed(active: bool)
var _soft_check: Timer
## Bumped on every layout change so the window shape knows to recompute.
var layout_version := 0
## The obstacle layer (see IslandMap.blocked): cells walkers cannot enter and nothing spawns on.
var blocked: Dictionary:
	get:
		return map.blocked
var creatures: Array[Creature] = []
var combo_progress := {}  # combination id -> seconds

var _drag := false
var _entities: Node2D
var _tick: Timer
var _last_tick_ms := 0
var _spawn_timer := 0.0
var _creature_timer := 0.0
var _spawn_counter := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	soft.terrarium = self
	placement = Placement.new()
	placement.terrarium = self
	add_child(placement)
	placement.changed.connect(func(on: bool) -> void:
		placement_changed.emit(on)
		hull_changed()  # the click-through shape: the whole window while placing
		_emit_info())
	paint = GroundPaint.new()
	paint.terrarium = self
	add_child(paint)
	paint.changed.connect(func(on: bool) -> void:
		placement_changed.emit(on)  # like placing: the book steps aside and the whole window takes the mouse
		_home_hover = false  # paint mode owns the buildings' look (see-through): forget the hover glow, it is worked out again afterwards
		_stall_hover = null
		_workshop_hover = false
		_restaurant_hover = false
		_pet_house_hover = false
		_stand_hover = false
		hull_changed()
		_emit_info())
	edit = EditMode.new()
	edit.terrarium = self
	add_child(edit)
	edit.changed.connect(func(on: bool) -> void:
		edit_changed.emit(on)
		_emit_info())
	Content.check_weed_frames()  # warns about weed frames that are missing or empty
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
	Home.changed.connect(func() -> void: objects_changed.emit())
	Visits.attach(self)
	Shop.attach(self)
	Kiosk.attach(self)
	Workshop.attach(self)
	Groundskeeper.attach(self)
	Seats.attach(self)
	Restaurant.attach(self)
	Bottles.attach(self)
	Pets.attach(self)
	bubbles = Bubbles.new()
	add_child(bubbles)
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
	return map.can_place(WEED_DEF, c)["ok"] and not Bottles.is_at(c)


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


## True if putting something with species/weed-type id `id` on `c` would sit it next to a combination partner
## (kept for combinations; with no combinations it is always false).
func would_trigger_combo(id: String, c: Vector2i) -> bool:
	for comb in Content.combinations:
		var partner := ""
		if comb.species_a == id:
			partner = comb.species_b
		elif comb.species_b == id:
			partner = comb.species_a
		if partner == "":
			continue
		for dx in range(-Tuning.COMBO_RADIUS, Tuning.COMBO_RADIUS + 1):
			for dy in range(-Tuning.COMBO_RADIUS, Tuning.COMBO_RADIUS + 1):
				var other: Weed = weeds.get(c + Vector2i(dx, dy))
				if other != null and other.type_id == partner:
					return true
	return false


# ---------------------------------------------------------------- entities

## A weed of type `type_id` on `c` (the caller checked is_free_for_weed). Returns null for an unknown type.
func add_weed(type_id: String, c: Vector2i, stage := 0, progress := 0.0, flip := false) -> Weed:
	if not Content.weed_types.has(type_id):
		return null
	var p := Weed.new()
	p.type_id = type_id
	p.cell = c
	p.position = map.anchor(c)
	p.stage = clampi(stage, 0, Weed.LAST_STAGE)
	p.progress = progress if p.stage < Weed.LAST_STAGE else 0.0
	p.flip = flip
	_entities.add_child(p)
	weeds[c] = p
	map.occ.set_occupant(c, Occupancy.Occ.WEED, p)
	return p


func add_entity(sp: SpeciesData, c: Vector2i, _state: Dictionary = {}) -> Node2D:
	var cr := Creature.new()
	cr.species = sp
	cr.terrarium = self
	cr.cell = c
	cr.position = map.anchor(c) + Vector2(randf_range(-8, 8), randf_range(-4, 4)) * Tuning.TILE_SIZE / 32.0
	_entities.add_child(cr)
	creatures.append(cr)
	return cr


func try_place(sp: SpeciesData, c: Vector2i) -> bool:
	if not is_land(c):
		return false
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


## Debug: the next click on the island calls `cb(cell)` (Callable with one Vector2i argument).
func debug_arm_click(cb: Callable) -> void:
	_debug_click = cb


## Debug: a weed of `type_id` and `stage` on `c` (a weed already there is replaced). False if the tile cannot take a weed.
func debug_spawn_weed(type_id: String, stage: int, c: Vector2i) -> bool:
	if not is_land(c) or not Content.weed_types.has(type_id):
		return false
	if weeds.has(c):
		remove_weed(weeds[c])
	if not is_free_for_weed(c):
		return false
	add_weed(type_id, c, stage, 0.0, randf() < 0.5)
	return true


## Debug: weed on `c` to `stage`. False if there is none.
func debug_set_weed_stage(c: Vector2i, stage: int) -> bool:
	var w: Weed = weeds.get(c)
	if w == null:
		return false
	w.set_stage(stage)
	return true


## Debug: every weed that is not large moves to its next stage now.
func debug_grow_step() -> void:
	for w in weeds.values():
		if w.stage < Weed.LAST_STAGE:
			w.set_stage(w.stage + 1)


## Debug: random free tile (NO_CELL if none), for spawning.
func debug_random_free_cell() -> Vector2i:
	var free := free_weed_cells()
	return free[randi() % free.size()] if not free.is_empty() else NO_CELL


## Weed counts: type id -> [small, medium, large].
func weed_counts() -> Dictionary:
	var out := {}
	for id in Content.weed_ids():
		out[id] = [0, 0, 0]
	for w in weeds.values():
		if out.has(w.type_id):
			out[w.type_id][w.stage] += 1
	return out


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


## A gardener works on a weed from a NEIGHBOURING tile (they sit beside it, they do not stand on it). The nearest walkable neighbour of
## `weed_cell` to `from` that is ordinary ground: not the dock, the building, a tagged tile (door, stand, fishing spot ...), a cliff edge
## (a diagonal cut), already claimed, or itself a weed. NO_CELL if there is none (the weed is then skipped).
func weed_stand_cell(weed_cell: Vector2i, from: Vector2) -> Vector2i:
	var best := NO_CELL
	var best_d := INF
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			var n: Vector2i = weed_cell + Vector2i(dx, dy)
			if not map.is_land(n) or not map.is_walkable(n) or map.occ.is_excluded(n) or map.diag_cut(n) != Vector2.ZERO:
				continue
			if map.occ.claimed_by(n) != null or weeds.has(n):
				continue
			var d := from.distance_squared_to(map.anchor(n))
			if d < best_d:
				best_d = d
				best = n
	return best


## The next weed for a gardener: the nearest unclaimed weed that has a free stand tile beside it. Claims both (release with
## release_target). {"cell", "stand"} or {} if there is none.
func pick_weed_job(from: Vector2, owner_id) -> Dictionary:
	var cells: Array = weeds.keys().filter(func(c: Vector2i) -> bool: return map.occ.claimed_by(c) == null)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return from.distance_squared_to(map.anchor(a)) < from.distance_squared_to(map.anchor(b)))
	for c in cells:
		var stand := weed_stand_cell(c, from)
		if stand != NO_CELL:
			map.occ.claim(c, owner_id)
			map.occ.claim(stand, owner_id)
			return {"cell": c, "stand": stand}
	return {}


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


## A lantern is a decoration from the workshop (placeable "lantern"). Its PlacedObject carries a Lantern child that keeps the lit state and
## draws the lamp; the lamplighters work on that child. Called whenever a lantern object is created or put down after a move.
func _attach_lantern(po: PlacedObject) -> void:
	if po.def_id != "lantern":
		return
	po.texture = null  # the Lantern child draws it (the atlas frame is only for the ghost and the catalogue)
	if po.lantern == null:
		var l := Lantern.new()
		po.add_child(l)
		po.lantern = l
		lanterns.append(l)
	po.lantern.cell = po.tile
	po.lantern.position = Vector2.ZERO


func _detach_lantern(po: PlacedObject) -> void:
	if po.lantern != null:
		lanterns.erase(po.lantern)
		po.lantern = null


## The unlit lantern nearest to `from` that no lamplighter is heading for (or null). Only dusk and night: they go out at dawn.
func pick_unlit_lantern(from := Vector2.ZERO) -> Lantern:
	if TimeSystem.period() != TimeSystem.Period.DUSK and TimeSystem.period() != TimeSystem.Period.NIGHT:
		return null
	var options: Array[Lantern] = []
	for l in lanterns:
		if not l.lit and not l.targeted and not (l.get_parent() as PlacedObject).lifted:
			options.append(l)
	var best: Lantern = null
	for l in options:
		var lp := (l.get_parent() as PlacedObject).position
		if best == null or lp.distance_squared_to(from) < (best.get_parent() as PlacedObject).position.distance_squared_to(from):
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
		if p.type_id == species_id:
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
	Chronicle.reset()
	Bottles.reset()
	Pets.reset()
	Residents.spawn_starter()
	queue_redraw()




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


# ---------------------------------------------------------------- fishing spots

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




## Waypoints for walking from `from` to `to` around cliffs and obstacles ([] if unreachable).
func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	return map.find_path(from, to)


func clear_all() -> void:
	soft.clear()
	Kiosk.reset_scene()
	Workshop.reset_scene()
	Groundskeeper.reset_scene()
	Seats.reset_scene()
	Restaurant.reset_scene()
	Bottles.reset_scene()
	Hints.reset_scene()
	if bubbles != null:
		bubbles.clear()
	if edit != null:
		edit.stop()
	if paint != null:
		paint.stop()
	if placement != null:
		placement.cancel()
	for po in placed:
		po.queue_free()
	placed.clear()
	for p in weeds.values():
		p.queue_free()
	for cr in creatures:
		cr.queue_free()
	for l in lanterns:
		l.queue_free()
	for t in trash.values():
		t.queue_free()
	trash.clear()
	weeds.clear()
	creatures.clear()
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
		var was_shown := hover != NO_CELL and held != null
		hover = new_hover
		if was_shown or (hover != NO_CELL and held != null):
			queue_redraw()
		_emit_info()


func _input(event: InputEvent) -> void:
	if paint != null and paint.active:  # paint mode: it owns the mouse and Esc
		paint.handle_input(event)
		if event is InputEventMouseButton or event is InputEventKey:
			get_viewport().set_input_as_handled()
		return
	if placement != null and placement.active:  # placement mode: everything goes to the ghost, nothing else reacts
		placement.handle_input(event)
		if event is InputEventMouseButton or event is InputEventKey:
			get_viewport().set_input_as_handled()
		return
	if edit != null and edit.active():  # Remove or Move mode: it owns the mouse and Esc (the HUD icon in the corner still works)
		var over_ui := event is InputEventMouseButton and _over_ui((event as InputEventMouseButton).position)
		if not over_ui:
			edit.handle_input(event)
			if event is InputEventMouseButton or event is InputEventKey:
				get_viewport().set_input_as_handled()
			return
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
		if ui_outside_click.is_valid():
			ui_outside_click.call()
		if edit != null and edit.undo_hit():  # the Undo bubble after a removal
			edit.undo()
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
		# Residents are taller than a tile, so test their body before looking at the cell.
		var resident: Resident = Residents.hit(get_local_mouse_position()) if held == null else null
		if resident != null:
			resident.clicked()
			return
		var person: Person = Visits.hit_visitor(get_local_mouse_position()) if held == null else null
		if person != null:
			person.clicked()
			return
		if held == null and Bottles.hit(get_local_mouse_position()):
			Bottles.open()
			return
		if held == null and home_building != null and home_building.visible \
				and home_building.hit_test(get_local_mouse_position()):
			home_clicked.emit()
			return
		var clicked_stall: Stall = Kiosk.stall_at(get_local_mouse_position()) if held == null else null
		if clicked_stall != null:
			building_clicked.emit(clicked_stall.po.def_id)
			return
		if held == null and _workshop_hit():
			building_clicked.emit("workshop")
			return
		if held == null and _stand_hit():
			building_clicked.emit("groundskeeper")
			return
		if held == null and _restaurant_hit():
			building_clicked.emit("restaurant")
			return
		if held == null and _pet_house_hit():
			building_clicked.emit(Pets.HOUSE)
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
	if _debug_click.is_valid():  # a debug button armed the next island click
		var cb := _debug_click
		_debug_click = Callable()
		cb.call(c)
		return
	if cr != null:
		cr.react()


# ---------------------------------------------------------------- simulation

func _on_tick() -> void:
	var now := Time.get_ticks_msec()
	# Clamp so a laptop sleep does not count as play time (offline catch-up does that).
	var real := minf((now - _last_tick_ms) / 1000.0, 5.0)
	_last_tick_ms = now
	Home.advance(real)  # construction runs on real play time, not game speed
	Visits.advance(real)
	Bottles.advance(real)
	var dt := real * TimeSystem.speed()
	_sim_step(dt)
	_update_combos(dt, real)
	_update_hover()
	_emit_info()


func _sim_step(dt: float, with_crops := true) -> void:
	for p in weeds.values():
		p.advance(dt)  # a large weed returns at once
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
	var rng := _next_rng()
	var id := Content.pick_weed_type(rng)  # by the spawn weights in content/weeds/weeds.json
	if id == "":
		return
	var c := _pick_spawn_cell(rng, id)
	if c != NO_CELL:
		add_weed(id, c, 0, 0.0, rng.randf() < 0.5)  # a seedling is always small


func _pick_spawn_cell(rng: RandomNumberGenerator, type_id: String) -> Vector2i:
	var parents: Array[Weed] = []
	for p in weeds.values():
		if p.type_id == type_id and p.stage >= 1:  # medium or large weeds of the same type seed their surroundings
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
	_update_home_hover()
	hover_info.emit(_info_text())


func _info_text() -> String:
	if paint != null and paint.active:
		return paint.info_text()
	if edit != null and edit.active():
		return "Remove: click something to take it away. Esc or right-click ends." if edit.mode == "remove" else "Move: click something to pick it up. Esc or right-click ends."
	if placement != null and placement.active:
		return "Placing %s - click to place, R turns it, right-click or Esc cancels" % str(placement.entry.get("name", placement.def_id))
	if held != null:
		return "Placing %s - click a tile (right-click or Esc to cancel)" % held.display_name
	var critter: Animal = Animals.hit(get_local_mouse_position()) if not _over_ui(get_viewport().get_mouse_position()) else null
	if critter != null:
		return critter.status_text()
	var res: Resident = Residents.hit(get_local_mouse_position()) if not _over_ui(get_viewport().get_mouse_position()) else null
	if res != null:
		return res.status_text()
	var who: Person = Visits.hit_visitor(get_local_mouse_position()) if not _over_ui(get_viewport().get_mouse_position()) else null
	if who != null:
		return who.status_text()
	if Bottles.hit(get_local_mouse_position()) and not _over_ui(get_viewport().get_mouse_position()):
		return "A bottle washed ashore. Click to open."
	if home_building != null and home_building.visible and not _over_ui(get_viewport().get_mouse_position()) \
			and home_building.hit_test(get_local_mouse_position()):
		return "%s. Click to open." % Home.current().get("name", "Home")
	var tip_stall: Stall = Kiosk.stall_at(get_local_mouse_position())
	if tip_stall != null and not _over_ui(get_viewport().get_mouse_position()):
		return "%s. Click to open." % tip_stall.display_name()
	if _workshop_hit() and not _over_ui(get_viewport().get_mouse_position()):
		return "Workshop. Click to open."
	if _stand_hit() and not _over_ui(get_viewport().get_mouse_position()):
		return "Groundskeeper's stand. Click to open."
	if _restaurant_hit() and not _over_ui(get_viewport().get_mouse_position()):
		return "Restaurant. Click to open."
	if _pet_house_hit() and not _over_ui(get_viewport().get_mouse_position()):
		return "Animal house. Click to open."
	if hover != NO_CELL:
		var cr := creature_at(hover)
		if cr != null:
			return "%s - %s. Click to say hi." % [cr.species.display_name, cr.status()]
		if weeds.has(hover):
			var p: Weed = weeds[hover]
			return p.info_text()
	if tool == "remove":
		return "Scoop: click a critter to remove it."
	return "Click critters to say hi."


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
		return e.stage >= 1
	return true


func _unlock(comb: CombinationData, pair: Array) -> void:
	combo_progress[comb.id] = 0.0
	var sp: SpeciesData = Content.species.get(comb.result_id)
	if sp == null:
		return
	Journal.discover(sp.id)
	var spot := _free_cell_near(pair[0].cell, false)
	var at: Vector2 = (pair[0].position + pair[1].position) * 0.5
	if spot != NO_CELL:
		add_entity(sp, spot)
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
	var weeds_state := []
	for p in weeds.values():
		weeds_state.append(p.get_state())
	for cr in creatures:
		ents.append({"s": cr.species.id, "c": [cr.cell.x, cr.cell.y]})
	var ground_state := {}  # type id -> [[x, y], ...]; plain grass is not listed
	for gc in map.ground:
		var gid := str(map.ground[gc])
		if not ground_state.has(gid):
			ground_state[gid] = []
		ground_state[gid].append([gc.x, gc.y])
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
		"weeds": weeds_state,
		"ground": ground_state,
		"worksites": Worksites.get_state(),
		"placed": placed.map(func(po: PlacedObject) -> Dictionary: return po.get_state()),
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
	var ground_saved: Dictionary = d.get("ground", {})
	for gid in ground_saved:
		if Content.ground_types.has(str(gid)):
			for gp in ground_saved[gid]:
				var gcell := Vector2i(int(gp[0]), int(gp[1]))
				if map.is_land(gcell) and not map.occ.has_ground(gcell, Occupancy.F_FOOTPRINT) and not map.occ.has_ground(gcell, Occupancy.F_DOCK):
					map.set_ground(gcell, str(gid))
	# Rocks and flower patches no longer exist (they blocked buildings): an old save's "decor" list is simply ignored.
	var day := TimeSystem.period() == TimeSystem.Period.DAY or TimeSystem.period() == TimeSystem.Period.DAWN
	Worksites.set_state(d.get("worksites", {}))
	for e in d.get("placed", []):
		var pt: Array = e.get("t", [])
		if pt.size() == 2 and Content.placeables.has(str(e.get("id", ""))):
			var po := restore_placed(str(e["id"]), Vector2i(int(pt[0]), int(pt[1])), int(e.get("o", 0)))
			if po != null and int(e.get("lv", 0)) > 0:
				po.restore_upgrade(int(e["lv"]), str(e.get("look", "")))
				Seats.register(po)  # seats that come with the level
			if po != null and po.lantern != null:
				po.lantern.lit = bool(e.get("lit", false)) and not day
	# Older saves have lamp posts of their own: they become workshop lanterns (removable and movable like any decoration).
	for e in d.get("lanterns", []):
		var lc: Array = e.get("c", [])
		if lc.size() == 2:
			var lpo := restore_placed("lantern", Vector2i(int(lc[0]), int(lc[1])), 0)
			if lpo != null and lpo.lantern != null:
				lpo.lantern.lit = bool(e.get("lit", false)) and not day
	for e in d.get("entities", []):
		var sp: SpeciesData = Content.species.get(str(e.get("s", "")))
		var cc: Array = e.get("c", [])
		if sp == null or cc.size() != 2:
			continue
		var c := Vector2i(int(cc[0]), int(cc[1]))
		if not is_land(c):
			last_load["dropped"] = int(last_load["dropped"]) + 1
			continue
		add_entity(sp, c)
	for e in d.get("weeds", []):
		var wc: Array = e.get("c", [])
		var wid := str(e.get("t", ""))
		if wc.size() != 2 or not Content.weed_types.has(wid):
			last_load["dropped"] = int(last_load["dropped"]) + 1
			continue
		var c := Vector2i(int(wc[0]), int(wc[1]))
		if not is_land(c) or not is_free_for_weed(c):
			last_load["dropped"] = int(last_load["dropped"]) + 1
			continue
		add_weed(wid, c).apply_state(e)
	for tc in d.get("trash", []):  # after the weeds: occupancy is rebuilt from what was restored
		if tc is Array and tc.size() == 2:
			add_trash(Vector2i(int(tc[0]), int(tc[1])))
	combo_progress = d.get("combo_progress", {})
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

	_ground_drawn.clear()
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
		# Ground with its own atlas (dirt ...) is drawn from that instead of the grass piece.
		var gsheet := Content.ground_sheet(map.ground_id(c))
		if gsheet != "":
			var gatlas := Art.sheet(gsheet)
			if gatlas != null and _draw_atlas_tile(gatlas, piece, c, p, gsheet):
				_ground_drawn[c] = true
				continue
		if atlas != null and _draw_atlas_tile(atlas, piece, c, p):
			continue
		IslandPlaceholder.draw_piece(self, piece, p, c.x + c.y, c)

	_draw_ground()
	_draw_plot_placeholders(hx, hy)
	Worksites.draw_plates(self)

	# Placement / hover highlight.
	if hover != NO_CELL and held != null:
		var c := cell_to_pos(hover)
		var tint := Color(0.5, 1.0, 0.6, 0.35)
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -hy), c + Vector2(hx, 0), c + Vector2(0, hy), c + Vector2(-hx, 0)]), tint)
		if held != null:
			draw_circle(c + Vector2(0, -10), 7.0, Color(held.color, 0.7))


## Draws tile `piece` from the tile atlas (art/tiles/tiles_atlas.png). False if this piece has no
## art (a blank cell or an unknown name), so the code-drawn placeholder is used for it alone.
func _draw_atlas_tile(atlas: Art.Sheet, piece: String, c: Vector2i, p: Vector2, sheet_id := "tiles.atlas") -> bool:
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
	return Art.draw(self, sheet_id, i, p)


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
	objects_changed.emit()


## What the building's requirements count (see Home.requirement_status).
func home_counts() -> Dictionary:
	return {"weeds": weeds.size(), "creatures": creatures.size()}


## The outline changed without a re-layout (the bus came or left): the window shape must be rebuilt.
func hull_changed() -> void:
	layout_version += 1
	objects_changed.emit()


## Debug only: every few seconds, check that the claim map still matches the characters (repairs and warns). Off by default.
func debug_claim_check(on: bool) -> void:
	if on and _soft_check == null:
		_soft_check = Timer.new()
		_soft_check.wait_time = Tuning.CLAIM_SANITY_SECONDS
		_soft_check.timeout.connect(soft.sanity)
		add_child(_soft_check)
		_soft_check.start()
	elif not on and _soft_check != null:
		_soft_check.queue_free()
		_soft_check = null


## Rebuild the claims from where everyone stands (after a load).
func rebuild_claims() -> void:
	var all: Array = []
	all.append_array(Residents.people())
	all.append_array(Visits.visitors)
	soft.rebuild(all)


## Debug: make a resident and a visitor want the same tile (the visitor first, then the resident, who has priority, so the visitor yields).
func debug_claim_conflict() -> String:
	var res: Array[Person] = Residents.people().filter(func(p: Person) -> bool: return p.holds_claim())
	if res.is_empty():
		return "no resident to test with"
	if Visits.visitors.filter(func(v: Person) -> bool: return v.role == Person.Role.VISITOR and v.holds_claim()).is_empty():
		Visits.debug_spawn_visitor()
	var vis: Array = Visits.visitors.filter(func(v: Person) -> bool: return v.role == Person.Role.VISITOR and v.holds_claim())
	if vis.is_empty():
		return "no visitor to test with"
	var tiles := map.walkable_cells().filter(func(c: Vector2i) -> bool: return soft.standable(map, c) and soft.holders_at(c).is_empty())
	if tiles.is_empty():
		return "no free tile"
	var c: Vector2i = tiles.pick_random()
	(vis[0] as Person).debug_stand_near(c)
	get_tree().create_timer(1.5).timeout.connect(func() -> void:
		if is_instance_valid(res[0]):
			res[0].debug_stand_near(c))
	return "visitor goes to %s, then the resident wants it too" % [c]


## Debug: the market stall on the first tile where it fits, without the placement mode (and without paying).
func debug_build_stall() -> bool:
	if Kiosk.by_id("market_stall") != null:
		return false
	return debug_build("market_stall")


## Debug: puts a placeable on the first tile where it fits, at once (no order, no cost).
func debug_build(id: String) -> bool:
	var def := Content.placeable_def(id)
	if def.is_empty():
		return false
	for y in range(Tuning.GRID):
		for x in range(Tuning.GRID):
			var c := Vector2i(x, y)
			if map.can_place_plus(def, c, 0, people_cells())["ok"]:
				place_object(id, c, 0)
				return true
	return false


## The mouse is over the workshop.
func _workshop_hit() -> bool:
	return Workshop.exists() and Workshop.building.hit_test(get_local_mouse_position())


## The placed Groundskeeper's stand, or null.
func stand() -> PlacedObject:
	for po in placed:
		if po.def_id == "groundskeeper" and not po.lifted:
			return po
	return null


func _restaurant_hit() -> bool:
	return Restaurant.exists() and Restaurant.po.hit_test(get_local_mouse_position())


func _pet_house_hit() -> bool:
	var po := Pets.house()
	return po != null and not po.lifted and po.hit_test(get_local_mouse_position())


func _stand_hit() -> bool:
	var po := stand()
	return po != null and po.hit_test(get_local_mouse_position())


## A soft highlight on the main building while the mouse is over it (and no UI is). Runs on mouse movement only and touches the
## building only when the answer changes, so an idle island does nothing.
func _update_home_hover() -> void:
	if paint != null and paint.active:  # the buildings are see-through while painting; a hover glow would make them solid again
		return
	var on := held == null and home_building != null and home_building.visible \
		and not _over_ui(get_viewport().get_mouse_position()) and home_building.hit_test(get_local_mouse_position())
	if on != _home_hover:
		_home_hover = on
		if home_building != null:
			home_building.set_hover(on)
	var hs: Stall = Kiosk.stall_at(get_local_mouse_position()) if held == null and not _over_ui(get_viewport().get_mouse_position()) else null
	var hpo: PlacedObject = hs.po if hs != null else null
	if hpo != _stall_hover:
		if _stall_hover != null and is_instance_valid(_stall_hover):
			_stall_hover.modulate = Color.WHITE
		_stall_hover = hpo
		if hpo != null:
			hpo.modulate = Color(1.2, 1.2, 1.2)
	var ws := held == null and _workshop_hit() and not _over_ui(get_viewport().get_mouse_position())
	if ws != _workshop_hover:
		_workshop_hover = ws
		if Workshop.exists():
			Workshop.building.modulate = Color(1.2, 1.2, 1.2) if ws else Color.WHITE
	var rh := held == null and _restaurant_hit() and not _over_ui(get_viewport().get_mouse_position())
	if rh != _restaurant_hover:
		_restaurant_hover = rh
		if Restaurant.exists():
			Restaurant.po.modulate = Color(1.2, 1.2, 1.2) if rh else Color.WHITE
	var ph := held == null and _pet_house_hit() and not _over_ui(get_viewport().get_mouse_position())
	if ph != _pet_house_hover:
		_pet_house_hover = ph
		if Pets.house() != null:
			Pets.house().modulate = Color(1.2, 1.2, 1.2) if ph else Color.WHITE
	var sh := held == null and _stand_hit() and not _over_ui(get_viewport().get_mouse_position())
	if sh != _stand_hover:
		_stand_hover = sh
		var sp := stand()
		if sp != null:
			sp.modulate = Color(1.2, 1.2, 1.2) if sh else Color.WHITE


# ---------------------------------------------------------------- placed objects

## Cells of every character who stands on the island (not indoors): placement may cover them if they can step aside.
func people_cells() -> Array:
	var out: Array = []
	for p in Residents.people():
		if is_instance_valid(p) and not p.is_awake_inside() and not p.is_asleep_inside():
			out.append(p.cell)
	for v in Visits.visitors:
		if is_instance_valid(v):
			out.append(v.cell)
	return out


# ------------------------------------------------------------------ houses (placeables with `beds`)

## Is a placeable of this id on the island, or ordered from the workshop and not built yet? (`except`: the one being moved, which does not count.)
## Placeables marked `"unique": true` can only exist once.
func is_placed(id: String, except: PlacedObject = null) -> bool:
	for po in placed:
		if po.def_id == id and po != except:
			return true
	for j in Workshop.jobs:
		if str(j.get("kind", "")) == "place" and str(j.get("id", "")) == id:
			return true
	return false


## Places for residents (keepers not counted) in a placed building: its `beds` (houses) plus its `spots` minus its keeper (`staff`).
## `spots` can grow with the building's upgrade level (see placeables.json).
func resident_places(po: PlacedObject) -> int:
	var d: Dictionary = Content.placeables.get(po.def_id, {})
	var keeper := 1 if d.has("staff") else 0
	return maxi(0, int(d.get("beds", 0))) + maxi(0, int(po.stat("spots", 0)) - keeper)


## How many people live in a building, keeper included ("1/2 residents" on its page): `spots`, or `beds` for a house.
func building_spots(po: PlacedObject) -> int:
	var d: Dictionary = Content.placeables.get(po.def_id, {})
	return maxi(0, int(d.get("beds", 0))) + maxi(0, int(po.stat("spots", 0)))


## The buildings residents can live in (houses with beds, buildings with spots beyond their keeper) that stand now, in a fixed order (by id):
## the order places are given out in. One being moved is left out.
func houses() -> Array[PlacedObject]:
	var out: Array[PlacedObject] = []
	for po in placed:
		if not po.lifted and resident_places(po) > 0:
			out.append(po)
	out.sort_custom(func(a: PlacedObject, b: PlacedObject) -> bool: return a.def_id < b.def_id)
	return out


## How many residents the buildings add to the cap (one being moved still counts).
func house_beds() -> int:
	var n := 0
	for po in placed:
		n += resident_places(po)
	return n


## Where the people of a building go to bed: the cell in front of its door (an access tile tagged "door"), else its stand tile; NO_CELL if neither.
func house_door(po: PlacedObject) -> Vector2i:
	var stand := IslandMap.NO_CELL
	for a in Occupancy.access_cells(Content.placeable_def(po.def_id), po.tile, po.orientation):
		if str(a["tag"]) == "door":
			return a["cell"]
		if str(a["tag"]) == "stand" and stand == IslandMap.NO_CELL:
			stand = a["cell"]
	return stand


## The standing building of this id (not one being moved), or null.
func placed_of(def_id: String) -> PlacedObject:
	for po in placed:
		if po.def_id == def_id and not po.lifted:
			return po
	return null


# ------------------------------------------------------------------ ground (the Groundskeeper's tiles)

## Why `c` cannot take the ground type `id` ("" = it can): not land, the main building or dock, no such type, or it already is that.
func ground_problem(c: Vector2i, id: String) -> String:
	if not Content.ground_types.has(id):
		return "unknown_ground"
	if not map.is_land(c):
		return "sky"
	if map.occ.has_ground(c, Occupancy.F_DOCK) or map.pier_platform.has(c):
		return "dock"
	if map.occ.has_ground(c, Occupancy.F_FOOTPRINT):
		return "building"
	if map.occ.has_ground(c, Occupancy.F_PLOT):
		return "reserved_plot"
	if map.ground_id(c) == ("" if id == "grass" else id):
		return "already"
	return ""


## Lays ground type `id` on `cells`: every tile that can take it changes (weeds on ground that forbids them are pulled up) and each costs the type's
## price (all or nothing: not enough money changes nothing). Returns {ok, reason, painted (tiles changed), cost}. `charge` false: no payment (loading, tests).
func paint_ground(cells: Array, id: String, charge := true) -> Dictionary:
	var todo: Array[Vector2i] = []
	for c in cells:
		if ground_problem(c, id) == "" and not todo.has(c):
			todo.append(c)
	var cost := todo.size() * int((Content.ground_types.get(id, {}) as Dictionary).get("cost", 0))
	if charge and cost > 0 and not Economy.can_afford(cost):
		return {"ok": false, "reason": "not_enough_money", "painted": 0, "cost": cost}
	if charge and cost > 0:
		Economy.spend(cost)
	for c in todo:
		map.set_ground(c, "" if id == "grass" else id)
		if weeds.has(c) and map.ground_blocks_weeds(c):
			remove_weed(weeds[c])
	if not todo.is_empty():
		queue_redraw()
	return {"ok": not todo.is_empty(), "reason": "" if not todo.is_empty() else "nothing_to_do", "painted": todo.size(), "cost": cost if charge else 0}


## Placeholder look of the paved tiles until there is ground art: a flat fill and a faint edge on the tile's top.
## Ground cells that the land loop already drew from their own atlas this redraw.
var _ground_drawn := {}


func _draw_ground() -> void:
	for c in map.ground:
		var e: Dictionary = Content.ground_types.get(map.ground[c], {})
		if _ground_drawn.has(c):
			continue  # already drawn from its own atlas with the land
		var col: Array = e.get("color", [0.5, 0.5, 0.5])
		var poly := map.cell_polygon(c)
		if poly.size() < 3:
			continue
		draw_colored_polygon(poly, Color(float(col[0]), float(col[1]), float(col[2])))
		var closed := poly.duplicate()
		closed.append(poly[0])
		draw_polyline(closed, Color(0, 0, 0, 0.14), 1.0)


## Puts a placeable on the island (the caller validated with can_place_plus; the placement mode did): weeds underneath are removed, the
## occupancy layer, the access tags and the pathfinding grid are updated, the click-through shape is rebuilt, characters standing there
## step aside (residents first), a placeholder dust puff plays and the game is saved.
func place_object(id: String, tile: Vector2i, o: int) -> PlacedObject:
	var def := Content.placeable_def(id)
	var r := map.can_place_plus(def, tile, o, people_cells())
	var cells: Array[Vector2i] = r["cells"] if not (r["cells"] as Array).is_empty() else Occupancy.footprint_cells(def, tile, o)
	var po := _create_placed(id, def, tile, o, cells)
	_make_room(cells)
	if Kiosk.is_stall_id(id):
		Kiosk.on_placed(po)
	if id == "workshop":
		Workshop.on_placed(po)
	if id == "groundskeeper":
		Groundskeeper.on_placed(po)
	if id == "restaurant":
		Restaurant.on_placed(po)
	if id == Pets.HOUSE:
		Pets.sync()
	spawn_fx("dust", po.position)
	SaveSystem.save_game()
	return po


## Puts a work object (farm plot, hive ...) where the player chose: people on the tiles step aside, a dust puff plays, the game is saved.
func place_worksite(wid: String, owner_arch: String, tile: Vector2i, o: int, r: Dictionary) -> Worksite:
	var cells: Array[Vector2i] = r["cells"]
	var ws := Worksites.place_at(wid, owner_arch, tile, o, r)
	_make_room(cells)
	spawn_fx("dust", map.anchor(cells[0]))
	hull_changed()
	SaveSystem.save_game()
	return ws


## Loading a save: the same, without effects or characters (they are placed after).
func restore_placed(id: String, tile: Vector2i, o: int) -> PlacedObject:
	var def := Content.placeable_def(id)
	var r := map.can_place(def, tile, o)
	if not r["ok"]:
		last_load["dropped"] = int(last_load.get("dropped", 0)) + 1
		return null
	return _create_placed(id, def, tile, o, r["cells"])


func _create_placed(id: String, def: Dictionary, tile: Vector2i, o: int, cells: Array[Vector2i]) -> PlacedObject:
	for c in cells:
		if weeds.has(c):
			remove_weed(weeds[c])
	var po := PlacedObject.new()
	po.setup(map, id, tile, o, cells)
	po.apply_season(Seasons.season)
	if Kiosk.is_stall_id(id):
		Kiosk.register(po)
	if id == "workshop":
		Workshop.building = po
	if id == "groundskeeper":
		Groundskeeper.building = po
	if id == "restaurant":
		Restaurant.po = po
	_entities.add_child(po)
	placed.append(po)
	_attach_lantern(po)
	_occupy_placed(po, def)
	Animals.refresh_layout()
	hull_changed()
	return po


## Puts something into the island's node tree in front of the ground, y-sorted with everyone else (chairs).
func add_sorted(n: Node) -> void:
	_entities.add_child(n)


## The tiles, blocking and access tags of a placed object (also used again when one is moved).
func _occupy_placed(po: PlacedObject, def: Dictionary) -> void:
	for c in po.cells:
		map.occ.set_occupant(c, Occupancy.Occ.PLACED, po)
	for c in Occupancy.solid_cells(def, po.tile, po.orientation):
		map.set_blocked(c, true)
	const TAGS := {"stand": Occupancy.Tag.STAND, "serving": Occupancy.Tag.SERVING, "waiting": Occupancy.Tag.WAITING, "entrance": Occupancy.Tag.DELIVERY, "door": Occupancy.Tag.HOUSE_DOOR}
	for a in Occupancy.access_cells(def, po.tile, po.orientation):
		if TAGS.has(str(a["tag"])):
			map.occ.add_tag(a["cell"], TAGS[str(a["tag"])])
	Seats.register(po)


func _vacate_placed(po: PlacedObject, def: Dictionary) -> void:
	Seats.unregister(po)
	for c in po.cells:
		map.occ.clear_occupant(c)
	for c in Occupancy.solid_cells(def, po.tile, po.orientation):
		map.set_blocked(c, false)
	for a in Occupancy.access_cells(def, po.tile, po.orientation):
		for t in [Occupancy.Tag.STAND, Occupancy.Tag.SERVING, Occupancy.Tag.WAITING, Occupancy.Tag.DELIVERY, Occupancy.Tag.HOUSE_DOOR]:
			map.occ.remove_tag(a["cell"], t)


## MOVING (Phase 3). `lift_placed` takes an object up: tiles, blocking and access tags are free and it is hidden, but it stays in `placed` with its stock,
## its keeper and its state. `drop_placed` puts it down at a spot the placement validated (or, after Esc, at the old one). No effects of its own beyond a dust puff.
func lift_placed(po: PlacedObject) -> void:
	_vacate_placed(po, Content.placeable_def(po.def_id))
	po.visible = false
	po.lifted = true
	hull_changed()


func drop_placed(po: PlacedObject, tile: Vector2i, o: int) -> void:
	var def := Content.placeable_def(po.def_id)
	var cells := Occupancy.footprint_cells(def, tile, o)
	for c in cells:
		if weeds.has(c):
			remove_weed(weeds[c])
	po.setup(map, po.def_id, tile, o, cells)
	po.reset_layers()
	_attach_lantern(po)
	po.apply_season(Seasons.season)
	po.visible = true
	po.lifted = false
	_occupy_placed(po, def)
	_make_room(cells)
	if Kiosk.stall_of(po) != null:
		Kiosk.on_moved(po)
	if po == Workshop.building:
		Workshop.on_moved(po)
	if po == Groundskeeper.building:
		Groundskeeper.on_moved(po)
	if po == Restaurant.po:
		Restaurant.on_moved(po)
	spawn_fx("dust", po.position)
	Animals.refresh_layout()
	hull_changed()
	SaveSystem.save_game()


## Debug: flips the mirror state of a placed building in place (lifts it and puts it down again, or leaves it if the mirrored footprint does not fit).
func debug_mirror(po: PlacedObject) -> void:
	if po == null or not is_instance_valid(po):
		return
	var def := Content.placeable_def(po.def_id)
	var o := 1 - po.orientation
	lift_placed(po)
	var r := map.can_place_plus(def, po.tile, o, people_cells())
	drop_placed(po, po.tile, o if r["ok"] else po.orientation)


## Removes a placed object and frees its tiles and access tags (edit mode, Phase 7).
func remove_placed(po: PlacedObject) -> void:
	if Kiosk.stall_of(po) != null:
		Kiosk.on_removed(po)
	if po == Workshop.building:
		Workshop.on_removed(po)
	if po == Groundskeeper.building:
		Groundskeeper.on_removed(po)
	if po == Restaurant.po:
		Restaurant.on_removed(po)
	var def := Content.placeable_def(po.def_id)
	_vacate_placed(po, def)
	_detach_lantern(po)
	placed.erase(po)
	po.queue_free()
	Animals.refresh_layout()
	hull_changed()


## Everyone standing on, or walking across, the new object's tiles moves off them: residents first, then visitors.
func _make_room(cells: Array[Vector2i]) -> void:
	for p in Residents.people():
		if is_instance_valid(p):
			p.step_aside(cells)
	for v in Visits.visitors:
		if is_instance_valid(v):
			v.step_aside(cells)
