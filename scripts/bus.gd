class_name Bus
extends Node2D
## The floating bus that brings visitors to the dock. It is always drawn in front of everything on the
## island (z_index), so nothing ever hides it. `position` is the middle of its underside.
##
## It only exists while a visit is going on: invisible and idle otherwise, so it costs nothing at rest.
## While parked it bobs in one-pixel steps a few times a second (and holds still when Motion is Off).

signal arrived
signal departed

var _tween: Tween
var _bob := 0
var _timer: Timer


func _ready() -> void:
	z_index = 100
	z_as_relative = false
	visible = false
	_timer = Timer.new()
	_timer.wait_time = 0.4
	_timer.timeout.connect(_on_bob)
	add_child(_timer)
	Art.reloaded.connect(queue_redraw)


## Slides in from `from` and stops at `to`.
func arrive(from: Vector2, to: Vector2) -> void:
	_stop_tween()
	position = from.round()
	visible = true
	_bob = 0
	queue_redraw()
	_tween = create_tween()
	_tween.tween_method(_set_pos, from, to, Tuning.BUS_TRAVEL).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.finished.connect(func() -> void:
		_timer.start()
		arrived.emit())


## Drives away to `to` and hides.
func depart(to: Vector2) -> void:
	_stop_tween()
	_timer.stop()
	_tween = create_tween()
	_tween.tween_method(_set_pos, position, to, Tuning.BUS_TRAVEL).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_tween.finished.connect(func() -> void:
		visible = false
		departed.emit())


func hide_now() -> void:
	_stop_tween()
	_timer.stop()
	visible = false


func _stop_tween() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null


func _set_pos(p: Vector2) -> void:
	position = p.round()


func _on_bob() -> void:
	if Settings.motion >= 2:
		return
	_bob = (_bob + 1) % 4
	queue_redraw()


## The bus rectangle (island-local) when its underside is at `at`.
static func rect_at(at: Vector2) -> Rect2:
	return Rect2(at + Vector2(-Tuning.BUS_SIZE.x * 0.5, -Tuning.BUS_SIZE.y - 4.0), Tuning.BUS_SIZE + Vector2(0, 8))


func _draw() -> void:
	var lift: float = [0.0, -1.0, -2.0, -1.0][_bob]
	var at := Vector2(0, lift)
	# Optional art: sheet "bus.body", pivot at the middle of the underside.
	if Art.draw(self, "bus.body", 0, at):
		return
	var w := Tuning.BUS_SIZE.x
	var body := Color(0.95, 0.75, 0.2)
	# Little clouds it floats on.
	for dx in [-20.0, -4.0, 14.0, 26.0]:
		draw_circle(at + Vector2(dx, 1), 5.0, Color(1, 1, 1, 0.8))
	draw_rect(Rect2(at + Vector2(-w * 0.5 + 2, -24), Vector2(w - 4, 20)), body)
	draw_rect(Rect2(at + Vector2(-w * 0.5 + 2, -9), Vector2(w - 4, 3)), body.darkened(0.25))
	draw_rect(Rect2(at + Vector2(-w * 0.5 + 6, -21), Vector2(w - 12, 7)), Color(0.55, 0.78, 0.95))
	for i in 4:
		draw_line(at + Vector2(-w * 0.5 + 18 + float(i) * 12.0, -21), at + Vector2(-w * 0.5 + 18 + float(i) * 12.0, -14), body, 1.0)
	draw_rect(Rect2(at + Vector2(w * 0.5 - 5, -17), Vector2(3, 4)), Color(1, 1, 0.8))
	# A small propeller on the roof.
	draw_line(at + Vector2(0, -24), at + Vector2(0, -28), Color(0.4, 0.4, 0.45), 1.0)
	var spin := 7.0 if _bob % 2 == 0 else 3.0
	draw_line(at + Vector2(-spin, -28), at + Vector2(spin, -28), Color(0.4, 0.4, 0.45), 1.0)
