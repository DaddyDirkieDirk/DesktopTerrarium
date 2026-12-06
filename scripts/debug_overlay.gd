class_name DebugOverlay
extends Node2D
## F3 toggles an art-checking overlay on the island: tile outlines, walkable and blocked cells,
## every sprite's pivot (the point its image is placed by) and the windmill's 3x3 footprint.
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
	var hx := Tuning.TILE.x * 0.5
	var hy := Tuning.TILE.y * 0.5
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
		draw_circle(map.anchor(c), 2.5, Color(0.2, 1.0, 0.3, 0.9))
	for c in map.blocked:
		var p := terrarium.cell_to_pos(c)
		draw_line(p + Vector2(-8, -4), p + Vector2(8, 4), Color(1, 0.2, 0.2, 0.9), 2.0)
		draw_line(p + Vector2(-8, 4), p + Vector2(8, -4), Color(1, 0.2, 0.2, 0.9), 2.0)
	# Windmill footprint: the 3x3 block of cells around the site.
	if map.site != IslandMap.NO_CELL:
		var m := terrarium.cell_to_pos(map.site)
		var r := PackedVector2Array([
			m + Vector2(0, -3 * hy), m + Vector2(3 * hx, 0), m + Vector2(0, 3 * hy), m + Vector2(-3 * hx, 0)])
		r.append(r[0])
		draw_polyline(r, Color(1, 0.6, 0.1, 0.95), 2.0)
	# Sprite pivots.
	var pivots: Array[Vector2] = []
	for p in terrarium.plants.values():
		pivots.append(terrarium.to_local(p.global_position))
	for d in terrarium.decor_nodes:
		pivots.append(terrarium.to_local(d.global_position))
	for cr in terrarium.creatures:
		pivots.append(terrarium.to_local(cr.global_position))
	if terrarium.cat != null:
		pivots.append(terrarium.to_local(terrarium.cat.global_position))
	if terrarium.windmill != null:
		pivots.append(terrarium.to_local(terrarium.windmill.global_position))
		pivots.append(terrarium.to_local(terrarium.windmill.global_position) + terrarium.windmill.hub_offset())
	for p in pivots:
		draw_line(p + Vector2(-6, 0), p + Vector2(6, 0), Color(1, 0.2, 0.9), 1.0)
		draw_line(p + Vector2(0, -6), p + Vector2(0, 6), Color(1, 0.2, 0.9), 1.0)
	var font := ThemeDB.fallback_font
	var at := map.bounds.position + Vector2(4, 14)
	draw_string(font, at, "F3 art debug: white = tiles, yellow = diagonal cut, green = walkable, red x = blocked,",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
	draw_string(font, at + Vector2(0, 12), "pink + = sprite pivots, orange = windmill 3x3 footprint, F6 = reload art",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
