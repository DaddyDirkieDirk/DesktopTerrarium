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


func _beat() -> void:
	if not visible:
		return
	# Only an animated layer needs a fast beat; otherwise just notice dusk and dawn now and then.
	var animated := false
	if Settings.motion < 2:
		for l in _layers():
			if l.get("animated", false) and (str(l.get("when", "always")) != "night" or TimeSystem.is_night()):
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
	return "%s|%s" % [night, frames]


func _layers() -> Array:
	return Home.current().get("layers", [{"id": "body"}])


func _shown(l: Dictionary) -> bool:
	match str(l.get("when", "always")):
		"night":
			return TimeSystem.is_night()
		"day":
			return not TimeSystem.is_night()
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


func _placeholder(layer: String, f: int) -> void:
	var c := _corners()
	var n := c[0]
	var e := c[1]
	var s := c[2]
	var w := c[3]
	var tier := _tier()
	var h := minf(24.0 + 12.0 * float(tier), Home.canvas.y - 40.0)
	var up := Vector2(0, -h)
	var col := _stage_color()
	match layer:
		"body":
			if tier == 0:
				# A tent: two canvas faces meeting at a ridge, and a dark doorway.
				var apex := s + Vector2(0, -38)
				var front := s + Vector2(0, 2)
				draw_colored_polygon(PackedVector2Array([s + Vector2(-28, -6), front, apex]), col.darkened(0.15))
				draw_colored_polygon(PackedVector2Array([front, s + Vector2(28, -6), apex]), col)
				draw_colored_polygon(PackedVector2Array([front + Vector2(-7, 0), front + Vector2(7, 0), front + Vector2(0, -16)]),
					Color(0.15, 0.12, 0.1))
				return
			draw_colored_polygon(PackedVector2Array([w, s, s + up, w + up]), col)
			draw_colored_polygon(PackedVector2Array([s, e, e + up, s + up]), col.darkened(0.18))
			draw_colored_polygon(PackedVector2Array([n + up, e + up, s + up, w + up]), col.darkened(0.4))
			draw_colored_polygon(PackedVector2Array([s + Vector2(-6, 0), s + Vector2(6, 0), s + Vector2(6, -14), s + Vector2(-6, -14)]),
				Color(0.2, 0.14, 0.1))
		"windows":
			var lit := Color(1.0, 0.85, 0.4)
			for k in [-1, 1]:
				var b := s + Vector2(float(k) * 28.0 - 3.5, -h * 0.5 - 8.0)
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
	var c := _corners()
	var up := Vector2(0, -40.0 - 20.0 * Home.fraction())
	var wood := Color(0.55, 0.4, 0.22)
	for p in c:
		draw_line(p, p + up, wood, 2.0)
	for i in 4:
		draw_line(c[i] + up, c[(i + 1) % 4] + up, wood, 2.0)
		draw_line(c[i], c[(i + 1) % 4], wood.darkened(0.2), 1.0)
	draw_line(c[2] + up * 0.5, c[1] + up * 0.5, wood, 1.0)
	draw_line(c[2] + up * 0.5, c[3] + up * 0.5, wood, 1.0)
