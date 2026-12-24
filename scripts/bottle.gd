class_name Bottle
extends Node2D
## The washed-up bottle on a coast tile (scripts/autoload/bottles.gd owns it). No per-frame work: a slow timer flashes a glint now and then,
## and not at all with motion Off. Art id "props.bottle" (16x16, frames: 0 = plain, 1 = glint, pivot (8, 12)); without art it is drawn here.

const GLINT_EVERY := 4.0
const GLINT_FOR := 0.35
## The click area around the position, a bit bigger than the sprite.
const HIT := Rect2(-9, -13, 18, 18)

var cell := Vector2i.ZERO
var glint := false
var _timer: Timer


func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_flash)
	add_child(_timer)
	_timer.start(GLINT_EVERY)


func _flash() -> void:
	var on := not glint and Settings.motion < Tuning.MOTION_LEVELS.size() - 1
	if on != glint:
		glint = on
		queue_redraw()
	_timer.start(GLINT_FOR if glint else GLINT_EVERY)


func hit_test(p: Vector2) -> bool:  # p in the island's coordinates
	return HIT.has_point(p - position)


func _draw() -> void:
	if Art.draw(self, "props.bottle", 1 if glint else 0):
		return
	draw_rect(Rect2(-5, -4, 8, 5), Color(0.16, 0.30, 0.28))  # outline
	draw_rect(Rect2(-4, -3, 6, 3), Color(0.45, 0.72, 0.62))  # glass
	draw_rect(Rect2(-3, -2, 3, 1), Color(0.95, 0.90, 0.72))  # the paper inside
	draw_rect(Rect2(3, -3, 2, 3), Color(0.45, 0.72, 0.62))  # neck
	draw_rect(Rect2(5, -3, 1, 3), Color(0.55, 0.38, 0.22))  # cork
	if glint:
		draw_rect(Rect2(-3, -7, 1, 3), Color.WHITE)
		draw_rect(Rect2(-4, -6, 3, 1), Color.WHITE)
