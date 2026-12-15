extends Node
## Seasons and weather (Phase 9, content/world/seasons.json): purely cosmetic and derived from the real calendar and clock, so nothing is
## saved and nothing affects gameplay. The season comes from the date (Settings: Auto or fixed, hemisphere); the weather is picked once per
## block of real time (Tuning.WEATHER_BLOCK_HOURS) from a seeded hash of the island seed, the date and the block index, with the season's
## weights, so the same inputs always give the same weather. It changes the island tint (a multiplier on the day/night tint, crossfaded over
## Tuning.WEATHER_FADE seconds), the wind's strength, a palette swap of the greens and one particle emitter. Evaluated at launch and on ONE slow
## timer (Tuning.SEASON_CHECK_SECONDS); the swap itself happens on the event, not per frame.

signal changed
## While the tint crossfades (about two seconds, only after a change): the main scene repaints its tint.
signal mix_changed

const SEASONS: Array[String] = ["spring", "summer", "autumn", "winter"]
const WEATHERS: Array[String] = ["clear", "cloudy", "rain", "snow"]

var terrarium: Terrarium
var season := "spring"
var weather := "clear"
## The current multiplier on the island tint (season x weather), tweened on a change.
var tint_mul := Color.WHITE
var wind_mult := 1.0
## True while the palette swap is on (the winter and autumn ramps).
var palette_on := false
## Debug overrides: a season / weather name ("" = real), and days added to the date.
var override_season := ""
var override_weather := ""
var day_offset := 0
var last_hash := 0
var last_block := 0

var _data := {}
var _timer: Timer
var _tween: Tween
var _fx: WeatherFx
var _clouds: CloudShadow
var _started := false


func _ready() -> void:
	var f := FileAccess.open("res://content/world/seasons.json", FileAccess.READ)
	if f != null:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			_data = d
	for n in ["season_on", "season_ramp0", "season_ramp1", "season_ramp2", "season_ramp3"]:
		RenderingServer.global_shader_parameter_add(n, RenderingServer.GLOBAL_VAR_TYPE_FLOAT if n == "season_on" else RenderingServer.GLOBAL_VAR_TYPE_VEC3,
			0.0 if n == "season_on" else Vector3.ZERO)
	Settings.changed.connect(refresh)


func attach(t: Terrarium) -> void:
	terrarium = t
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/season_ground.gdshader")
	t.material = m
	_fx = WeatherFx.new()
	t.add_child(_fx)
	_fx.setup(t)
	_clouds = CloudShadow.new()
	t.add_child(_clouds)
	_clouds.setup(t)
	if _timer == null:
		_timer = Timer.new()
		_timer.wait_time = Tuning.SEASON_CHECK_SECONDS
		_timer.autostart = true
		_timer.timeout.connect(refresh)
		add_child(_timer)
	refresh(true)


# ------------------------------------------------------------------ what season and weather it is

## The season of a calendar month (1..12), northern hemisphere unless `south`.
func season_of_month(month: int, south := false) -> String:
	var m := ((month - 1 + (6 if south else 0)) % 12) + 1
	for s in SEASONS:
		for x in _data.get("seasons", {}).get(s, {}).get("months", []):
			if int(x) == m:  # (JSON numbers are floats)
				return s
	return "spring"


## The weather for a block: a pure function of (seed, date, block, season), so nothing needs saving. Snow outside winter becomes rain.
func weather_for(seed_value: int, day_number: int, block: int, for_season: String) -> String:
	var rng := RandomNumberGenerator.new()
	last_hash = hash([seed_value, day_number, block])
	rng.seed = last_hash
	var weights: Dictionary = _data.get("seasons", {}).get(for_season, {}).get("weights", {"clear": 1.0})
	var total := 0.0
	for k in weights:
		total += float(weights[k])
	var roll := rng.randf() * total
	var pick := "clear"
	for k in weights:
		roll -= float(weights[k])
		pick = str(k)
		if roll <= 0.0:
			break
	if pick == "snow" and for_season != "winter":
		pick = "rain"
	return pick


## Reads the clock and settings, and applies the result if the season or weather changed (or `force`).
func refresh(force := false) -> void:
	var now := Time.get_unix_time_from_system() + float(day_offset) * 86400.0
	var local := now + float(Time.get_time_zone_from_system().get("bias", 0)) * 60.0
	var date := Time.get_date_dict_from_unix_time(int(local))
	var day_number := int(floor(local / 86400.0))
	var block_len := Tuning.WEATHER_BLOCK_HOURS * 3600.0
	last_block = int(floor(fposmod(local, 86400.0) / block_len))
	var s := override_season
	if s == "":
		s = Settings.season_name() if Settings.season_mode > 0 else season_of_month(int(date["month"]), Settings.hemisphere == 1)
	var seed_value := terrarium.island_seed if terrarium != null else 0
	var w := override_weather
	if w == "":
		w = weather_for(seed_value, day_number, last_block, s) if Settings.weather_on else "clear"
	elif w == "snow" and s != "winter":
		w = "rain"
	if force or s != season or w != weather or not _started:
		var first := not _started
		_started = true
		season = s
		weather = w
		_apply(first)


func _apply(instant: bool) -> void:
	var sd: Dictionary = _data.get("seasons", {}).get(season, {})
	var wd: Dictionary = _data.get("weather", {}).get(weather, {})
	var st: Array = sd.get("tint", [1, 1, 1])
	var wt: Array = wd.get("tint", [1, 1, 1])
	var target := Color(float(st[0]) * float(wt[0]), float(st[1]) * float(wt[1]), float(st[2]) * float(wt[2]))
	wind_mult = float(wd.get("wind", 1.0))
	# The palette swap happens now, on the event (stepped colours are never blended).
	var ramp: Array = sd.get("ramp", [])
	palette_on = ramp.size() == 4
	RenderingServer.global_shader_parameter_set("season_on", 1.0 if ramp.size() == 4 else 0.0)
	for i in ramp.size():
		var c: Array = ramp[i]
		RenderingServer.global_shader_parameter_set("season_ramp%d" % i, Vector3(float(c[0]), float(c[1]), float(c[2])))
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if instant or Settings.motion == Tuning.MOTION_LEVELS.size() - 1:
		tint_mul = target
		mix_changed.emit()
	else:
		_tween = create_tween()
		_tween.tween_method(func(c: Color) -> void:
			tint_mul = c
			mix_changed.emit(), tint_mul, target, Tuning.WEATHER_FADE)
	if terrarium != null:
		for po in terrarium.placed:
			po.apply_season(season)
	if _clouds != null:
		_clouds.set_weather(wd.get("clouds", {}), instant)
	if _fx != null:
		_fx.set_weather(str(wd.get("particles", "")), _data.get("particles", {}))
	changed.emit()


# ------------------------------------------------------------------ debug

func debug_text() -> String:
	return "%s, %s. Block %d, hash %d%s%s." % [season, weather, last_block, last_hash,
		" (season forced)" if override_season != "" else "", " (weather forced)" if override_weather != "" else ""] \
		+ (" Date +%d days." % day_offset if day_offset != 0 else "")


func debug_set(season_name: String, weather_name: String) -> void:
	override_season = season_name
	override_weather = weather_name
	refresh()


func debug_add_days(n: int) -> void:
	day_offset = 0 if n == 0 else day_offset + n
	refresh()


func particle_count() -> int:
	return _fx.amount if _fx != null and _fx.emitting else 0
