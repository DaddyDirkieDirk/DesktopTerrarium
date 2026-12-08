extends Node
## Desktop-pet mode: a borderless, transparent, always-on-top window that is only
## clickable over the island and the control dock. Clicks anywhere else go to
## the programs behind it. F9 toggles back to a normal window (handy for development). The island can
## be dragged with the right or middle mouse button (or Alt + left) to move the window.
##
## Idle cost: the click-through shape is only rebuilt when the dock or journal
## changes (checked a few times a second), and the per-frame callback only runs
## while the window is being dragged.

var terrarium: Terrarium
var hud: Node
var background: CanvasItem

var desktop := true

var _last_poly := PackedVector2Array()
var _last_inputs := []
var _dragging := false
var _drag_mouse := Vector2i.ZERO
var _drag_win := Vector2i.ZERO
var _drag_button := MOUSE_BUTTON_LEFT


func setup(t: Terrarium, h: Node, bg: CanvasItem) -> void:
	terrarium = t
	hud = h
	background = bg
	h.move_pressed.connect(func() -> void: _start_drag(MOUSE_BUTTON_LEFT))
	h.quit_pressed.connect(quit_game)
	set_process(false)
	Settings.changed.connect(apply_window_scale)
	apply_window_scale()
	var timer := Timer.new()
	timer.wait_time = 0.2
	timer.autostart = true
	timer.timeout.connect(_update_passthrough)
	add_child(timer)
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
	_last_inputs = []
	if not on:
		DisplayServer.window_set_mouse_passthrough(PackedVector2Array())


## Sizes the window to a whole multiple of the base size (so pixel art is never resampled
## unevenly) and keeps it on screen. The click-through shape is rebuilt for the new size.
func apply_window_scale() -> void:
	var w := get_window()
	var want := Vector2i(Tuning.WINDOW_SIZE) * Settings.effective_scale()
	if w.size == want:
		return
	w.size = want
	var area := DisplayServer.screen_get_usable_rect(w.current_screen)
	w.position = Vector2i(
		clampi(w.position.x, area.position.x, maxi(area.position.x, area.end.x - want.x)),
		clampi(w.position.y, area.position.y, maxi(area.position.y, area.end.y - want.y)))
	_last_inputs = []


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


func _start_drag(button := MOUSE_BUTTON_LEFT) -> void:
	_drag_button = button
	_dragging = true
	_drag_mouse = DisplayServer.mouse_get_position()
	_drag_win = get_window().position
	set_process(true)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_F9:
		apply(not desktop)
		_update_passthrough()


## Only runs while dragging the window.
func _process(_delta: float) -> void:
	if Input.is_mouse_button_pressed(_drag_button):
		get_window().position = _drag_win + (DisplayServer.mouse_get_position() - _drag_mouse)
	else:
		_dragging = false
		set_process(false)


func _update_passthrough() -> void:
	if not desktop:
		return
	var journal_open: bool = hud.is_modal_open()
	var dock: Rect2 = hud.dock_rect()
	var inputs := [journal_open, dock, terrarium.layout_version]
	if inputs == _last_inputs:
		return
	_last_inputs = inputs
	var poly := PackedVector2Array()  # empty = the whole window is clickable
	if not journal_open:
		poly = _interactive_polygon(dock)
	if poly != _last_poly:
		_last_poly = poly
		DisplayServer.window_set_mouse_passthrough(poly)


## One polygon: the island's outline (everything visible: land, cliffs, rock, fishing gear)
## merged with the dock rectangle. The dock overlaps the rock tip so the two form one shape;
## the empty corners beside the island stay click-through.
func _interactive_polygon(dock: Rect2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in terrarium.mask_polygon():
		pts.append(terrarium.to_global(p))
	if dock.size.x > 0.0:
		var dock_poly := PackedVector2Array([
			dock.position, Vector2(dock.end.x, dock.position.y), dock.end, Vector2(dock.position.x, dock.end.y)])
		var merged := Geometry2D.merge_polygons(pts, dock_poly)
		var best := PackedVector2Array()
		var best_area := 0.0
		for poly in merged:
			var area := absf(_area(poly))
			if area > best_area:
				best_area = area
				best = poly
		if best.is_empty() or merged.size() != 1:
			push_warning("Dock does not overlap the island's rock tip; the whole window stays clickable.")
			return PackedVector2Array()
		pts = best

	# Window pixels differ from canvas units if the window was scaled.
	var win := get_window()
	var scale := Vector2(win.size) / Vector2(win.content_scale_size)
	for i in pts.size():
		pts[i] *= scale
	return pts


func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


## Drag the island itself to move the window: hold the right or middle mouse button on it, or hold Alt
## and drag with the left one. (A plain left press is for the tools, plants and characters.) Over the
## dock and the panels the buttons keep working as they are.
func _input(event: InputEvent) -> void:
	if not desktop or _dragging:
		return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	var grab := mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE \
		or (mb.button_index == MOUSE_BUTTON_LEFT and mb.alt_pressed)
	if grab and not hud.is_over_ui(mb.position):
		_start_drag(mb.button_index)
