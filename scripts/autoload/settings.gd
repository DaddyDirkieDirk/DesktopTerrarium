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
## Onboarding hints (Phase 8): on or off, and the ids already seen. Kept here (not in the game save) so a new island does not repeat them.
## Seasons and weather (Phase 9): 0 = Auto (the real date), 1..4 = a fixed season (spring, summer, autumn, winter); hemisphere 0 north, 1 south; weather on or off.
var season_mode := 0
var hemisphere := 0
var weather_on := true
var hints_enabled := true
var hints_seen: Array = []
## No window scale was ever chosen and there is no save game: desktop mode picks one for this screen.
var first_launch := false
## Tests turn this off so they never touch the player's settings file.
var persist := true


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		motion = clampi(int(cfg.get_value("display", "motion", 0)), 0, Tuning.MOTION_LEVELS.size() - 1)
		clock_mode = clampi(int(cfg.get_value("display", "clock_mode", Tuning.DEFAULT_CLOCK_MODE)), 0, Tuning.CLOCK_MODES.size() - 1)
		hints_enabled = bool(cfg.get_value("hints", "enabled", true))
		season_mode = clampi(int(cfg.get_value("world", "season_mode", 0)), 0, 4)
		hemisphere = clampi(int(cfg.get_value("world", "hemisphere", 0)), 0, 1)
		weather_on = bool(cfg.get_value("world", "weather_on", true))
		if int(cfg.get_value("display", "tile_size", 0)) == Tuning.TILE_SIZE:
			window_scale = int(cfg.get_value("display", "window_scale", Tuning.DEFAULT_WINDOW_SCALE))
	if not Tuning.WINDOW_SCALES.has(window_scale):
		window_scale = Tuning.DEFAULT_WINDOW_SCALE
	first_launch = not cfg.has_section_key("display", "window_scale") and not FileAccess.file_exists(SaveSystem.PATH)


## Picks the window scale for this screen on the very first launch and remembers it; later launches keep it.
func pick_first_launch_scale() -> void:
	if not first_launch:
		return
	first_launch = false
	var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	window_scale = scale_for_screen(area.size.y)
	_save_key("window_scale", window_scale)


func scale_for_screen(usable_height: int) -> int:
	var best := 1
	for k in Tuning.WINDOW_SCALES:
		if Tuning.WINDOW_SIZE.y * k <= usable_height * Tuning.FIRST_LAUNCH_HEIGHT_SHARE:
			best = maxi(best, k)
	return best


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


## One step bigger (+1) or smaller (-1), stopping at the ends (Ctrl + wheel, Ctrl + and Ctrl -).
func step_window_scale(dir: int) -> void:
	var scales := available_scales()
	var i := scales.find(effective_scale())
	set_window_scale(scales[clampi(i + dir, 0, scales.size() - 1)])


## The available scale closest to a fractional one (the corner grip: window size / base size while dragging).
func nearest_scale(f: float) -> int:
	var best := 1
	for k in available_scales():
		if absf(float(k) - f) < absf(float(best) - f):
			best = k
	return best


func set_window_scale(k: int) -> void:
	if k == window_scale:
		return
	window_scale = k
	_save_key("window_scale", k)
	changed.emit()


func _save_key(key: String, value: Variant) -> void:
	if not persist or SaveSystem.path != SaveSystem.PATH:  # tests use their own save path and must not write the real settings file
		return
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


# ------------------------------------------------------------------ hints

func hint_seen(id: String) -> bool:
	return hints_seen.has(id)


func mark_hint_seen(id: String) -> void:
	if not hints_seen.has(id):
		hints_seen.append(id)


func clear_hints_seen() -> void:
	hints_seen.clear()
	changed.emit()


func set_hints_enabled(on: bool) -> void:
	if on == hints_enabled:
		return
	hints_enabled = on
	_save_hints()
	changed.emit()


func _save_hints() -> void:
	if not persist or SaveSystem.path != SaveSystem.PATH:  # tests use their own save path and must not write the real settings file
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("hints", "enabled", hints_enabled)
	cfg.save(PATH)


# ------------------------------------------------------------------ seasons and weather

func season_name() -> String:
	return Seasons.SEASONS[season_mode - 1] if season_mode > 0 else "auto"


func cycle_season() -> void:
	season_mode = (season_mode + 1) % 5
	_save_world()
	changed.emit()


func toggle_hemisphere() -> void:
	hemisphere = 1 - hemisphere
	_save_world()
	changed.emit()


func toggle_weather() -> void:
	weather_on = not weather_on
	_save_world()
	changed.emit()


func _save_world() -> void:
	if not persist or SaveSystem.path != SaveSystem.PATH:
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("world", "season_mode", season_mode)
	cfg.set_value("world", "hemisphere", hemisphere)
	cfg.set_value("world", "weather_on", weather_on)
	cfg.save(PATH)
