class_name NeedBalloon
extends Node2D
## A round speech balloon (white, like the "!" over the waiting candidate) with the icon of the resource a visitor wants inside it. A small
## red mark on the balloon says what is wrong: a strike for sold out, a bar for closed, dots for back soon, nothing for "no stall yet".
## Pooled by Bubbles; drawn once when set (no _process).

var _icon: Texture2D
var _why := ""


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(icon: Texture2D, why: String) -> void:
	_icon = icon
	_why = why
	queue_redraw()


func _draw() -> void:
	var c := Vector2(0, -10)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-3, 8), c + Vector2(3, 8), Vector2(0, 0)]), Color(0.24, 0.17, 0.1))
	draw_circle(c, 10.5, Color(0.24, 0.17, 0.1))
	draw_colored_polygon(PackedVector2Array([c + Vector2(-2, 8), c + Vector2(2, 8), Vector2(0, -1)]), Color.WHITE)
	draw_circle(c, 9.5, Color.WHITE)
	if _icon != null:
		draw_texture(_icon, c - Vector2(8, 8))
	var red := Color(0.85, 0.2, 0.2)
	match _why:
		"sold_out":
			draw_line(c + Vector2(-7, 7), c + Vector2(7, -7), red, 2.0)
		"closed":
			draw_rect(Rect2(c + Vector2(-8, -1), Vector2(16, 3)), red)
		"back_soon":
			for k in 3:
				draw_circle(c + Vector2(-4 + 4 * k, 5), 1.1, red)
