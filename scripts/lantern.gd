class_name Lantern
extends Node2D
## A lamp post on one tile. Off by day; a lamplighter lights it at dusk or in the night and it goes out at
## dawn (Terrarium listens for the dawn event: no timers and no per-frame work here).
## Art: sheet "objects.lantern", frame 0 = unlit, frame 1 = lit (1x1 footprint, canvas 16x32, pivot (8,28),
## see ART_GUIDE.md). Without art a code-drawn placeholder is used.

var cell := Vector2i.ZERO
var lit := false:
	set(value):
		if value != lit:
			lit = value
			queue_redraw()
## A lamplighter is on the way (so two of them do not go to the same lantern).
var targeted := false


func _draw() -> void:
	if Art.draw(self, "objects.lantern", 1 if lit else 0):
		return
	var k := Tuning.TILE_SCALE
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 14.0 * k, Color(0, 0, 0, 0.18))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var top := Vector2(0, -34.0 * k)
	draw_line(Vector2.ZERO, top, Color(0.28, 0.24, 0.22), maxf(1.0, 3.0 * k))
	var lamp := Rect2(top + Vector2(-5.0, -8.0) * k, Vector2(10.0, 12.0) * k)
	draw_rect(lamp, Color(1.0, 0.86, 0.45) if lit else Color(0.55, 0.52, 0.45))
	draw_rect(lamp, Color(0.28, 0.24, 0.22), false, 1.0)
	if lit:
		var mid := lamp.get_center()
		draw_circle(mid, 34.0 * k, Color(1.0, 0.85, 0.4, 0.10))
		draw_circle(mid, 18.0 * k, Color(1.0, 0.85, 0.4, 0.16))
