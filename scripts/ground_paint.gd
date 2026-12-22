class_name GroundPaint
extends Node2D
## PAINT MODE (the Groundskeeper's stand): the player picks a ground type in the stand's book page, then clicks or drags over land tiles and each
## tile that can take it changes at the type's price (Terrarium.paint_ground does the rules and the payment). Right click or Esc ends the mode.
## While it is active the whole window takes the mouse and the book is hidden (the terrarium forwards `changed` as `placement_changed`).
## Cost: nothing while inactive; while active it redraws only when the hovered tile changes.

signal changed(active: bool)

var terrarium: Terrarium
var active := false
var ground_id := ""
var _hover := Vector2i(-1000, -1000)
var _down := false
var _stroke := 0  ## tiles painted since the button went down (the game is saved once, when it comes up)


func _ready() -> void:
	visible = false
	z_index = 150
	z_as_relative = false


## The ground types the stand offers: grass (puts a tile back) and every type that has its own art.
func offered() -> Array[String]:
	var out: Array[String] = []
	for id in Content.ground_types:
		if id == "grass" or Content.ground_sheet(str(id)) != "":
			out.append(str(id))
	return out


func start(id: String) -> void:
	if not Content.ground_types.has(id):
		return
	if terrarium.placement.active:
		terrarium.placement.cancel()
	if terrarium.edit != null and terrarium.edit.active():
		terrarium.edit.stop()
	var was := active
	ground_id = id
	active = true
	visible = true
	_down = false
	_hover = terrarium.pos_to_cell(terrarium.get_local_mouse_position())
	queue_redraw()
	_fade_buildings(true)
	if not was:
		changed.emit(true)
	else:
		terrarium.hover_info.emit(info_text())


func stop() -> void:
	if not active:
		return
	_end_stroke()
	active = false
	visible = false
	_fade_buildings(false)
	changed.emit(false)


## While painting, every building and object is drawn see-through so the tiles behind it can be seen and painted (the tile under the cursor
## never depended on buildings; they only hid it). Set once on start and once on stop: nothing runs per frame.
func _fade_buildings(on: bool) -> void:
	var c := Color(1, 1, 1, Tuning.PAINT_FADE_ALPHA) if on else Color.WHITE
	for po in terrarium.placed:
		po.modulate = c
	if terrarium.home_building != null:
		terrarium.home_building.modulate = c


func handle_input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm != null:
		var c := terrarium.pos_to_cell(terrarium.get_local_mouse_position())
		if c != _hover:
			_hover = c
			queue_redraw()
			if _down:
				_paint(c)
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_down = true
				_hover = terrarium.pos_to_cell(terrarium.get_local_mouse_position())
				_paint(_hover)
			else:
				_end_stroke()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			stop()
		return
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		stop()


func _paint(c: Vector2i) -> void:
	if c == IslandMap.NO_CELL or not _down:
		return
	var r := Groundskeeper.order(c, ground_id)
	if bool(r["ok"]):
		_stroke += 1
		queue_redraw()
	elif str(r["reason"]) == "not_enough_money":
		terrarium.toast.emit("Not enough money.")
		_end_stroke()


func _end_stroke() -> void:
	_down = false
	if _stroke > 0:
		SaveSystem.save_game()
	_stroke = 0


func info_text() -> String:
	var e: Dictionary = Content.ground_types.get(ground_id, {})
	var cost := int(e.get("cost", 0))
	return "Painting %s (%s per tile) - click or drag over the ground, the Groundskeeper lays it. Right-click or Esc ends." % [str(e.get("name", ground_id)), "free" if cost <= 0 else str(cost)]


func _draw() -> void:
	if not active or _hover == IslandMap.NO_CELL or not terrarium.map.is_land(_hover):
		return
	var ok := Groundskeeper.can_order(_hover, ground_id)
	var poly := terrarium.map.cell_polygon(_hover)
	if poly.size() < 3:
		return
	var col := Color(0.4, 0.9, 0.4) if ok else Color(0.9, 0.4, 0.35)
	draw_colored_polygon(poly, Color(col.r, col.g, col.b, 0.3))
	var closed := poly.duplicate()
	closed.append(poly[0])
	draw_polyline(closed, Color(col.r, col.g, col.b, 0.95), 1.0)
