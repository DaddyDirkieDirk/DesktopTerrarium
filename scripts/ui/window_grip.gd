class_name WindowGrip
extends Control
## The resize grip in the corner of the dock: drag it to make the window bigger or smaller. The window follows the mouse in
## whole-number steps (Settings.nearest_scale), so pixel art stays crisp. The window's top-left corner stays where it is.

const SIZE := 14.0

var _dragging := false
var _start_mouse := Vector2i.ZERO
var _start_size := Vector2i.ZERO


func _init() -> void:
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = Vector2(SIZE, SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	tooltip_text = "Drag to resize the window (Ctrl + wheel, Ctrl +, Ctrl - work too)"
	set_process(false)


func _draw() -> void:
	var c := Color(1, 1, 1, 0.85 if _dragging or get_global_rect().has_point(get_global_mouse_position()) else 0.45)
	for i in 3:
		var o := 3.0 + 4.0 * i
		draw_line(Vector2(SIZE - 1.0, o), Vector2(o, SIZE - 1.0), c, 1.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_dragging = true
			_start_mouse = DisplayServer.mouse_get_position()
			_start_size = get_window().size
			set_process(true)
		else:
			_stop()
		queue_redraw()
		accept_event()


func _process(_delta: float) -> void:
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_stop()
		return
	var size_now := Vector2(_start_size) + Vector2(DisplayServer.mouse_get_position() - _start_mouse)
	var f := (size_now.x / Tuning.WINDOW_SIZE.x + size_now.y / Tuning.WINDOW_SIZE.y) * 0.5
	Settings.set_window_scale(Settings.nearest_scale(f))


func _stop() -> void:
	_dragging = false
	set_process(false)
	queue_redraw()
