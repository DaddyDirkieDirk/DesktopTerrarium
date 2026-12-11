class_name Fx
extends Node2D
## Short-lived visual reaction: "drops" (watering), "heart" (petting), "sparkle" (discovery/placing), "handoff" (a delivery at the door), "coin" (a sale), "shrug" (nothing to buy), "fish_pop" (a catch).

const LIFETIME := 1.2

var kind := "sparkle"
## Used by "fish_pop": the fish colour, the "+N" label, and which way it hops (1 = right).
var color := Color.WHITE
var text := ""
var dir := 1.0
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
				var p := Vector2((sd - 0.5) * 44.0, -55.0 + 70.0 * k * (0.6 + sd * 0.4)) * Tuning.FIXED_SCALE
				if not Art.draw(self, "effects.drop", 0, p, false, Color(1, 1, 1, fade)):
					draw_circle(p, 2.5, Color(0.4, 0.7, 1.0, fade))
		"coin":
			_draw_coin(k, fade)
		"shrug":
			_draw_shrug(k, fade)
		"handoff":
			_draw_handoff(k, fade)
		"fish_pop":
			_draw_fish_pop(k, fade)
		"dust":
			_draw_dust(k, fade)
		"feather":
			_draw_feather(k, fade)
		"heart":
			var y := (-42.0 - k * 30.0) * Tuning.FIXED_SCALE
			if Art.draw(self, "effects.heart", 0, Vector2(0, y), false, Color(1, 1, 1, fade)):
				return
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
				var p := (Vector2(cos(ang), sin(ang)) * r + Vector2(0, -25)) * Tuning.FIXED_SCALE
				if Art.draw(self, "effects.sparkle", 0, p, false, Color(1, 1, 1, fade)):
					continue
				var sz := 3.5 * fade
				var col := Color(1.0, 0.95, 0.6, fade)
				draw_line(p - Vector2(sz, 0), p + Vector2(sz, 0), col, 1.5)
				draw_line(p - Vector2(0, sz), p + Vector2(0, sz), col, 1.5)


## A fish hops up out of the clouds toward the island, with a "+N" that floats away.
func _draw_fish_pop(k: float, fade: float) -> void:
	var p := Vector2(dir * k * 26.0, -sin(k * PI) * 42.0) * Tuning.FIXED_SCALE
	# The fish faces the way it hops: nose up on the way out, nose down on the way back.
	var tilt := -cos(k * PI) * 0.9 * dir
	var col := Color(color, minf(1.0, fade * 1.6))
	draw_set_transform(p, tilt, Vector2(1.0, 1.0))
	# The art is a fish facing right in white; it is tinted with the catch's colour.
	if not Art.draw(self, "fish.pop", 0, Vector2.ZERO, dir < 0.0, col):
		draw_set_transform(p, tilt, Vector2(dir, 0.55))
		draw_circle(Vector2.ZERO, 8.0, col)
		draw_set_transform(p, tilt, Vector2(dir, 1.0))
		draw_colored_polygon(PackedVector2Array([
			Vector2(-6, 0), Vector2(-14, -5), Vector2(-14, 5)]), col)
		draw_circle(Vector2(4, -1), 1.3, Color(0.1, 0.1, 0.12, col.a))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if text != "":
		var font := ThemeDB.fallback_font
		var at := Vector2(-10, -52 - k * 22.0) * Tuning.FIXED_SCALE
		var fs := maxi(6, roundi(15.0 * Tuning.FIXED_SCALE))
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 2, Color(0, 0, 0, fade * 0.8))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, fade))


## A hand-off at the door: a small "+N" rises and fades, with a puff of dots.
func _draw_handoff(k: float, fade: float) -> void:
	var font := ThemeDB.fallback_font
	var at := Vector2(-6, -6 - k * 16.0)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 2, Color(0, 0, 0, fade * 0.8))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1.0, 0.95, 0.6, fade))
	for i in 4:
		var a := _seeds[i] * TAU
		draw_circle(Vector2(cos(a), sin(a) * 0.5) * (2.0 + k * 8.0) + Vector2(0, -4), 1.0, Color(1.0, 0.95, 0.7, fade * 0.7))


## A sale: a gold coin hops up with the amount ("+4") beside it.
func _draw_coin(k: float, fade: float) -> void:
	var y := -4.0 - sin(minf(k * 1.6, 1.0) * PI) * 8.0 - k * 6.0
	var c := Vector2(-4, y)
	draw_circle(c, 3.6, Color(0.75, 0.55, 0.1, fade))
	draw_circle(c, 2.8, Color(1.0, 0.85, 0.25, fade))
	draw_line(c + Vector2(0, -1.5), c + Vector2(0, 1.5), Color(0.75, 0.55, 0.1, fade), 1.0)
	var font := ThemeDB.fallback_font
	draw_string_outline(font, Vector2(1, y + 3), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 2, Color(0, 0, 0, fade * 0.8))
	draw_string(font, Vector2(1, y + 3), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1.0, 0.95, 0.6, fade))


## Placement: a small puff of dust where something was put down (placeholder: a hook for later art).
func _draw_dust(k: float, fade: float) -> void:
	for i in 6:
		var a := _seeds[i] * TAU
		var r := 3.0 + k * 9.0
		draw_circle(Vector2(cos(a) * r, sin(a) * r * 0.5 - 2.0), 2.5 - k * 1.5, Color(0.8, 0.75, 0.65, fade * 0.7))


## A feather found: a small white feather drifts up and sideways.
func _draw_feather(k: float, fade: float) -> void:
	var c := Vector2(sin(k * 5.0) * 3.0, -k * 10.0)
	draw_line(c + Vector2(-3, 2), c + Vector2(3, -2), Color(1, 1, 1, fade), 2.0)
	draw_line(c + Vector2(-3, 2), c + Vector2(-4, 3), Color(0.8, 0.75, 0.6, fade), 1.0)


## A shrug: a small "?" over the head.
func _draw_shrug(k: float, fade: float) -> void:
	var font := ThemeDB.fallback_font
	var at := Vector2(-2, -k * 6.0)
	draw_string_outline(font, at, "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 2, Color(0, 0, 0, fade * 0.8))
	draw_string(font, at, "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, fade))
