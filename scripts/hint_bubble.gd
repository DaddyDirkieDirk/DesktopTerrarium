class_name HintBubble
extends Node2D
## One onboarding hint's speech bubble: a small panel with an optional icon and a few words, drawn once (no _process, no redraw). It is a
## CHILD of the character it belongs to, so it follows them for free and disappears with them.

var _text := ""
var _frame := -1
var _size := Vector2.ZERO


func setup(text: String, icon_frame: int) -> void:
	_text = text
	_frame = icon_frame
	z_index = 40
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var font := ThemeDB.fallback_font
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	_size = Vector2(tw + 8.0 + (18.0 if icon_frame >= 0 else 0.0), 16.0)
	position = Vector2(0, -42)
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2(-_size.x * 0.5, -_size.y), _size)
	draw_rect(r.grow(1.0), Color(0.24, 0.17, 0.1))
	draw_rect(r, Color(0.98, 0.93, 0.8))
	draw_colored_polygon(PackedVector2Array([Vector2(-3, 0), Vector2(3, 0), Vector2(0, 4)]), Color(0.98, 0.93, 0.8))
	var x := r.position.x + 4.0
	if _frame >= 0:
		var tex := load(Bubbles.ATLAS) as Texture2D
		if tex != null:
			draw_texture_rect_region(tex, Rect2(Vector2(x - 1.0, r.position.y), Vector2(16, 16)), Rect2(float(_frame) * 16.0, 0.0, 16.0, 16.0))
		x += 18.0
	draw_string(ThemeDB.fallback_font, Vector2(x, r.position.y + 12.0), _text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.24, 0.17, 0.1))
