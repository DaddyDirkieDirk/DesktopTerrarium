class_name HomeBuilding
extends Node2D
## The home building, drawn on the home plot. Every stage shares one footprint and one canvas
## (Home.canvas, default 128x128); a stage is a stack of layers (body, windows, chimney smoke...) that
## the stage's data lists. A layer uses art sheet "home.<stage>" (body) or "home.<stage>.<layer>" if
## it exists in art/sprites.json, otherwise a code-drawn placeholder. While something is being built
## the scaffold ("home.construction") is shown instead.
##
## The node stands at the CENTRE of the footprint, and that line is the y-sort line. For an object that
## covers several tiles the bottom corner is the wrong line: the entrance row in front of the door is
## higher on screen than that corner, yet it is in front of the building. The centre line puts everyone
## who is past the front edge (on either axis) in front, and everyone beside or behind it behind.

const BEAT := 0.25  # seconds between checks whether the picture needs repainting

var _sig := ""      # what was drawn last (repaint only when this changes)
var _timer: Timer
var _t := 0.0


func _ready() -> void:
	Home.changed.connect(queue_redraw)
	Art.reloaded.connect(queue_redraw)
	Settings.changed.connect(queue_redraw)
	Residents.occupancy_changed.connect(_on_occupancy)
	_timer = Timer.new()
	_timer.wait_time = BEAT
	_timer.autostart = true
	_timer.timeout.connect(_beat)
	add_child(_timer)


## Where the building stands, island-local: the centre of its footprint (the pivot and sort line).
static func stand_position(home_cell: Vector2i) -> Vector2:
	var c := IslandPlots.home_centre(home_cell)
	return IslandMap.corner(c.x, c.y)


func _pivot() -> Vector2:
	return Vector2.ZERO


func canvas_rect() -> Rect2:
	return Rect2(Vector2(-Home.canvas.x * 0.5, Home.foot_below() - Home.canvas.y), Home.canvas)


func hit_test(local_pos: Vector2) -> bool:
	# The canvas above the footprint's middle line, plus the footprint diamond below it, so clicks on
	# the tiles beside the building's lower corners still reach those tiles.
	var p := local_pos - position
	if not canvas_rect().has_point(p):
		return false
	var rel := p - _pivot()
	if rel.y <= 0.0:
		return true
	var hw := float(Tuning.HOME_PLOT_W + Tuning.HOME_PLOT_D) * Tuning.TILE.x * 0.25
	var hh := float(Tuning.HOME_PLOT_W + Tuning.HOME_PLOT_D) * Tuning.TILE.y * 0.25
	return absf(rel.x) / hw + rel.y / hh <= 1.0


## Someone went in, came out, fell asleep or woke: repaint only if that changes which layers are shown.
func _on_occupancy() -> void:
	if visible and _signature() != _sig:
		queue_redraw()


func _beat() -> void:
	if not visible:
		return
	# Only an animated layer needs a fast beat; otherwise just notice dusk and dawn now and then.
	var animated := false
	if Settings.motion < 2:
		for l in _layers():
			if l.get("animated", false) and _shown(l):
				animated = true
	var wait := BEAT if animated else 2.0
	if not is_equal_approx(_timer.wait_time, wait):
		_timer.wait_time = wait
	_t += _timer.wait_time
	if _signature() != _sig:
		queue_redraw()


## Everything that changes the picture without a signal: night, and the animation frame.
func _signature() -> String:
	var night := TimeSystem.is_night()
	var frames := ""
	if Settings.motion < 2:
		for l in _layers():
			if l.get("animated", false):
				frames += str(int(_t * float(l.get("fps", 2.0))) % 4)
	var shown := ""  # which layers are on (their conditions can depend on who is inside)
	for l in _layers():
		shown += "1" if _shown(l) else "0"
	return "%s|%s|%s" % [night, frames, shown]


func _layers() -> Array:
	return Home.current().get("layers", [{"id": "body"}])


## Whether a layer is drawn now, by its `when`: "night" / "day" (the sun), "lit" (someone is awake inside and it is not full
## daylight), "dark" (nobody is), "asleep" (someone is asleep inside), else always. A layer may also name a `resident` (a pool id):
## then "lit" and "asleep" are about that resident only, so a window can show who is up.
func _shown(l: Dictionary) -> bool:
	var who := str(l.get("resident", ""))
	match str(l.get("when", "always")):
		"night":
			return TimeSystem.is_night()
		"day":
			return not TimeSystem.is_night()
		"lit":
			return Residents.lit_inside(who)
		"dark":
			return not Residents.lit_inside(who)
		"asleep":
			return Residents.asleep_inside(who)
	return true


