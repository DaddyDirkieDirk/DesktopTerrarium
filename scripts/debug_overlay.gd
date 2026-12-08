class_name DebugOverlay
extends Node2D
## F8 previews a random island (saving off until restart). F3 toggles an art-checking overlay on the island: tile outlines, walkable and blocked cells,
## every sprite's canvas, footprint, sort line and pivot (from art/sprites.json), and the two reserved plots (home building, dock).
## Hidden by default and then free: it draws and refreshes only while it is shown.

const REFRESH := 0.2  # seconds between redraws while shown (characters move)

var terrarium: Terrarium
var _timer: Timer


func _ready() -> void:
	terrarium = get_parent() as Terrarium
	visible = false
	z_index = 200
	z_as_relative = false
	_timer = Timer.new()
	_timer.wait_time = REFRESH
	_timer.timeout.connect(queue_redraw)
	add_child(_timer)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_F3:
		set_shown(not visible)
	if k != null and k.pressed and not k.echo and k.keycode == KEY_F8:
		# Preview a random island. Saving is switched off until the game restarts.
		SaveSystem.saving_disabled = true
		terrarium.new_island(randi() % 2000000000)
		print("F8: preview island (saving disabled until restart)")


func set_shown(on: bool) -> void:
	visible = on
	if on:
		_timer.start()
		queue_redraw()
	else:
		_timer.stop()


func _draw() -> void:
	if terrarium == null or terrarium.map.land_cells.is_empty():
		return
	var map := terrarium.map
	# Tile boundaries (land half only, so a diagonal piece shows its cut).
	for c in map.land_cells:
		var poly := map.cell_polygon(c)
		var closed := poly.duplicate()
		closed.append(poly[0])
		draw_polyline(closed, Color(1, 1, 1, 0.45), 1.0)
		if map.is_diagonal(c):
			draw_polyline(closed, Color(1, 0.9, 0.2, 0.9), 1.0)
	# Walkable cells: a green dot where a walker stands in that cell. Blocked: a red cross.
	for c in map.walkable_cells():
		draw_circle(map.anchor(c), 1.5, Color(0.2, 1.0, 0.3, 0.9))
	for c in map.blocked:
		var p := terrarium.cell_to_pos(c)
		draw_line(p + Vector2(-4, -2), p + Vector2(4, 2), Color(1, 0.2, 0.2, 0.9), 1.0)
		draw_line(p + Vector2(-4, 2), p + Vector2(4, -2), Color(1, 0.2, 0.2, 0.9), 1.0)
	_draw_plots(map)
	# Every sprite: canvas bounds (cyan), footprint on the grid (orange), sort line = bottom of the
	# footprint (green), pivot (pink +). All from art/sprites.json, never from the PNG size.
	var marks: Array = []  # [sheet id, island-local position of its pivot]
	for p in terrarium.plants.values():
		marks.append(["plants." + p.species.id, terrarium.to_local(p.global_position)])
	for d in terrarium.decor_nodes:
		var dpos: Vector2 = terrarium.to_local(d.global_position)
		if d.kind == "tuft":
			dpos += Decor.offset_for("tuft", d.variant)
		marks.append(["grass." + d.kind, dpos])
	for cr in terrarium.creatures:
		marks.append(["creatures." + cr.species.id, terrarium.to_local(cr.global_position)])
	if terrarium.cat != null:
		marks.append(["cat." + terrarium.cat._anim, terrarium.to_local(terrarium.cat.global_position)])
	for m in marks:
		_draw_sheet_marks(str(m[0]), m[1])
	var font := ThemeDB.fallback_font
	var at := map.bounds.position + Vector2(2, 8)
	var lines := ["F3 art debug  (F6 reloads art)",
		"white tiles, yellow diagonal cut", "green walkable, red x blocked",
		"cyan canvas, orange footprint", "green line sort line, pink + pivot"]
	for i in lines.size():
		draw_string(font, at + Vector2(0, i * 7), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color.WHITE)


