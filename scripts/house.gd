class_name House
extends Node2D
## The cat's little home. Purely cosmetic: a cottage drawn in code on the reserved house cell.


func _draw() -> void:
	var wall := Color(0.93, 0.85, 0.7)
	var wall_dark := Color(0.8, 0.7, 0.56)
	var roof := Color(0.7, 0.34, 0.28)
	var roof_dark := Color(0.54, 0.25, 0.22)
	draw_colored_polygon(PackedVector2Array([Vector2(-30, 10), Vector2(0, 24), Vector2(30, 10), Vector2(0, -4)]), Color(0, 0, 0, 0.16))
	# Left wall, right wall (isometric box).
	draw_colored_polygon(PackedVector2Array([Vector2(-24, 6), Vector2(0, 17), Vector2(0, -12), Vector2(-24, -23)]), wall_dark)
	draw_colored_polygon(PackedVector2Array([Vector2(0, 17), Vector2(24, 6), Vector2(24, -23), Vector2(0, -12)]), wall)
	# Door (left wall) and window (right wall).
	draw_colored_polygon(PackedVector2Array([Vector2(-17, 5), Vector2(-8, 9), Vector2(-8, -9), Vector2(-17, -13)]), Color(0.45, 0.3, 0.22))
	draw_circle(Vector2(-10.5, -1), 1.0, Color(0.95, 0.85, 0.4))
	draw_colored_polygon(PackedVector2Array([Vector2(8, 2), Vector2(18, -3), Vector2(18, -13), Vector2(8, -8)]), Color(0.98, 0.88, 0.55))
	draw_line(Vector2(13, -0.5), Vector2(13, -10.5), wall_dark, 1.0)
	draw_line(Vector2(8, -3), Vector2(18, -8), wall_dark, 1.0)
	# Roof: two sloped sides meeting at a ridge.
	var ridge_a := Vector2(-4, -44)
	var ridge_b := Vector2(4, -40)
	draw_colored_polygon(PackedVector2Array([Vector2(-30, -20), Vector2(0, -8), ridge_b, ridge_a]), roof_dark)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -8), Vector2(30, -20), Vector2(4, -40)]), roof)
	# Chimney.
	draw_rect(Rect2(12, -44, 6, 12), Color(0.55, 0.45, 0.42))
