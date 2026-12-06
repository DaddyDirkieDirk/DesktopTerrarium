class_name Creature
extends Node2D
## A critter that wanders the terrarium, is drawn to certain plants,
## sleeps through the part of the day it doesn't like, and reacts to clicks.

var species: SpeciesData
var terrarium: Terrarium
var cell := Vector2i.ZERO

var _target := Vector2.ZERO
var _wait := randf_range(0.0, 2.0)
var _moving := false
var _facing := 1.0
var _t := randf() * 10.0
var _react_t := 0.0


func react() -> void:
	_react_t = 1.0
	terrarium.spawn_fx("heart", position)


func is_awake() -> bool:
	return _activity() > 0.5


func status() -> String:
	return "Wandering" if is_awake() else "Sleepy"


func _activity() -> float:
	return 1.0 if species.night_active == TimeSystem.is_night() else 0.3


func _process(delta: float) -> void:
	_t += delta
	_react_t = maxf(0.0, _react_t - delta * 1.6)
	var dt := TimeSystem.game_delta
	var act := _activity()

	if _wait > 0.0:
		_moving = false
		_wait -= dt
		if _wait <= 0.0:
			_pick_target()
	else:
		var to := _target - position
		var step := species.speed * act * dt
		if to.length() <= step:
			position = _target
			_moving = false
			_wait = randf_range(1.5, 4.0) / maxf(act, 0.2)
		else:
			position += to.normalized() * step
			_moving = true
			if absf(to.x) > 1.0:
				_facing = signf(to.x)

	cell = terrarium.pos_to_cell(position)
	queue_redraw()


func _pick_target() -> void:
	var tcell := Vector2i(randi_range(0, Terrarium.GRID - 1), randi_range(0, Terrarium.GRID - 1))
	if species.attracted_to != "" and randf() < 0.6:
		var fav := terrarium.entities_of(species.attracted_to)
		if not fav.is_empty():
			var p: Node2D = fav.pick_random()
			tcell = terrarium.clamp_cell(p.cell + Vector2i(randi_range(-1, 1), randi_range(-1, 1)))
	_target = terrarium.cell_to_pos(tcell) + Vector2(randf_range(-10, 10), randf_range(-5, 5))
	_wait = 0.0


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

	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 11.0 - hop * 0.3, Color(0, 0, 0, 0.2))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	match species.shape:
		"beetle":
			_draw_beetle(hop)
		"frog":
			_draw_frog(hop, awake)
		"firefly":
			_draw_firefly(hop, awake)
		_:
			draw_circle(Vector2(0, -8 - hop), 7.0, species.color)

	if not awake:
		var zy := -34.0 - fmod(_t * 6.0, 10.0)
		draw_string(ThemeDB.fallback_font, Vector2(8, zy), "z", HORIZONTAL_ALIGNMENT_LEFT,
			-1, 12, Color(1, 1, 1, 0.7))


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
	var glow := (1.0 - TimeSystem.daylight()) * (1.0 if awake else 0.5) * pulse
	draw_circle(p + Vector2(0, 3), 18.0, Color(species.accent, 0.10 + 0.2 * glow))
	draw_circle(p + Vector2(0, 3), 9.0, Color(species.accent, 0.15 + 0.3 * glow))
	for side in [-1.0, 1.0]:
		var flap := sin(_t * 30.0) * 0.25 if awake else 0.0
		draw_set_transform(p + Vector2(side * 4, -2), side * (0.6 + flap), Vector2(1.0, 0.4))
		draw_circle(Vector2.ZERO, 7.0, Color(1, 1, 1, 0.55))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_circle(p, 3.0, Color(0.25, 0.2, 0.15))
	draw_circle(p + Vector2(0, 4), 3.5, species.color.lerp(Color.WHITE, glow * 0.5))
