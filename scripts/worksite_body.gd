class_name WorksiteBody
extends Node2D
## The upright body of a worksite object (the beehive box): its own node so it sorts with the characters walking around
## it. Frame 0 of the def's `art.body` sheet is the normal look, frame 1 shows that it is ready (honey to collect). It
## redraws only when the worksite calls `refresh()` (the state changed), never per frame. An animated overlay (the bees)
## is a child: WorksiteOverlay.

var ws: Worksite
var _key := -1


func _ready() -> void:
	var art: Dictionary = ws.def.get("art", {})
	if str(art.get("overlay", "")) != "" or ws.def.has("overlay"):
		var ov := WorksiteOverlay.new()
		ov.ws = ws
		add_child(ov)
	refresh()


func refresh() -> void:
	var k := 1 if ws.is_ready() else 0
	if k != _key:
		_key = k
		queue_redraw()


func _draw() -> void:
	var id := str(ws.def.get("art", {}).get("body", ""))
	if id != "" and Art.sheet(id) != null:
		Art.draw(self, id, maxi(0, _key))
		return
	# Placeholder box: wood, a roof, an entrance slit, honey when ready.
	var k := Tuning.TILE_SCALE
	draw_rect(Rect2(Vector2(-5, -12) * 1.0, Vector2(10, 8)), Color(0.72, 0.52, 0.30))
	draw_rect(Rect2(Vector2(-6, -15), Vector2(12, 3)), Color(0.80, 0.30, 0.22))
	draw_rect(Rect2(Vector2(-1, -6), Vector2(2, 1)), Color(0.18, 0.13, 0.10))
	if _key == 1:
		draw_rect(Rect2(Vector2(-4, -12), Vector2(1, 4)), Color(1.0, 0.78, 0.15))
		draw_circle(Vector2(0, -16), 3.0 * k, Color(1.0, 0.9, 0.4, 0.4))
