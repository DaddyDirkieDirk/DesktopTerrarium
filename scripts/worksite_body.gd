class_name WorksiteBody
extends Node2D
## The upright body of a worksite object (the beehive box, the mushroom log): its own node so it sorts with the characters
## walking around it. It redraws only when the worksite calls `refresh()` (the state changed), never per frame. An animated
## overlay (the bees) is a child: WorksiteOverlay.
## - Beehive: frame 0 of the def's `art.body` sheet is the normal look, frame 1 shows that it is ready (honey to collect).
## - Mushroom log (behaviour 'mushrooms'): `art.body` is a list of sheets, one per orientation (no art is rotated in code), and
##   `art.stages` is a sheet with one frame per growth stage, drawn on every log tile. The wind shader is not used.
## The node stands at the middle of the footprint.

var ws: Worksite
var _key := ""
var _overlay: WorksiteOverlay


func _ready() -> void:
	var art: Dictionary = ws.def.get("art", {})
	if str(art.get("overlay", "")) != "" or ws.def.has("overlay") or ws.def.get("states", {}).get("cooking", {}).has("overlay"):
		_overlay = WorksiteOverlay.new()
		_overlay.ws = ws
		add_child(_overlay)
	refresh()


## What the picture depends on: the ready flag (hive), or every tile's growth stage (log).
func _look_key() -> String:
	if ws.behaviour() == "mushrooms":
		var k := ""
		for c in ws.crops:
			k += "%d," % int(float(c["g"]))
		return k
	if ws.behaviour() == "coop":
		return "%d,%d" % [ws.coop_look(), ws.egg_level()]
	return "1" if ws.is_ready() else "0"


func refresh() -> void:
	if _overlay != null:
		_overlay.refresh_state()  # the campfire's flames follow its state
	var k := _look_key()
	if k != _key:
		_key = k
		queue_redraw()


func _draw() -> void:
	if ws.behaviour() == "mushrooms":
		_draw_log()
		return
	if ws.behaviour() == "campfire":
		_draw_fire_base()
		return
	if ws.behaviour() == "coop":
		_draw_coop()
		return
	var id := str(ws.def.get("art", {}).get("body", ""))
	if id != "" and Art.sheet(id) != null:
		Art.draw(self, id, 1 if _key == "1" else 0)
		return
	# Placeholder box: wood, a roof, an entrance slit, honey when ready.
	var k := Tuning.TILE_SCALE
	draw_rect(Rect2(Vector2(-5, -12) * 1.0, Vector2(10, 8)), Color(0.72, 0.52, 0.30))
	draw_rect(Rect2(Vector2(-6, -15), Vector2(12, 3)), Color(0.80, 0.30, 0.22))
	draw_rect(Rect2(Vector2(-1, -6), Vector2(2, 1)), Color(0.18, 0.13, 0.10))
	if _key == "1":
		draw_rect(Rect2(Vector2(-4, -12), Vector2(1, 4)), Color(1.0, 0.78, 0.15))
		draw_circle(Vector2(0, -16), 3.0 * k, Color(1.0, 0.9, 0.4, 0.4))


## The coop: frame 0 NIGHT (door closed), 1 DAY_EMPTY, 2 DAY_EGGS_READY of the `art.body` sheet, then the optional egg overlay
## (`art.eggs`: one frame per level, drawn at `egg_offset`) while eggs wait. Without art a small hut is drawn in code.
func _draw_coop() -> void:
	var look := ws.coop_look()
	var level := ws.egg_level()
	var art: Dictionary = ws.def.get("art", {})
	var body_id := str(art.get("body", ""))
	if body_id != "" and Art.sheet(body_id) != null:
		Art.draw(self, body_id, look)
	else:
		_placeholder_coop(look)
	if look != Worksite.CoopLook.NIGHT and level > 0:
		var off: Array = ws.def.get("egg_offset", [0, 10])
		var at := Vector2(float(off[0]), float(off[1]))
		var eggs_id := str(art.get("eggs", ""))
		if eggs_id != "" and Art.sheet(eggs_id) != null:
			Art.draw(self, eggs_id, level - 1, at)
		else:
			for i in level * 2:
				draw_rect(Rect2(at + Vector2(-5 + (i % 4) * 3, -3 - (i / 4) * 2), Vector2(2, 2)), Color(0.98, 0.95, 0.85))


