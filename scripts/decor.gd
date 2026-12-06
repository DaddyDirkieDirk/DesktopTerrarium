class_name Decor
extends Node2D
## A purely decorative island bit: "rock", "flower" (a patch) or "tuft" (grass).
## Drawn once; never redraws, so it costs nothing while idle.

## Kinds that take up their cell (plants will not spawn there).
const BLOCKING := ["rock", "flower"]

const FLOWER_COLORS: Array[Color] = [
	Color(0.95, 0.55, 0.70), Color(0.98, 0.85, 0.35),
	Color(0.95, 0.95, 0.95), Color(0.55, 0.65, 0.95)]

var kind := "tuft"
var variant := 0
var cell := Vector2i.ZERO


static func is_blocking(k: String) -> bool:
	return BLOCKING.has(k)


## Small fixed offset inside the cell so tufts do not all sit dead-centre.
static func offset_for(k: String, v: int) -> Vector2:
	if k != "tuft":
		return Vector2.ZERO
	return Vector2((v % 5 - 2) * 6.0, ((v / 5) % 3 - 1) * 3.0)


func _draw() -> void:
	match kind:
		"rock":
			_draw_rock()
		"flower":
			_draw_flowers()
		_:
			_draw_tuft()


func _draw_rock() -> void:
	var s := 0.8 + (variant % 5) * 0.1
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2(0, 2), 16.0 * s, Color(0, 0, 0, 0.2))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var body := PackedVector2Array([
		Vector2(-14, 0), Vector2(-10, -12), Vector2(-2, -17), Vector2(8, -13),
		Vector2(15, -3), Vector2(11, 3), Vector2(-8, 4)])
	for i in body.size():
		body[i] *= s
	draw_colored_polygon(body, Color(0.58, 0.58, 0.60))
	draw_colored_polygon(PackedVector2Array([
		Vector2(-10, -12) * s, Vector2(-2, -17) * s, Vector2(8, -13) * s,
		Vector2(0, -6) * s]), Color(0.72, 0.72, 0.74))
	draw_colored_polygon(PackedVector2Array([
		Vector2(15, -3) * s, Vector2(11, 3) * s, Vector2(-8, 4) * s,
		Vector2(2, -4) * s]), Color(0.45, 0.45, 0.48))
	if variant % 2 == 0:
		draw_circle(Vector2(-6, -2) * s, 3.0 * s, Color(0.42, 0.62, 0.35))


func _draw_flowers() -> void:
	var col := FLOWER_COLORS[variant % FLOWER_COLORS.size()]
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 18.0, Color(0, 0, 0, 0.12))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for k in 6:
		var base := Vector2(cos(k * 1.1 + variant) * 15.0, sin(k * 1.1 + variant) * 6.0)
		var h := 9.0 + (k * 7 + variant) % 6
		draw_line(base, base + Vector2(0, -h), Color(0.30, 0.55, 0.28), 1.5)
		var top := base + Vector2(0, -h)
		for p in 5:
			var a := p * TAU / 5.0
			draw_circle(top + Vector2(cos(a), sin(a)) * 2.6, 2.2, col)
		draw_circle(top, 1.6, Color(1.0, 0.9, 0.4))


func _draw_tuft() -> void:
	var o := offset_for("tuft", variant)
	var col := Color(0.30, 0.56, 0.28)
	for k in 5:
		var a := (k - 2) * 0.35
		var h := 10.0 + ((k + variant) % 3) * 3.0
		var tip := o + Vector2(sin(a) * h * 0.8, -cos(a) * h)
		draw_line(o + Vector2((k - 2) * 1.5, 0), tip, col.lightened(0.07 * (k % 3)), 2.0)
