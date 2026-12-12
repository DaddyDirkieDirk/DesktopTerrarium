class_name DebugOverlay
extends Node2D
## F8 previews a random island (saving off until restart). F3 toggles an art-checking overlay on the island: tile outlines, walkable and blocked cells,
## every sprite's canvas, footprint, sort line and pivot (from art/sprites.json), and the two reserved plots (home building, dock).
## Hidden by default and then free: it draws and refreshes only while it is shown.

const REFRESH := 0.2  # seconds between redraws while shown (characters move)

var terrarium: Terrarium
var _timer: Timer
var _claims_on := false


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


	if k != null and k.pressed and not k.echo and k.keycode == KEY_F11:
		new_game_overwrite()


## F11: throw the current game away. Deletes the save (nothing is written again on the way out) and restarts the game,
## which then starts a brand-new island and writes it as the new save. Every autoload starts clean that way.
func new_game_overwrite() -> void:
	SaveSystem.saving_disabled = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveSystem.path))
	print("F11: save deleted, restarting with a new island")
	OS.create_process(OS.get_executable_path(), OS.get_cmdline_args())
	get_tree().quit()


## Debug: show who holds which tile (blue = resident, orange = visitor, red = both) with the F3 overlay.
func toggle_claims() -> void:
	_claims_on = not _claims_on
	set_shown(_claims_on or visible)
	queue_redraw()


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
	_draw_occupancy(map)
	if _claims_on:
		_draw_claims(map)
	_draw_hover_reasons(map)
	_draw_plots(map)
	# Every sprite: canvas bounds (cyan), footprint on the grid (orange), sort line = bottom of the
	# footprint (green), pivot (pink +). All from art/sprites.json, never from the PNG size.
	var marks: Array = []  # [sheet id, island-local position of its pivot]
	for p in terrarium.weeds.values():
		marks.append([Content.weed_sheet, terrarium.to_local(p.global_position)])
	for d in terrarium.decor_nodes:
		marks.append(["grass." + d.kind, terrarium.to_local(d.global_position)])
	for l in terrarium.lanterns:
		marks.append(["objects.lantern", terrarium.to_local(l.global_position)])
	for cr in terrarium.creatures:
		marks.append(["creatures." + cr.species.id, terrarium.to_local(cr.global_position)])
	for m in marks:
		_draw_sheet_marks(str(m[0]), m[1])
	_draw_placed_names()
	var font := ThemeDB.fallback_font
	var at := map.bounds.position + Vector2(2, 8)
	var lines := ["F3 art debug  (F6 reloads art, F8 preview island, F11 NEW GAME: deletes save)",
		"white tiles, yellow diagonal cut", "green walkable, red x blocked",
		"cyan canvas, orange footprint", "green line sort line, pink + pivot",
		"weeds %d / target %d, litter %d / cap %d" % [terrarium.weeds.size(), terrarium.weed_target(), terrarium.trash.size(), terrarium.trash_cap()],
		"hover: can a plot / hive go here (tile = origin)?"]
	for i in lines.size():
		draw_string(font, at + Vector2(0, i * 7), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color.WHITE)


## Placed buildings and decorations: the asset file, frame rectangle, canvas and anchor, so the art can be checked against the game.
func _draw_placed_names() -> void:
	var font := ThemeDB.fallback_font
	for po in terrarium.placed:
		var e: Dictionary = Content.placeables.get(po.def_id, {})
		var art: Dictionary = e.get("art", {})
		var r: Array = art.get("rect", [0, 0, 0, 0])
		var rc: Rect2 = po.canvas_rect()
		draw_rect(rc, Color(0.3, 0.9, 1.0, 0.7), false, 1.0)
		var txt := "%s  %s [%d,%d %dx%d]  anchor %s" % [po.def_id, art.get("atlas", "?"), r[0], r[1], r[2], r[3], str(e.get("anchor", []))]
		draw_string(font, rc.position + Vector2(0, -2), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 5, Color(0.6, 1.0, 1.0))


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


