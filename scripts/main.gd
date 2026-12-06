extends Node

const NIGHT_BG := Color(0.07, 0.09, 0.18)
const DAY_BG := Color(0.72, 0.87, 0.90)
const NIGHT_TINT := Color(0.5, 0.55, 0.8)

@onready var _terrarium: Terrarium = $Terrarium
@onready var _hud: Node = $HUD
@onready var _background: ColorRect = $Background/Color
@onready var _modulate: CanvasModulate = $CanvasModulate
@onready var _desktop: Node = $DesktopMode

var _fast := false
var _last_input_ms := 0


func _ready() -> void:
	# A sticker left running all day: the engine skips drawing frames in which nothing
	# on screen changed, and the frame cap drops when nobody is interacting.
	OS.low_processor_usage_mode = true
	OS.low_processor_usage_mode_sleep_usec = Tuning.LOW_PROCESSOR_SLEEP_USEC
	_set_fast(true)
	Settings.changed.connect(func() -> void: _set_fast(_fast))
	var pace_timer := Timer.new()
	pace_timer.wait_time = 0.5
	pace_timer.autostart = true
	pace_timer.timeout.connect(_check_pace)
	add_child(pace_timer)

	_hud.setup(_terrarium)
	SaveSystem.terrarium = _terrarium
	_desktop.setup(_terrarium, _hud, _background)

	var loaded := SaveSystem.load_game()
	_desktop.place_window(SaveSystem.window_pos)
	var message := SaveSystem.notice
	if loaded:
		var offline := _catch_up_offline()
		message = message if offline == "" else (offline if message == "" else message + "\n" + offline)
	else:
		_terrarium.new_island(randi() % 2000000000)
		if message == "":
			message = "Welcome! Your island is growing on its own. Water a plant to help it along."
	if message != "":
		_hud.show_toast(message, 6.0 if SaveSystem.notice == "" else 10.0)

	# The day/night tint repaints the whole island, so refresh it a couple of times
	# a second instead of every frame.
	var tint_timer := Timer.new()
	tint_timer.wait_time = Tuning.TINT_TICK
	tint_timer.autostart = true
	tint_timer.timeout.connect(_update_tint)
	add_child(tint_timer)
	_update_tint()


func _input(event: InputEvent) -> void:
	if event is InputEventMouse or event is InputEventKey:
		_last_input_ms = Time.get_ticks_msec()
		if not _fast:
			_set_fast(true)


func _check_pace() -> void:
	# A minimised window shows nothing: stop the wind and drop to a trickle of frames.
	var hidden := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED
	if hidden != Wind.paused:
		Wind.paused = hidden
		_set_fast(_fast)
	if _fast and Time.get_ticks_msec() - _last_input_ms > Tuning.INTERACTIVE_HOLD * 1000.0:
		_set_fast(false)


func _set_fast(fast: bool) -> void:
	_fast = fast
	# With wind on, the idle rate is the ambient animation rate; without it, the island
	# only needs to repaint when something changes.
	Engine.max_fps = Wind.idle_fps() if (not fast or Wind.paused) else Tuning.INTERACTIVE_FPS


## Plants grow and spawn for the time the game was closed (capped, at reduced rate).
func _catch_up_offline() -> String:
	var away := Time.get_unix_time_from_system() - SaveSystem.saved_at
	if SaveSystem.saved_at <= 0.0 or away < Tuning.OFFLINE_MIN_NOTICE:
		return ""
	var counted := minf(away, Tuning.OFFLINE_CAP_SECONDS) * Tuning.OFFLINE_EFFICIENCY
	_terrarium.simulate_offline(counted)
	var minutes := int(away / 60.0)
	var message := "Welcome back! You were away for %dh %02dm - the island kept growing." % [
		minutes / 60, minutes % 60]
	var fished: Dictionary = _terrarium.cat.simulate_offline(counted)
	if fished["count"] > 0:
		message += "\n%s caught %d fish while you were gone" % [_terrarium.cat.display_name, fished["fish"]]
		var best: FishData = fished["best"]
		if best != null and best.rarity >= Tuning.FISH_TOAST_MIN_RARITY:
			message += ", including a %s!" % best.display_name
		else:
			message += "."
	return message


func _update_tint() -> void:
	var bg := NIGHT_BG.lerp(DAY_BG, TimeSystem.daylight())
	if not bg.is_equal_approx(_background.color):
		_background.color = bg
	var tint := NIGHT_TINT.lerp(Color.WHITE, clampf(TimeSystem.light_level() * 1.4, 0.0, 1.0))
	# Skip tiny changes: every change repaints the whole island.
	if absf(tint.r - _modulate.color.r) + absf(tint.g - _modulate.color.g) \
			+ absf(tint.b - _modulate.color.b) > 0.012:
		_modulate.color = tint
