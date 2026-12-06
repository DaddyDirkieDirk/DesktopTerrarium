class_name Fx
extends Node2D
## Short-lived visual reaction: "drops" (watering), "heart" (petting), "sparkle" (discovery/placing).

const LIFETIME := 1.2

var kind := "sparkle"
var _t := 0.0
var _seeds: Array[float] = []


func _ready() -> void:
	z_index = 50
	for i in 10:
		_seeds.append(randf())


func _process(delta: float) -> void:
	_t += delta
	if _t >= LIFETIME:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k := _t / LIFETIME
	var fade := 1.0 - k
	match kind:
		"drops":
			for i in 8:
				var sd := _seeds[i]
				var p := Vector2((sd - 0.5) * 44.0, -55.0 + 70.0 * k * (0.6 + sd * 0.4))
				draw_circle(p, 2.5, Color(0.4, 0.7, 1.0, fade))
		"heart":
			var y := -42.0 - k * 30.0
			var col := Color(1.0, 0.45, 0.55, fade)
			draw_circle(Vector2(-3, y), 3.5, col)
			draw_circle(Vector2(3, y), 3.5, col)
			draw_colored_polygon(PackedVector2Array([
				Vector2(-6.5, y + 1.0), Vector2(6.5, y + 1.0), Vector2(0, y + 9.0)]), col)
		_:
			for i in 10:
				var sd := _seeds[i]
				var ang := sd * TAU
				var r := 10.0 + k * 35.0 * (0.5 + sd)
				var p := Vector2(cos(ang), sin(ang)) * r + Vector2(0, -25)
				var sz := 3.5 * fade
				var col := Color(1.0, 0.95, 0.6, fade)
				draw_line(p - Vector2(sz, 0), p + Vector2(sz, 0), col, 1.5)
				draw_line(p - Vector2(0, sz), p + Vector2(0, sz), col, 1.5)