## The occupancy layer: a tinted diamond per occupant type (weed green, decoration grey, crop yellow,
## worksite orange, lantern gold, other white), and one letter per interaction tag on the tile
## (F fishing, S serving, W waiting, D door, L delivery, B bus stop, A dock approach, X activity, T worker stand).
const OCC_COLORS := [Color(0, 0, 0, 0), Color(0.3, 0.85, 0.35, 0.35), Color(0.65, 0.65, 0.7, 0.45), Color(0.95, 0.9, 0.3, 0.45),
	Color(1.0, 0.6, 0.15, 0.5), Color(1.0, 0.85, 0.2, 0.6), Color(1, 1, 1, 0.4), Color(0.8, 0.55, 0.3, 0.5), Color(0.6, 0.4, 0.9, 0.5)]
const TAG_LETTERS := ["F", "S", "W", "D", "L", "B", "A", "X", "T"]


## Under the mouse: the occupant and tags of the tile, and what can_place says for each worksite object there.
func _draw_hover_reasons(map: IslandMap) -> void:
	var c := terrarium.pos_to_cell(get_local_mouse_position())
	if not map.is_land(c):
		return
	var font := ThemeDB.fallback_font
	var lines: Array[String] = ["%s  %s" % [Occupancy.OCC_NAMES[map.occ.occupant_type(c)], str(map.occ.tag_names(c))]]
	for id in Worksites.defs:
		var def := Worksites.place_def(str(id))
		for o in def["orientations"]:
			var r := map.can_place(def, c, int(o))
			lines.append("%s/%d: %s" % [id, o, "ok" if r["ok"] else str(r["reason"])])
	for pid in Content.placeables:
		var pdef := Content.placeable_def(str(pid))
		var pr := map.can_place_plus(pdef, c, int(pdef["orientations"][0]), terrarium.people_cells())
		lines.append("%s: %s" % [pid, "ok" if pr["ok"] else Placement.reason_text(str(pr["reason"]))])
	var at := map.anchor(c) + Vector2(8, -10)
	for i in lines.size():
		draw_string(font, at + Vector2(0, i * 7), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(1, 1, 0.6))


func _draw_claims(map: IslandMap) -> void:
	var font := ThemeDB.fallback_font
	var cells := terrarium.soft.debug_cells()
	for c in cells:
		var rv: Array = cells[c]
		var col := Color(0.3, 0.55, 1.0, 0.55) if rv[1] == 0 else (Color(1.0, 0.6, 0.2, 0.55) if rv[0] == 0 else Color(1.0, 0.2, 0.2, 0.6))
		draw_colored_polygon(map.cell_polygon(c), col)
		draw_string(font, map.anchor(c) + Vector2(-2, -2), "%dr%dv" % [rv[0], rv[1]], HORIZONTAL_ALIGNMENT_LEFT, -1, 5, Color.WHITE)
	draw_string(font, map.bounds.position + Vector2(2, 1), terrarium.soft.debug_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(0.6, 0.8, 1.0))


func _draw_occupancy(map: IslandMap) -> void:
	var font := ThemeDB.fallback_font
	for c in map.occ.occupied_cells():
		var poly := map.cell_polygon(c)
		if poly.size() >= 3:
			draw_colored_polygon(poly, OCC_COLORS[map.occ.occupant_type(c)])
	for t in TAG_LETTERS.size():
		for c in map.occ.cells_with_tag(t):
			draw_string(font, map.anchor(c) + Vector2(-2 + t % 3 * 3, 3 - t / 3 * 3), TAG_LETTERS[t], HORIZONTAL_ALIGNMENT_LEFT, -1, 5, Color(1, 1, 1, 0.95))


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


## The building's working tiles for the current stage: the door (red) and the delivery point (yellow dot). The market stall's
## serving, waiting and staff tiles show as the S, W and T tag letters of the occupancy layer.
func _draw_working_tiles(map: IslandMap) -> void:
	if map.door_cell != IslandMap.NO_CELL:
		draw_polyline(_closed(map.cell_polygon(map.door_cell)), Color(1, 0.25, 0.2), 2.0)
	draw_circle(map.anchor(map.entrance), 2.5, Color(1, 0.9, 0.2))
