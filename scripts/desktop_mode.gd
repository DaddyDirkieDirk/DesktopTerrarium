extends Node
## Desktop-pet mode: a borderless, transparent, always-on-top window that is only
## clickable over the glass box and the control dock. Clicks anywhere else go to
## the programs behind it. F9 toggles back to a normal window (handy for development).

var terrarium: Terrarium
var hud: Node
var background: CanvasItem

var desktop := true

var _last_poly := PackedVector2Array()
var _dragging := false
var _drag_mouse := Vector2i.ZERO
var _drag_win := Vector2i.ZERO


func setup(t: Terrarium, h: Node, bg: CanvasItem) -> void:
	terrarium = t
	hud = h
	background = bg
	h.move_pressed.connect(_start_drag)
	h.quit_pressed.connect(quit_game)
	apply(true)


func apply(on: bool) -> void:
	desktop = on
	var w := get_window()
	w.transparent = on
	w.borderless = on
	w.always_on_top = on
	get_viewport().transparent_bg = on
	background.visible = not on
	_last_poly = PackedVector2Array()
	if not on:
		DisplayServer.window_set_mouse_passthrough(PackedVector2Array())


func quit_game() -> void:
	SaveSystem.save_game()
	get_tree().quit()


## Moves the window to the position stored in a save file, kept on screen.
## Without a saved position, the window starts in the bottom-right corner.
func place_window(saved: Variant) -> void:
	var w := get_window()
	var area := DisplayServer.screen_get_usable_rect(w.current_screen)
	var pos := area.end - w.size - Vector2i(20, 20)
	if saved is Array and saved.size() == 2:
		pos = Vector2i(int(saved[0]), int(saved[1]))
	pos.x = clampi(pos.x, area.position.x - w.size.x + 120, area.end.x - 120)
	pos.y = clampi(pos.y, area.position.y, area.end.y - 120)
	w.position = pos


func _start_drag() -> void:
	_dragging = true
	_drag_mouse = DisplayServer.mouse_get_position()
	_drag_win = get_window().position


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_F9:
		apply(not desktop)


func _process(_delta: float) -> void:
	if _dragging:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			get_window().position = _drag_win + (DisplayServer.mouse_get_position() - _drag_mouse)
		else:
			_dragging = false
	if desktop:
		_update_passthrough()


func _update_passthrough() -> void:
	var poly := PackedVector2Array()  # empty = the whole window is clickable
	if not hud.is_journal_open():
		poly = _interactive_polygon()
	if poly != _last_poly:
		_last_poly = poly
		DisplayServer.window_set_mouse_passthrough(poly)


## One polygon: the silhouette of the glass box merged with the dock rectangle,
## following the sloped underside of the base so the V-shaped gap stays click-through.
func _interactive_polygon() -> PackedVector2Array:
	var t := terrarium
	var up := Vector2(0, -Terrarium.WALL_H)
	var tray := Vector2(0, 16)
	var origin := t.global_position
	var top_c := origin + t.corner(-0.5, -0.5)
	var right_c := origin + t.corner(Terrarium.GRID - 0.5, -0.5)
	var left_c := origin + t.corner(-0.5, Terrarium.GRID - 0.5)
	var bottom_c := origin + t.corner(Terrarium.GRID - 0.5, Terrarium.GRID - 0.5)
	var rb := right_c + tray
	var bb := bottom_c + tray
	var lb := left_c + tray
	var dock: Rect2 = hud.dock_rect()

	# The dock must overlap the tip of the base so both shapes form one polygon.
	var x_r := _edge_x(rb, bb, dock.position.y)
	var x_l := _edge_x(lb, bb, dock.position.y)
	var joined := dock.size.x > 0.0 and dock.position.y >= rb.y and dock.position.y <= bb.y \
			and x_r <= dock.end.x and x_l >= dock.position.x
	if not joined:
		push_warning("Dock does not overlap the terrarium base; the whole window stays clickable.")
		return PackedVector2Array()

	var pts := PackedVector2Array([
		top_c + up, right_c + up, rb,
		Vector2(x_r, dock.position.y),
		Vector2(dock.end.x, dock.position.y),
		dock.end,
		Vector2(dock.position.x, dock.end.y),
		Vector2(dock.position.x, dock.position.y),
		Vector2(x_l, dock.position.y),
		lb, left_c + up])

	# Window pixels differ from canvas units if the window was scaled.
	var win := get_window()
	var scale := Vector2(win.size) / Vector2(win.content_scale_size)
	for i in pts.size():
		pts[i] *= scale
	return pts


## X where the line a->b is at height y.
func _edge_x(a: Vector2, b: Vector2, y: float) -> float:
	if is_equal_approx(a.y, b.y):
		return a.x
	return lerpf(a.x, b.x, (y - a.y) / (b.y - a.y))
