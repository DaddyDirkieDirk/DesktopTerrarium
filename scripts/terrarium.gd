class_name Terrarium
extends Node2D
## The isometric glass enclosure: grid, placement, tools, species combinations.

signal toast(text: String)
signal hover_info(text: String)
signal mode_changed

const GRID := 8
const TILE := Vector2(88, 44)
const WALL_H := 90.0
const MAX_CREATURES := 12
const NO_CELL := Vector2i(-1, -1)

## "water" or "remove". Ignored while `held` is set.
var tool := "water"
## Species currently being placed (dragged from the palette), or null.
var held: SpeciesData = null
## Set by the HUD: Callable(Vector2) -> bool, true if the point is over UI.
var ui_blocker := Callable()
var hover := NO_CELL

var plants := {}  # Vector2i -> Plant
var creatures: Array[Creature] = []
var combo_progress := {}  # combination id -> seconds

var _drag := false
var _entities: Node2D
var _sparkle_t := 0.0


func _ready() -> void:
	_entities = Node2D.new()
	_entities.y_sort_enabled = true
	add_child(_entities)
	var front := Node2D.new()
	front.set_script(preload("res://scripts/glass_front.gd"))
	front.z_index = 100
	add_child(front)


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


func try_place(sp: SpeciesData, c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	if sp.kind == SpeciesData.Kind.PLANT:
		if plants.has(c):
			toast.emit("That spot is already taken.")
			return false
		add_entity(sp, c, {"water": 0.5})
	else:
		if creatures.size() >= MAX_CREATURES:
			toast.emit("The terrarium is full of critters.")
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


func spawn_fx(kind: String, pos: Vector2) -> void:
	var f := Fx.new()
	f.kind = kind
	f.position = pos
	add_child(f)


func seed_starter() -> void:
	var fern: SpeciesData = Content.species.get("fern")
	var beetle: SpeciesData = Content.species.get("beetle")
	if fern != null:
		add_entity(fern, Vector2i(3, 3), {"growth": 1.0, "water": 0.7})
	if beetle != null:
		add_entity(beetle, Vector2i(5, 4))


func clear_all() -> void:
	for p in plants.values():
		p.queue_free()
	for cr in creatures:
		cr.queue_free()
	plants.clear()
	creatures.clear()
	combo_progress.clear()


# ---------------------------------------------------------------- modes

func begin_place(sp: SpeciesData) -> void:
	held = sp
	_drag = true
	mode_changed.emit()


func set_tool(t: String) -> void:
	tool = t
	held = null
	_drag = false
	mode_changed.emit()


func cancel_held() -> void:
	if held != null:
		held = null
		_drag = false
		mode_changed.emit()


# ---------------------------------------------------------------- input

func _over_ui(p: Vector2) -> bool:
	return ui_blocker.is_valid() and ui_blocker.call(p)


func _cell_at_mouse() -> Vector2i:
	var c := pos_to_cell(get_local_mouse_position())
	return c if in_bounds(c) else NO_CELL


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		cancel_held()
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


func _click(c: Vector2i) -> void:
	if held != null:
		try_place(held, c)
		return
	var cr := creature_at(c)
	if tool == "remove":
		if cr != null:
			remove_creature(cr)
		elif plants.has(c):
			remove_plant(plants[c])
		return
	if cr != null:
		cr.react()
	if tool == "water" and plants.has(c):
		var p: Plant = plants[c]
		p.water_it()
		spawn_fx("drops", p.position)


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	var new_hover := NO_CELL
	if not _over_ui(get_viewport().get_mouse_position()):
		new_hover = _cell_at_mouse()
	if new_hover != hover:
		hover = new_hover
		queue_redraw()
	hover_info.emit(_info_text())
	_update_combos(TimeSystem.game_delta, delta)


func _info_text() -> String:
	if held != null:
		return "Placing %s - click a tile (right-click or Esc to cancel)" % held.display_name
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
			combo_progress[comb.id] = maxf(0.0, prog - dt * 0.5)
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


func _free_cell_near(c: Vector2i, need_empty: bool) -> Vector2i:
	for r in range(1, GRID):
		var options: Array[Vector2i] = []
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var n := c + Vector2i(dx, dy)
				if in_bounds(n) and not (need_empty and plants.has(n)):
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
	return {"entities": ents, "combo_progress": combo_progress}


func set_state(d: Dictionary) -> void:
	clear_all()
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


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var T := corner(-0.5, -0.5)
	var R := corner(GRID - 0.5, -0.5)
	var L := corner(-0.5, GRID - 0.5)
	var B := corner(GRID - 0.5, GRID - 0.5)
	var up := Vector2(0, -WALL_H)
	var tray := Vector2(0, 16)

	# Wooden base and back glass.
	draw_colored_polygon(PackedVector2Array([L, B, R, R + tray, B + tray, L + tray]),
		Color(0.36, 0.25, 0.18))
	draw_colored_polygon(PackedVector2Array([L, T, T + up, L + up]), Color(0.75, 0.9, 0.95, 0.20))
	draw_colored_polygon(PackedVector2Array([T, R, R + up, T + up]), Color(0.75, 0.9, 0.95, 0.14))

	# Soil tiles.
	var hx := TILE.x * 0.5
	var hy := TILE.y * 0.5
	for x in GRID:
		for y in GRID:
			var c := corner(x, y)
			var pts := PackedVector2Array([
				c + Vector2(0, -hy), c + Vector2(hx, 0), c + Vector2(0, hy), c + Vector2(-hx, 0)])
			var col := Color(0.42, 0.30, 0.20) if (x + y) % 2 == 0 else Color(0.46, 0.33, 0.22)
			if plants.has(Vector2i(x, y)):
				col = col.darkened(0.15 * plants[Vector2i(x, y)].water)
			draw_colored_polygon(pts, col)
			pts.append(pts[0])
			draw_polyline(pts, Color(0, 0, 0, 0.12), 1.0)

	# Hover / placement highlight.
	if hover != NO_CELL:
		var c := cell_to_pos(hover)
		var ok := true
		var tint := Color(1, 1, 1, 0.28)
		if held != null:
			ok = not (held.kind == SpeciesData.Kind.PLANT and plants.has(hover))
			tint = Color(0.5, 1.0, 0.6, 0.35) if ok else Color(1.0, 0.4, 0.4, 0.35)
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -hy), c + Vector2(hx, 0), c + Vector2(0, hy), c + Vector2(-hx, 0)]), tint)
		if held != null:
			draw_circle(c + Vector2(0, -10), 7.0, Color(held.color, 0.7))