func _frame_of(l: Dictionary) -> int:
	if Settings.motion >= 2 or not l.get("animated", false):
		return 0
	return int(_t * float(l.get("fps", 2.0)))


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	_sig = _signature()
	var pv := _pivot()
	if Home.building != "":
		if not Art.draw(self, "home.construction", 0, pv):
			_draw_scaffold()
		return
	for l in _layers():
		if not _shown(l):
			continue
		var id := str(l.get("id", "body"))
		var sheet_id := "home." + Home.stage + ("" if id == "body" else "." + id)
		var f := _frame_of(l)
		if Art.sheet(sheet_id) != null:
			Art.draw_variant(self, sheet_id, f, pv)
		else:
			_placeholder(id, f)


## Footprint corners relative to this node (N, E, S, W).
func _corners() -> PackedVector2Array:
	var hw := float(Tuning.HOME_PLOT_W + Tuning.HOME_PLOT_D) * Tuning.TILE.x * 0.25
	var hh := float(Tuning.HOME_PLOT_W + Tuning.HOME_PLOT_D) * Tuning.TILE.y * 0.25
	var p := _pivot()
	return PackedVector2Array([p + Vector2(0, -hh), p + Vector2(hw, 0), p + Vector2(0, hh), p + Vector2(-hw, 0)])


func _tier() -> int:
	var t := 0
	var id := Home.stage
	while id != Home.start_id and t < 8:
		t += 1
		var found := false
		for sid in Home.stages:
			if Home.stages[sid]["next"].has(id):
				id = sid
				found = true
				break
		if not found:
			break
	return t


func _stage_color() -> Color:
	var h := float(absi(Home.stage.hash()) % 360) / 360.0
	return Color.from_hsv(h, 0.35, 0.8)


## 1 for 32 px tiles, 0.5 for 16 px: how much the code-drawn art is shrunk.
func _design_scale() -> float:
	return float(Tuning.TILE_SIZE) / 32.0


func _scaled(pts: PackedVector2Array, factor: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(p * factor)
	return out


## The code-drawn stand-in. It is written for 32 px tiles ("design size") and drawn scaled down to the real tile size.
func _placeholder(layer: String, f: int) -> void:
	var k := _design_scale()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(k, k))
	_placeholder_design(layer, f, k)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _placeholder_design(layer: String, f: int, k: float) -> void:
	var c := _scaled(_corners(), 1.0 / k)
	var n := c[0]
	var e := c[1]
	var s := c[2]
	var w := c[3]
	var tier := _tier()
	var h := minf(24.0 + 12.0 * float(tier), Home.canvas.y / k - 40.0)
	var up := Vector2(0, -h)
	var col := _stage_color()
	match layer:
		"body":
			if tier == 0:
				# A tent: two canvas faces meeting at a ridge, and a dark doorway on the south-east face.
				var apex := s + Vector2(0, -38)
				var front := s + Vector2(0, 2)
				var right_foot := s + Vector2(28, -6)
				draw_colored_polygon(PackedVector2Array([s + Vector2(-28, -6), front, apex]), col.darkened(0.15))
				draw_colored_polygon(PackedVector2Array([front, right_foot, apex]), col)
				var da := front.lerp(right_foot, 0.2)
				var db := front.lerp(right_foot, 0.55)
				draw_colored_polygon(PackedVector2Array([da, db, (da + db) * 0.5 + Vector2(0, -15)]), Color(0.15, 0.12, 0.1))
				return
			draw_colored_polygon(PackedVector2Array([w, s, s + up, w + up]), col)
			draw_colored_polygon(PackedVector2Array([s, e, e + up, s + up]), col.darkened(0.18))
			draw_colored_polygon(PackedVector2Array([n + up, e + up, s + up, w + up]), col.darkened(0.4))
			# The door: a footprint cell on the south-east (+x) wall.
			var d := _scaled(_door_edge(), 1.0 / k)
			draw_colored_polygon(PackedVector2Array([d[0], d[1], d[1] + Vector2(0, -14), d[0] + Vector2(0, -14)]),
				Color(0.2, 0.14, 0.1))
		"shop":
			# The counter window: an open window with a ledge, on the south-west (+y) wall, facing out.
			var ce := _scaled(_counter_edge(), 1.0 / k)
			var out := Vector2(-16.0, 8.0) * 0.3  # a third of a cell outwards
			draw_colored_polygon(PackedVector2Array([ce[0] + Vector2(0, -6), ce[1] + Vector2(0, -6),
				ce[1] + Vector2(0, -17), ce[0] + Vector2(0, -17)]), Color(1.0, 0.88, 0.5))
			draw_colored_polygon(PackedVector2Array([ce[0] + Vector2(0, -6), ce[1] + Vector2(0, -6),
				ce[1] + Vector2(0, -6) + out, ce[0] + Vector2(0, -6) + out]), Color(0.45, 0.3, 0.16))
		"shop_awning":
			# A striped awning over the window that flutters (animated overlay: `f` is the frame).
			var ae := _scaled(_counter_edge(), 1.0 / k)
			var drop := Vector2(-3.5, 1.8) + Vector2(0, 1.0 if f % 2 == 0 else 2.0)
			for i in 3:
				var p0 := ae[0].lerp(ae[1], float(i) / 3.0) + Vector2(0, -17)
				var p1 := ae[0].lerp(ae[1], float(i + 1) / 3.0) + Vector2(0, -17)
				draw_colored_polygon(PackedVector2Array([p0, p1, p1 + drop, p0 + drop]),
					Color(0.85, 0.25, 0.25) if i % 2 == 0 else Color(0.95, 0.93, 0.88))
		"windows":
			var lit := Color(1.0, 0.85, 0.4)
			for sx in [-1, 1]:
				var b := s + Vector2(float(sx) * 28.0 - 3.5, -h * 0.5 - 8.0)
				draw_rect(Rect2(b, Vector2(7, 8)), lit)
		"smoke":
			var base := e + Vector2(-18, 0) + up + Vector2(0, -6)
			for i in 3:
				var life := fposmod(float(f) + float(i) * 1.3, 4.0) / 4.0
				var r := 2.0 + 2.5 * life
				draw_circle(base + Vector2(2.0 * sin(life * 6.0 + float(i)), -14.0 * life - 3.0 * float(i)), r,
					Color(0.9, 0.9, 0.92, 0.7 * (1.0 - life)))
		"beam":
			var top := n + up + Vector2(0, -6)
			var side := 1.0 if f % 2 == 0 else -1.0
			draw_colored_polygon(PackedVector2Array([top, top + Vector2(side * 60, -14), top + Vector2(side * 60, 6)]),
				Color(1.0, 0.95, 0.6, 0.35))
		_:
			pass  # a layer with no art and no placeholder draws nothing