func _placeholder_coop(look: int) -> void:
	draw_rect(Rect2(Vector2(-13, -12), Vector2(26, 15)), Color(0, 0, 0, 0.18))  # shadow on the ground
	draw_rect(Rect2(Vector2(-11, -18), Vector2(22, 14)), Color(0.76, 0.55, 0.32) if look != Worksite.CoopLook.NIGHT else Color(0.58, 0.42, 0.28))
	draw_colored_polygon(PackedVector2Array([Vector2(-14, -18), Vector2(0, -28), Vector2(14, -18)]), Color(0.72, 0.28, 0.22))
	if look == Worksite.CoopLook.NIGHT:
		draw_rect(Rect2(Vector2(-3, -14), Vector2(6, 10)), Color(0.40, 0.28, 0.17))  # the door, closed
		draw_line(Vector2(-3, -9), Vector2(3, -9), Color(0.3, 0.2, 0.12), 1.0)
	else:
		draw_rect(Rect2(Vector2(-3, -14), Vector2(6, 10)), Color(0.14, 0.1, 0.08))  # the door, open
		draw_line(Vector2(-3, -4), Vector2(-5, -1), Color(0.5, 0.35, 0.2), 1.0)  # a little ramp


## The campfire's base (a ring of stones, logs and embers): the same in both states; the flames are the overlay.
func _draw_fire_base() -> void:
	var id := str(ws.def.get("art", {}).get("body", ""))
	if id != "" and Art.sheet(id) != null:
		Art.draw(self, id, 0)
		return
	draw_rect(Rect2(Vector2(-6, -5), Vector2(12, 3)), Color(0, 0, 0, 0.2))
	for dx in [-5, -2, 1, 4]:
		draw_rect(Rect2(Vector2(dx, -5), Vector2(2, 2)), Color(0.55, 0.55, 0.58))
	draw_line(Vector2(-4, -3), Vector2(4, -5), Color(0.40, 0.27, 0.15), 2.0)
	draw_line(Vector2(-4, -5), Vector2(4, -3), Color(0.46, 0.31, 0.17), 2.0)
	draw_rect(Rect2(Vector2(-2, -5), Vector2(4, 1)), Color(0.85, 0.25, 0.1))


## The log along its footprint, then the mushrooms of each tile at that tile's stage.
func _draw_log() -> void:
	var bodies: Array = ws.def.get("art", {}).get("body", [])
	var body_id := str(bodies[ws.orientation]) if ws.orientation < bodies.size() else ""
	var along := (IslandMap.cell_to_pos(ws.cells[ws.cells.size() - 1]) - IslandMap.cell_to_pos(ws.cells[0])).normalized()
	if body_id != "" and Art.sheet(body_id) != null:
		Art.draw(self, body_id, 0)
	else:
		var a := along * 13.0 + Vector2(0, -3)
		var b := -along * 13.0 + Vector2(0, -3)
		draw_line(a + Vector2(0, 3), b + Vector2(0, 3), Color(0, 0, 0, 0.22), 6.0)
		draw_line(a, b, Color(0.45, 0.30, 0.17), 6.0)
		draw_line(a + Vector2(0, -1), b + Vector2(0, -1), Color(0.58, 0.40, 0.24), 2.0)
		draw_circle(a, 3.0, Color(0.72, 0.55, 0.36))
	var stages_id := str(ws.def.get("art", {}).get("stages", ""))
	var have_art := stages_id != "" and Art.sheet(stages_id) != null
	for i in ws.cells.size():
		var at := IslandMap.cell_to_pos(ws.cells[i]) - ws.center()
		var stage := int(float(ws.crops[i]["g"]))
		if have_art:
			Art.draw(self, stages_id, stage, at)
		else:
			_placeholder_mushrooms(at + Vector2(0, -4), stage, ws.crops.size() > 0 and ws._mush_grown(ws.crops[i]))


func _placeholder_mushrooms(at: Vector2, stage: int, grown: bool) -> void:
	var cap := Color(0.92, 0.62, 0.35) if grown else Color(0.85, 0.80, 0.70)
	match stage:
		0:
			for dx in [-3, 0, 3]:
				draw_rect(Rect2(at + Vector2(dx, 0), Vector2(1, 1)), Color(0.9, 0.9, 0.85))
		1:
			for dx in [-3, 0, 3]:
				draw_rect(Rect2(at + Vector2(dx, -2), Vector2(1, 2)), Color(0.9, 0.9, 0.85))
		2:
			for dx in [-3, 0, 3]:
				draw_rect(Rect2(at + Vector2(dx, -2), Vector2(1, 2)), Color(0.9, 0.9, 0.85))
				draw_rect(Rect2(at + Vector2(dx - 1, -3), Vector2(3, 1)), cap)
		_:
			for dx in [-4, 0, 4]:
				draw_rect(Rect2(at + Vector2(dx, -3), Vector2(1, 3)), Color(0.93, 0.92, 0.85))
				draw_rect(Rect2(at + Vector2(dx - 2, -5), Vector2(5, 2)), cap)
				draw_rect(Rect2(at + Vector2(dx - 1, -6), Vector2(3, 1)), cap.lightened(0.15))