func draw_front(canvas: CanvasItem) -> void:
	var T := corner(-0.5, -0.5)
	var R := corner(GRID - 0.5, -0.5)
	var L := corner(-0.5, GRID - 0.5)
	var B := corner(GRID - 0.5, GRID - 0.5)
	var up := Vector2(0, -WALL_H)
	canvas.draw_colored_polygon(PackedVector2Array([L, B, B + up, L + up]), Color(0.8, 0.95, 1.0, 0.10))
	canvas.draw_colored_polygon(PackedVector2Array([B, R, R + up, B + up]), Color(0.8, 0.95, 1.0, 0.07))
	# Reflection streaks.
	var s1 := L.lerp(B, 0.2)
	var s2 := L.lerp(B, 0.35)
	canvas.draw_colored_polygon(PackedVector2Array([s1, s2, s2 + up, s1 + up]), Color(1, 1, 1, 0.08))
	var s3 := B.lerp(R, 0.55)
	var s4 := B.lerp(R, 0.65)
	canvas.draw_colored_polygon(PackedVector2Array([s3, s4, s4 + up, s3 + up]), Color(1, 1, 1, 0.06))
	var rim := Color(0.9, 1.0, 1.0, 0.55)
	canvas.draw_polyline(PackedVector2Array([L + up, T + up, R + up, B + up, L + up]), rim, 2.0)
	for v in [L, B, R, T]:
		canvas.draw_line(v, v + up, rim, 2.0)
