class_name Trash
extends Node2D
## A bit of litter a visitor left behind on one tile. Walkable, harmless, and capped (Terrarium.trash_cap). A sweeper
## clears it. Art id "props.trash" (16x16, 1 frame, pivot (8, 12)); without art a little crumpled paper is drawn.

var cell := Vector2i.ZERO


func _draw() -> void:
	if Art.draw(self, "props.trash", 0):
		return
	draw_rect(Rect2(Vector2(-2, -3), Vector2(4, 3)), Color(0.93, 0.9, 0.82))
	draw_rect(Rect2(Vector2(-1, -4), Vector2(2, 1)), Color(0.8, 0.76, 0.66))
	draw_rect(Rect2(Vector2(1, -2), Vector2(2, 2)), Color(0.62, 0.7, 0.55))
