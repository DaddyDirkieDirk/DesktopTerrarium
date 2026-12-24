extends Node

## The light of the day, as colour stops along the day fraction (0 = midnight, 0.25 = dawn, 0.5 = noon,
## 0.75 = dusk). [offset, island tint, window background]. Colours blend smoothly between stops.
const SKY := [
	[0.00, Color(0.35, 0.40, 0.65), Color(0.07, 0.09, 0.18)],  # deep night
	[0.19, Color(0.50, 0.55, 0.80), Color(0.07, 0.09, 0.18)],
	[0.26, Color(1.00, 0.80, 0.74), Color(0.93, 0.66, 0.58)],  # dawn: rosy
	[0.34, Color(1.00, 0.97, 0.90), Color(0.78, 0.86, 0.90)],  # morning
	[0.50, Color(1.00, 1.00, 1.00), Color(0.72, 0.87, 0.90)],  # noon
	[0.66, Color(1.00, 0.98, 0.92), Color(0.76, 0.86, 0.88)],  # afternoon
	[0.74, Color(1.00, 0.74, 0.58), Color(0.88, 0.52, 0.42)],  # dusk: orange
	[0.81, Color(0.64, 0.56, 0.80), Color(0.26, 0.20, 0.40)],  # twilight
	[0.88, Color(0.50, 0.55, 0.80), Color(0.07, 0.09, 0.18)],  # night
	[1.00, Color(0.50, 0.55, 0.80), Color(0.07, 0.09, 0.18)],
]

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
		Animals.place_all_by_clock()
		Residents.place_all_by_clock()  # the clock may have moved on while the game was closed
	else:
		_terrarium.new_island(randi() % 2000000000)
		if message == "":
			message = "Welcome! Your island is growing on its own. Weeds grow back on their own; the gardener keeps them in check."
	Seasons.attach(_terrarium)
	Seasons.mix_changed.connect(_update_tint)
	Hints.fire("start")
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


## Weeds grow and spawn for the time the game was closed (capped, at reduced rate).
func _catch_up_offline() -> String:
	var away := Time.get_unix_time_from_system() - SaveSystem.saved_at
	if SaveSystem.saved_at <= 0.0 or away < Tuning.OFFLINE_MIN_NOTICE:
		return ""
	var counted := minf(away, Tuning.OFFLINE_CAP_SECONDS) * Tuning.OFFLINE_EFFICIENCY
	_terrarium.simulate_offline(counted)
	Bottles.advance(away)  # one may have washed up while you were gone
	var minutes := int(away / 60.0)
	var message := "Welcome back! You were away for %dh %02dm - the island kept growing." % [
		floori(minutes / 60.0), minutes % 60]
	var report: Dictionary = Residents.simulate_offline(counted)
	var made := Residents.offline_text(report)
	if made != "":
		message += "\n" + made
	return message


## The sky colours at a point of the day: [island tint, window background], blended between stops.
static func sky_at(fraction: float) -> Array:
	for i in range(1, SKY.size()):
		var b: Array = SKY[i]
		if fraction <= float(b[0]):
			var a: Array = SKY[i - 1]
			var t := inverse_lerp(float(a[0]), float(b[0]), fraction)
			return [(a[1] as Color).lerp(b[1], t), (a[2] as Color).lerp(b[2], t)]
	var last: Array = SKY[SKY.size() - 1]
	return [last[1], last[2]]


func _update_tint() -> void:
	var sky := sky_at(TimeSystem.day_fraction)
	var bg: Color = sky[1]
	if not bg.is_equal_approx(_background.color):
		_background.color = bg
	# The player's lamp lifts the island's tint towards plain white, as it always did.
	var lift := clampf(Tuning.LAMP_WEIGHT * TimeSystem.lamp * 1.4, 0.0, 1.0)
	var tint: Color = (sky[0] as Color).lerp(Color.WHITE, lift)
	tint = Color(tint.r * Seasons.tint_mul.r, tint.g * Seasons.tint_mul.g, tint.b * Seasons.tint_mul.b)  # season and weather (Phase 9)
	# Skip tiny changes: every change repaints the whole island.
	if absf(tint.r - _modulate.color.r) + absf(tint.g - _modulate.color.g) \
			+ absf(tint.b - _modulate.color.b) > 0.012:
		_modulate.color = tint