## Canvas rectangle, footprint diamond, sort line and pivot of sheet `id`, placed by its pivot at `at`.
func _draw_sheet_marks(id: String, at: Vector2) -> void:
	var sh := Art.sheet(id)
	var pink := Color(1, 0.2, 0.9)
	draw_line(at + Vector2(-3, 0), at + Vector2(3, 0), pink, 1.0)
	draw_line(at + Vector2(0, -3), at + Vector2(0, 3), pink, 1.0)
	if sh == null:
		return  # no art: only the position is known
	var k := float(sh.scale)
	var top_left := (at - sh.pivot * k).round()
	draw_rect(Rect2(top_left, Vector2(sh.frame) * k), Color(0.3, 0.9, 1.0, 0.7), false, 1.0)
	if sh.footprint.x > 0:
		var hw := sh.footprint.x * Tuning.TILE.x * 0.5
		var hh := sh.footprint.y * Tuning.TILE.y * 0.5
		draw_polyline(PackedVector2Array([at + Vector2(0, -hh), at + Vector2(hw, 0), at + Vector2(0, hh),
			at + Vector2(-hw, 0), at + Vector2(0, -hh)]), Color(1, 0.6, 0.1, 0.9), 1.0)
		var sort_y := top_left.y + sh.anchor.y * k
		draw_line(Vector2(top_left.x, sort_y), Vector2(top_left.x + sh.frame.x * k, sort_y), Color(0.3, 1.0, 0.4, 0.9), 1.0)


## The two reserved plots: home footprint (orange) and entrance strip (yellow L), dock approach
## (cyan) and platform (magenta).
func _draw_plots(map: IslandMap) -> void:
	if map.home_cell != IslandMap.NO_CELL:
		for c in map.entrance_strip:
			draw_polyline(_closed(map.cell_polygon(c)), Color(1, 0.9, 0.2, 0.9), 1.0)
		for c in IslandPlots.home_cells(map.home_cell):
			draw_polyline(_closed(map.cell_polygon(c)), Color(1, 0.6, 0.1, 0.95), 1.0)
		_draw_working_tiles(map)
	for c in map.pier_approach:
		draw_polyline(_closed(map.cell_polygon(c)), Color(0.3, 0.9, 1.0, 0.95), 1.0)
	for c in map.pier_platform:
		draw_polyline(_closed(map.cell_polygon(c)), Color(1, 0.3, 0.9, 0.95), 1.0)


func _closed(poly: PackedVector2Array) -> PackedVector2Array:
	var out := poly.duplicate()
	out.append(poly[0])
	return out


## The building's working tiles for the current stage: door (red) and counter window (blue) on the walls,
## delivery point (yellow dot), serving spot (green dot "S") and the waiting spots (green dots 1, 2, 3).
func _draw_working_tiles(map: IslandMap) -> void:
	var font := ThemeDB.fallback_font
	if map.door_cell != IslandMap.NO_CELL:
		draw_polyline(_closed(map.cell_polygon(map.door_cell)), Color(1, 0.25, 0.2), 2.0)
		draw_polyline(_closed(map.cell_polygon(map.counter_cell)), Color(0.3, 0.6, 1.0), 2.0)
	draw_circle(map.anchor(map.entrance), 2.5, Color(1, 0.9, 0.2))
	if map.serving_cell != IslandMap.NO_CELL:
		draw_circle(map.anchor(map.serving_cell), 2.5, Color(0.2, 1.0, 0.3))
		draw_string(font, map.anchor(map.serving_cell) + Vector2(-2, -4), "S", HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color.WHITE)
	for i in map.waiting_cells.size():
		var p := map.anchor(map.waiting_cells[i])
		draw_circle(p, 2.0, Color(0.2, 1.0, 0.3))
		draw_string(font, p + Vector2(-1, -4), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color.WHITE)
