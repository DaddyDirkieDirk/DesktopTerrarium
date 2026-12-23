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

## Debug stats of the click-through shape (see toggle_mask_debug): how often it was rebuilt, when, how long it took.
var rebuild_count := 0
var last_rebuild_msec := 0
var last_rebuild_usec := 0
var rect_count := 0  # object canvases merged into the last shape
var _debug_view: Control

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
	add_to_group("desktop_mode")
	# The shape is rebuilt only on events: a worksite placed or removed changes which canvases must stay visible.
	Worksites.placed.connect(func(_w: Worksite) -> void: terrarium.hull_changed())
	Worksites.removed.connect(func(_w: Worksite) -> void: terrarium.hull_changed())
	h.book_changed.connect(_update_passthrough)  # the book opened or closed: its rectangle joins or leaves the shape right away
	t.placement_changed.connect(func(_on: bool) -> void: _update_passthrough())  # placing: the whole window takes the mouse
	t.edit_changed.connect(func(_on: bool) -> void: _update_passthrough())  # Remove or Move mode: the whole window takes the mouse
	Settings.changed.connect(apply_window_scale)
	Settings.pick_first_launch_scale()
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
	elif k != null and k.pressed and not k.echo and k.keycode == KEY_F7:
		toggle_mask_debug()
	elif k != null and k.pressed and k.ctrl_pressed and k.keycode in [KEY_EQUAL, KEY_PLUS, KEY_KP_ADD]:
		Settings.step_window_scale(1)  # Ctrl +: one step bigger
	elif k != null and k.pressed and k.ctrl_pressed and k.keycode in [KEY_MINUS, KEY_KP_SUBTRACT]:
		Settings.step_window_scale(-1)  # Ctrl -: one step smaller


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
	var book: Rect2 = hud.book_rect()
	var inputs := [journal_open, dock, terrarium.layout_version, book]
	if inputs == _last_inputs:
		return
	_last_inputs = inputs
	var poly := PackedVector2Array()  # empty = the whole window is clickable
	var t0 := Time.get_ticks_usec()
	if not journal_open:
		poly = _interactive_polygon(dock)
	rebuild_count += 1
	last_rebuild_msec = Time.get_ticks_msec()
	last_rebuild_usec = Time.get_ticks_usec() - t0
	if _debug_view != null:
		_debug_view.queue_redraw()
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
	# Upright objects whose art sticks out past the hull (a tall coop at the edge): merge their padded canvases in.
	rect_count = 0
	for r in Worksites.mask_rects():
		var corners := PackedVector2Array([
			terrarium.to_global(r.position), terrarium.to_global(Vector2(r.end.x, r.position.y)),
			terrarium.to_global(r.end), terrarium.to_global(Vector2(r.position.x, r.end.y))])
		var merged_r := Geometry2D.merge_polygons(pts, corners)
		if merged_r.size() == 1:
			pts = merged_r[0]
			rect_count += 1
	# The open book (with its bookmarks) is clickable too, even where it sticks out past the island.
	var book: Rect2 = hud.book_rect()
	if book.size.x > 0.0:
		var book_poly := PackedVector2Array([book.position, Vector2(book.end.x, book.position.y), book.end, Vector2(book.position.x, book.end.y)])
		var merged_b := Geometry2D.merge_polygons(pts, book_poly)
		if merged_b.size() == 1:
			pts = merged_b[0]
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


## Debug: draw the clickable shape (green outline, window pixels) with the last rebuild's age and cost. F7 or the debug panel.
func toggle_mask_debug() -> void:
	if _debug_view != null:
		_debug_view.get_parent().queue_free()
		_debug_view = null
		return
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_debug_view = Control.new()
	_debug_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_debug_view.draw.connect(_draw_mask_debug)
	layer.add_child(_debug_view)
	_debug_view.queue_redraw()
	var tick := Timer.new()  # keeps the "ago" text fresh (only while the overlay exists)
	tick.wait_time = 0.5
	tick.autostart = true
	tick.timeout.connect(func() -> void: _debug_view.queue_redraw())
	layer.add_child(tick)


func _draw_mask_debug() -> void:
	var win := get_window()
	var scale := Vector2(win.size) / Vector2(win.content_scale_size)
	var pts := PackedVector2Array()
	for p in _last_poly:
		pts.append(p / scale)
	if pts.size() > 1:
		pts.append(pts[0])
		_debug_view.draw_polyline(pts, Color(0.2, 1.0, 0.3, 0.9), 1.0)
	else:
		_debug_view.draw_rect(Rect2(Vector2.ZERO, Vector2(win.content_scale_size)), Color(1, 0.3, 0.2, 0.9), false, 2.0)
	var text := "mask: %d rebuilds, last %.1f s ago, took %d us, %d object rects, %d points%s" % [
		rebuild_count, (Time.get_ticks_msec() - last_rebuild_msec) / 1000.0, last_rebuild_usec, rect_count,
		_last_poly.size(), "" if not _last_poly.is_empty() else " (EMPTY = whole window clickable)"]
	_debug_view.draw_string(ThemeDB.fallback_font, Vector2(6, 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.2, 1.0, 0.3))
	for r in Worksites.mask_rects():
		var tl := terrarium.to_global(r.position)
		_debug_view.draw_rect(Rect2(tl, r.size * terrarium.global_scale), Color(1.0, 0.8, 0.2, 0.8), false, 1.0)


func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


## Drag the island itself to move the window: hold the right or middle mouse button on it, or hold Alt
## and drag with the left one. (A plain left press is for the tools, weeds and characters.) Over the
## dock and the panels the buttons keep working as they are.
func _input(event: InputEvent) -> void:
	if not desktop or _dragging:
		return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	# Ctrl + wheel: the window one whole-number step bigger or smaller.
	if mb.ctrl_pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		Settings.step_window_scale(1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
		get_viewport().set_input_as_handled()
		return
	var grab := mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE \
		or (mb.button_index == MOUSE_BUTTON_LEFT and mb.alt_pressed)
	if grab and not hud.is_over_ui(mb.position):
		_start_drag(mb.button_index)