func _draw_scaffold() -> void:
	var k := _design_scale()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(k, k))
	_scaffold_design(k)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _scaffold_design(k: float) -> void:
	var c := _scaled(_corners(), 1.0 / k)
	var up := Vector2(0, -40.0 - 20.0 * Home.fraction())
	var wood := Color(0.55, 0.4, 0.22)
	for p in c:
		draw_line(p, p + up, wood, 2.0)
	for i in 4:
		draw_line(c[i] + up, c[(i + 1) % 4] + up, wood, 2.0)
		draw_line(c[i], c[(i + 1) % 4], wood.darkened(0.2), 1.0)
	draw_line(c[2] + up * 0.5, c[1] + up * 0.5, wood, 1.0)
	draw_line(c[2] + up * 0.5, c[3] + up * 0.5, wood, 1.0)


# ------------------------------------------------------------------ the working tiles on the walls

## The bottom edge, in this node's coordinates, of a footprint cell on a wall: [left point, right point].
## `face_x` true = the south-east wall (cell row `i` = its dy), false = the south-west wall (cell column `i` = its dx).
func _wall_edge(face_x: bool, i: int) -> PackedVector2Array:
	var c := _corners()  # N, E, S, W
	var span := float(Tuning.HOME_PLOT_D if face_x else Tuning.HOME_PLOT_W)
	if face_x:
		return PackedVector2Array([c[1].lerp(c[2], float(i) / span), c[1].lerp(c[2], float(i + 1) / span)])
	return PackedVector2Array([c[3].lerp(c[2], float(i) / span), c[3].lerp(c[2], float(i + 1) / span)])


## The door's bottom edge on the south-east wall (from Home.layout()).
func _door_edge() -> PackedVector2Array:
	return _wall_edge(true, int(Home.layout()["door"][1]))


## The counter window's bottom edge on the south-west wall.
func _counter_edge() -> PackedVector2Array:
	return _wall_edge(false, int(Home.layout()["counter"][0]))


## True if a point (island-local) is on the shop window and its awning. Not while building.
func shop_hit_test(local_pos: Vector2) -> bool:
	if Home.building != "":
		return false
	var ce := _counter_edge()
	var k := _design_scale()
	var r := Rect2(Vector2(minf(ce[0].x, ce[1].x) - 4.0 * k, minf(ce[0].y, ce[1].y) - 20.0 * k),
		Vector2(absf(ce[1].x - ce[0].x) + 6.0 * k, 24.0 * k))
	return r.has_point(local_pos - position)


## Hover highlight (the mouse is over the building: clicking opens the book). A tint, no redraw.
func set_hover(on: bool) -> void:
	modulate = Color(1.2, 1.15, 1.05) if on else Color.WHITE
