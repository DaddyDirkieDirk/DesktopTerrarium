extends Node
## Day/night cycle, speed control and the light dial.
##
## The day is a fraction (0 = midnight, 0.25 = dawn, 0.5 = noon, 0.75 = dusk) that advances by itself:
##  - in GAME mode a day lasts `Settings.day_minutes()` real minutes at 1x (default 20), and the
##    speed button makes it pass 4x or 16x faster;
##  - in REAL-CLOCK mode (a setting) the day fraction simply follows the computer's local time, and the
##    speed button only affects the island's growth.
## Named events (dawn, noon, dusk, midnight) and the four periods (night, dawn, day, dusk) are announced
## through signals, so anything can react to them without polling.

signal speed_changed
## The period changed (see Period).
signal period_changed(period: int)
## A named moment of the day was passed: "midnight", "dawn", "noon" or "dusk".
signal event_fired(event: String)

## The clock was set, skipped or loaded rather than ticking on (debug, a save, the real clock catching up):
## anything that scheduled itself by the clock must work out its timer again.
signal clock_jumped

enum Period { NIGHT, DAWN, DAY, DUSK }

const PERIOD_NAMES := ["night", "dawn", "daytime", "dusk"]
## When each event happens, as a fraction of the day.
const EVENTS := {"midnight": 0.0, "dawn": 0.25, "noon": 0.5, "dusk": 0.75}

var day_fraction := Tuning.START_DAY_FRACTION  # 0 = midnight, 0.5 = noon
var day_count := 1
var speed_index := 0
## Light dial (0..1): the player's lamp.
var lamp := 0.4
## Seconds of game time that passed this frame. Only creatures that are walking use it.
var game_delta := 0.0
## Debug: the clock stands still (not saved).
var frozen := false

var _period := Period.DAY
var _checked_fraction := Tuning.START_DAY_FRACTION
var _check_acc := 0.0
var _sync_acc := 0.0


func _ready() -> void:
	_period = period() as Period
	_checked_fraction = day_fraction
	Settings.changed.connect(_on_settings_changed)
	_on_settings_changed()


func _process(delta: float) -> void:
	game_delta = delta * Tuning.SPEEDS[speed_index]
	if not frozen:
		if Settings.real_clock():
			_sync_acc += delta
			if _sync_acc >= 1.0:
				_sync_acc = 0.0
				_sync_real()
		else:
			advance(game_delta)
	_check_acc += delta
	if _check_acc >= 0.5:
		_check_acc = 0.0
		_check_events()


## Move the clock forward by `seconds` of game time (also used for offline catch-up, in either mode:
## the real clock re-syncs itself right afterwards).
func advance(seconds: float) -> void:
	_move(seconds / (Settings.day_minutes() * 60.0))


func _move(fraction: float) -> void:
	day_fraction += fraction
	while day_fraction >= 1.0:
		day_fraction -= 1.0
		day_count += 1


## Real-clock mode: the day fraction is the local time of day.
func _sync_real() -> void:
	var t := Time.get_time_dict_from_system(false)
	var f := (float(t["hour"]) * 3600.0 + float(t["minute"]) * 60.0 + float(t["second"])) / 86400.0
	if f < day_fraction - 0.5:
		day_count += 1  # midnight passed
	var off := fposmod(f - day_fraction + 0.5, 1.0) - 0.5
	day_fraction = f
	if absf(off) > 120.0 / 86400.0:  # more than two minutes off: not just the clock ticking
		clock_jumped.emit()


func _on_settings_changed() -> void:
	if Settings.real_clock():
		_sync_real()


# ------------------------------------------------------------------ periods and events

func period() -> int:
	var d := daylight()
	if d < 0.35:
		return Period.NIGHT
	if d < 0.7:
		return Period.DAWN if day_fraction < 0.5 else Period.DUSK
	return Period.DAY


func period_name() -> String:
	return PERIOD_NAMES[period()]


## Announces the period and any events passed since the last check (a jump, such as the debug
## buttons, counts too: it is checked from the fraction we last looked at).
func _check_events() -> void:
	var f := day_fraction
	var from := _checked_fraction
	_checked_fraction = f
	if f != from:
		for e in EVENTS:
			if _crossed(from, f, float(EVENTS[e])):
				event_fired.emit(e)
	var p := period() as Period
	if p != _period:
		_period = p
		period_changed.emit(p)


## True if moving the clock from `a` to `b` (forwards, wrapping at 1) passed `mark`.
static func _crossed(a: float, b: float, mark: float) -> bool:
	if b >= a:
		return a < mark and mark <= b
	return mark > a or mark <= b


# ------------------------------------------------------------------ speed, light

func cycle_speed() -> void:
	speed_index = (speed_index + 1) % Tuning.SPEEDS.size()
	speed_changed.emit()


## Real seconds until the clock reaches day fraction `target` (the next time, never 0): a day is `day_minutes` real
## minutes divided by the speed in game mode, and a real day in real-clock mode (speed does not move that clock).
func real_seconds_until(target: float) -> float:
	var ahead := fposmod(target - day_fraction, 1.0)
	if ahead <= 0.0:
		ahead = 1.0
	var day_seconds := 86400.0 if Settings.real_clock() else Settings.day_minutes() * 60.0 / speed()
	return ahead * day_seconds


func speed() -> float:
	return Tuning.SPEEDS[speed_index]


## Sunlight 0..1, smooth, peaking at noon.
func daylight() -> float:
	return 0.5 + 0.5 * sin((day_fraction - 0.25) * TAU)


## Light the weeds actually receive: some sun plus the lamp.
func light_level() -> float:
	return clampf(Tuning.SUN_WEIGHT * daylight() + Tuning.LAMP_WEIGHT * lamp, 0.0, 1.0)


func is_night() -> bool:
	return daylight() < 0.35


func clock_text() -> String:
	var hours := day_fraction * 24.0
	return "Day %d   %02d:%02d  %s" % [day_count, int(hours), int(fmod(hours, 1.0) * 60.0), period_name()]


# ------------------------------------------------------------------ debug

## Jumps the clock to `hour` (0-24) of the current day; events in between are not announced.
func debug_set_hour(hour: float) -> void:
	day_fraction = clampf(hour / 24.0, 0.0, 0.9999)
	_checked_fraction = day_fraction
	_check_events()
	clock_jumped.emit()


## Skips `hours` forward; the events and periods passed are announced.
func debug_skip_hours(hours: float) -> void:
	_move(hours / 24.0)
	_check_events()
	clock_jumped.emit()


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	return {
		"day_fraction": day_fraction,
		"day_count": day_count,
		"speed_index": speed_index,
		"lamp": lamp,
	}


func set_state(d: Dictionary) -> void:
	day_fraction = clampf(float(d.get("day_fraction", day_fraction)), 0.0, 0.9999)
	day_count = maxi(1, int(d.get("day_count", day_count)))
	speed_index = clampi(int(d.get("speed_index", 0)), 0, Tuning.SPEEDS.size() - 1)
	lamp = clampf(float(d.get("lamp", lamp)), 0.0, 1.0)
	_checked_fraction = day_fraction
	_period = period() as Period
	if Settings.real_clock():
		_sync_real()
	speed_changed.emit()
	clock_jumped.emit()
