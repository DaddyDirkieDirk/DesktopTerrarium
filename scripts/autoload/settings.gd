extends Node
## Player preferences, kept in their own small file (not the game save, so changing a setting
## never touches the save version).

signal changed

const PATH := "user://settings.cfg"

## Index into Tuning.MOTION_LEVELS: 0 = Full, 1 = Calm, 2 = Off ("reduce motion").
var motion := 0
## Whole-number window scale (1x..6x of Tuning.WINDOW_SIZE); pixels stay crisp. A scale chosen for a
## different tile size is dropped (see _ready), since the window base size changes with it.
var window_scale := Tuning.DEFAULT_WINDOW_SCALE


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		motion = clampi(int(cfg.get_value("display", "motion", 0)), 0, Tuning.MOTION_LEVELS.size() - 1)
		clock_mode = clampi(int(cfg.get_value("display", "clock_mode", Tuning.DEFAULT_CLOCK_MODE)), 0, Tuning.CLOCK_MODES.size() - 1)
		if int(cfg.get_value("display", "tile_size", 0)) == Tuning.TILE_SIZE:
			window_scale = int(cfg.get_value("display", "window_scale", Tuning.DEFAULT_WINDOW_SCALE))
	if not Tuning.WINDOW_SCALES.has(window_scale):
		window_scale = Tuning.DEFAULT_WINDOW_SCALE


## The window scales that fit the current screen (always includes 1).
func available_scales() -> Array[int]:
	var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var out: Array[int] = []
	for k in Tuning.WINDOW_SCALES:
		if k == 1 or (Tuning.WINDOW_SIZE.x * k <= area.size.x and Tuning.WINDOW_SIZE.y * k <= area.size.y):
			out.append(k)
	return out


## The scale actually used: the chosen one, or the biggest that fits the screen.
func effective_scale() -> int:
	var best := 1
	for k in available_scales():
		if k <= window_scale:
			best = k
	return best


func cycle_window_scale() -> void:
	var scales := available_scales()
	var i := scales.find(effective_scale())
	set_window_scale(scales[(i + 1) % scales.size()])


func set_window_scale(k: int) -> void:
	if k == window_scale:
		return
	window_scale = k
	_save_key("window_scale", k)
	changed.emit()


func _save_key(key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)  # keep any other keys; a missing file is fine
	cfg.set_value("display", key, value)
	cfg.set_value("display", "tile_size", Tuning.TILE_SIZE)
	cfg.save(PATH)


func motion_name() -> String:
	return Tuning.MOTION_LEVELS[motion]["name"]


func cycle_motion() -> void:
	set_motion((motion + 1) % Tuning.MOTION_LEVELS.size())


func set_motion(level: int) -> void:
	level = clampi(level, 0, Tuning.MOTION_LEVELS.size() - 1)
	if level == motion:
		return
	motion = level
	_save_key("motion", motion)
	changed.emit()


# ------------------------------------------------------------------ the clock

## Index into Tuning.CLOCK_MODES: how long a day lasts, or the real clock.
var clock_mode := Tuning.DEFAULT_CLOCK_MODE


func clock_name() -> String:
	return Tuning.CLOCK_MODES[clock_mode]["name"]


func real_clock() -> bool:
	return int(Tuning.CLOCK_MODES[clock_mode]["minutes"]) == 0


## Real minutes per in-game day at 1x (the offline step length while the real clock is on).
func day_minutes() -> float:
	var m := int(Tuning.CLOCK_MODES[clock_mode]["minutes"])
	return float(m if m > 0 else Tuning.OFFLINE_DAY_MINUTES)


func cycle_clock() -> void:
	set_clock_mode((clock_mode + 1) % Tuning.CLOCK_MODES.size())


func set_clock_mode(i: int) -> void:
	i = clampi(i, 0, Tuning.CLOCK_MODES.size() - 1)
	if i == clock_mode:
		return
	clock_mode = i
	_save_key("clock_mode", clock_mode)
	changed.emit()
