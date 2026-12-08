class_name Creature
extends Node2D
## A critter that wanders the terrarium, is drawn to certain plants,
## sleeps through the part of the day it doesn't like, and reacts to clicks.

var species: SpeciesData
var terrarium: Terrarium
var cell := Vector2i.ZERO

var _target := Vector2.ZERO
## Waypoints still to walk (the first is the current target).
var _path := PackedVector2Array()
var _moving := false
var _facing := 1.0
var _t := randf() * 10.0
var _react_t := 0.0
var _timer: Timer
## Fireflies keep a gentle glow animation going; everything else is still while waiting.
var _ambient := false
## Draw no ground shadow (set by tools/make_placeholders.gd while rendering the sprite sheets).
var bare := false


func _ready() -> void:
	_ambient = species.shape == "firefly"
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_wait_done)
	add_child(_timer)
	set_process(_ambient)
	_begin_wait(randf_range(0.2, 2.0))


func react() -> void:
	_react_t = 1.0
	set_process(true)
	terrarium.spawn_fx("heart", position)


## Awake state forced while rendering sprite sheets (see `bare`).
var bare_awake := true


func is_awake() -> bool:
	if bare:
		return bare_awake
	return _activity() > 0.5


func status() -> String:
	return "Wandering" if is_awake() else "Sleepy"


func _activity() -> float:
	return 1.0 if species.night_active == TimeSystem.is_night() else 0.3


## Standing still costs nothing: a timer, not a per-frame countdown.
func _begin_wait(game_seconds: float) -> void:
	_moving = false
	_timer.start(maxf(0.05, game_seconds / TimeSystem.speed()))
	queue_redraw()


func _on_wait_done() -> void:
	_pick_target()
	if _path.is_empty():
		_begin_wait(randf_range(Tuning.CREATURE_WAIT_MIN, Tuning.CREATURE_WAIT_MAX))
		return
	_target = _path[0]
	_moving = true
	set_process(true)


var _touch_cell := Vector2i(-99, -99)
var _touch_pos := Vector2.ZERO


## The foliage bends as it passes: on entering a tile, or after a short walk. Faster
## critters push a little harder.
func _touch_grass(dir: Vector2) -> void:
	if cell != _touch_cell or position.distance_to(_touch_pos) >= Tuning.PUSH_STEP_DISTANCE:
		_touch_cell = cell
		_touch_pos = position
		var weight := Tuning.CREATURE_PUSH * clampf(species.speed / Tuning.PUSH_SPEED_REF, 0.5, 1.5)
		Wind.touch(position, dir.normalized(), weight)


func _process(delta: float) -> void:
	_t += delta
	_react_t = maxf(0.0, _react_t - delta * 1.6)
	var act := _activity()

	if _moving:
		var to := _target - position
		var step := species.speed * act * TimeSystem.game_delta
		if to.length() <= step:
			position = _target
			cell = terrarium.pos_to_cell(position)
			_touch_grass(to)
			_path.remove_at(0)
			if _path.is_empty():
				_begin_wait(randf_range(Tuning.CREATURE_WAIT_MIN, Tuning.CREATURE_WAIT_MAX) / maxf(act, 0.2))
			else:
				_target = _path[0]
		else:
			position += to.normalized() * step
			cell = terrarium.pos_to_cell(position)
			_touch_grass(to)
			if absf(to.x) > 1.0:
				_facing = signf(to.x)

	queue_redraw()
	if not _moving and _react_t <= 0.0 and not _ambient:
		set_process(false)


## Chooses a destination on the island and the route to it (around cliffs and obstacles).
func _pick_target() -> void:
	var walk := terrarium.map.walkable_cells()
	_path = PackedVector2Array()
	if walk.is_empty():
		return
	var tcell: Vector2i = walk[randi_range(0, walk.size() - 1)]
	if species.attracted_to != "" and randf() < 0.6:
		var fav := terrarium.entities_of(species.attracted_to)
		if not fav.is_empty():
			var p: Node2D = fav.pick_random()
			tcell = terrarium.map.nearest_walkable(p.cell + Vector2i(randi_range(-1, 1), randi_range(-1, 1)))
	if tcell == IslandMap.NO_CELL:
		return
	var dest := terrarium.map.anchor(tcell) + Vector2(randf_range(-10, 10), randf_range(-5, 5)) * Tuning.TILE_SIZE / 32.0
	if not terrarium.map.walkable_at(dest):
		dest = terrarium.map.anchor(tcell)
	_path = terrarium.find_path(position, dest)


func _draw() -> void:
	var awake := is_awake()
	var hop := 0.0
	if _moving:
		match species.shape:
			"frog":
				hop = absf(sin(_t * 7.0)) * 8.0
			"beetle":
				hop = absf(sin(_t * 14.0)) * 1.2
	hop += sin(_react_t * PI) * 14.0

	# The ground shadow is always drawn in code (it must stay on the ground while the creature
	# hops), so the art should not include one. `bare` is only set by the placeholder generator.
	if not bare:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2.ZERO, 11.0 - hop * 0.3, Color(0, 0, 0, 0.2))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if not _draw_art(hop, awake):
		match species.shape:
			"beetle":
				_draw_beetle(hop)
			"frog":
				_draw_frog(hop, awake)
			"firefly":
				_draw_firefly(hop, awake)
			_:
				draw_circle(Vector2(0, -8 - hop), 7.0, species.color)

	if not awake and not bare:
		var zy := -34.0 - fmod(_t * 6.0, 10.0)
		draw_string(ThemeDB.fallback_font, Vector2(8, zy), "z", HORIZONTAL_ALIGNMENT_LEFT,
			-1, 12, Color(1, 1, 1, 0.7))


## Frames of the "creatures.<species id>" sheet: 0 resting, 1 and 2 moving (alternate), 3 asleep.
## Hopping and bobbing stay in code; the firefly's night glow too. False if there is no art.
func _draw_art(hop: float, awake: bool) -> bool:
	var id := "creatures." + species.id
	if Art.sheet(id) == null:
		return false
	var at := Vector2(0, -hop)
	if species.shape == "firefly":
		at.y += sin(_t * 3.0) * 4.0
		var pulse := 0.6 + 0.4 * sin(_t * 4.0)
		var glow := (1.0 - TimeSystem.daylight()) * (1.0 if awake else 0.5) * pulse
		draw_circle(Vector2(0, -31) + at, 18.0, Color(species.accent, 0.10 + 0.2 * glow))
		draw_circle(Vector2(0, -31) + at, 9.0, Color(species.accent, 0.15 + 0.3 * glow))
	var frame := 3 if not awake else (1 + int(_t * 8.0) % 2 if _moving else 0)
	return Art.draw(self, id, frame, at, _facing < 0.0)


func _draw_beetle(hop: float) -> void:
	var col := species.color
	var base := Vector2(0, -6.0 - hop)
	draw_set_transform(base, 0.0, Vector2(_facing * 1.3, 0.85))
	draw_circle(Vector2.ZERO, 8.0, col)
	draw_set_transform(base, 0.0, Vector2(_facing, 1.0))
	draw_circle(Vector2(10, -1), 3.5, col.darkened(0.3))
	draw_line(Vector2(-6, -1), Vector2(8, -1), col.darkened(0.4), 1.2)
	draw_circle(Vector2(-2, -4), 2.2, species.accent)
	for k in 3:
		var x := -4.0 + k * 4.0
		var wig := sin(_t * 14.0 + k) * 2.0 if _moving else 0.0
		draw_line(Vector2(x, 3), Vector2(x - 1.0 + wig, 8), col.darkened(0.5), 1.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_frog(hop: float, awake: bool) -> void:
	var col := species.color
	var base := Vector2(0, -8.0 - hop)
	draw_set_transform(base, 0.0, Vector2(_facing * 1.2, 0.9))
	draw_circle(Vector2.ZERO, 9.0, col)
	draw_circle(Vector2(0, 3), 5.5, species.accent)
	draw_set_transform(base, 0.0, Vector2(_facing, 1.0))
	draw_circle(Vector2(9, -2), 6.0, col)
	if awake:
		for ex in [7.0, 12.0]:
			draw_circle(Vector2(ex, -8), 3.0, Color.WHITE)
			draw_circle(Vector2(ex + 0.8, -8), 1.4, Color.BLACK)
	else:
		for ex in [7.0, 12.0]:
			draw_line(Vector2(ex - 2, -7), Vector2(ex + 2, -7), Color.BLACK, 1.5)
	draw_circle(Vector2(-7, 6), 3.5, col.darkened(0.2))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_firefly(hop: float, awake: bool) -> void:
	var p := Vector2(0, -34.0 - hop + sin(_t * 3.0) * 4.0)
	var pulse := 0.6 + 0.4 * sin(_t * 4.0)
	var glow := 0.0 if bare else (1.0 - TimeSystem.daylight()) * (1.0 if awake else 0.5) * pulse
	if not bare:  # (the sprite sheets carry no halo; _draw_art adds it in code)
		draw_circle(p + Vector2(0, 3), 18.0, Color(species.accent, 0.10 + 0.2 * glow))
		draw_circle(p + Vector2(0, 3), 9.0, Color(species.accent, 0.15 + 0.3 * glow))
	for side in [-1.0, 1.0]:
		var flap := sin(_t * 30.0) * 0.25 if awake else 0.0
		draw_set_transform(p + Vector2(side * 4, -2), side * (0.6 + flap), Vector2(1.0, 0.4))
		draw_circle(Vector2.ZERO, 7.0, Color(1, 1, 1, 0.55))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_circle(p, 3.0, Color(0.25, 0.2, 0.15))
	draw_circle(p + Vector2(0, 4), 3.5, species.color.lerp(Color.WHITE, glow * 0.5))
