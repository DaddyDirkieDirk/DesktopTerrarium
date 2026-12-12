extends Node
## Checks seasons and weather (Phase 9): the calendar mapping (both hemispheres), the weather is a pure function of its inputs, snow only in
## winter, overrides, the tint multiplier and wind multiplier, the palette swap switch, the particle emitter (capped, off in reduce-motion and
## with weather off). Never touches your save or settings (test paths).
## Run: godot --headless --path . res://tools/check_seasons.tscn

const TEST_SAVE := "user://check_seasons_save.json"
var _bad := 0
var _t: Terrarium


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Settings.persist = false
	Visits.enabled = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_t = main.get_node("Terrarium")
	await get_tree().process_frame
	_calendar()
	_determinism()
	await _overrides()
	await _motion_and_switch()
	print("check_seasons: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _calendar() -> void:
	_expect(Seasons.season_of_month(3) == "spring" and Seasons.season_of_month(5) == "spring", "March to May is spring")
	_expect(Seasons.season_of_month(6) == "summer" and Seasons.season_of_month(8) == "summer", "June to August is summer")
	_expect(Seasons.season_of_month(9) == "autumn" and Seasons.season_of_month(11) == "autumn", "September to November is autumn")
	_expect(Seasons.season_of_month(12) == "winter" and Seasons.season_of_month(1) == "winter" and Seasons.season_of_month(2) == "winter", "December to February is winter")
	_expect(Seasons.season_of_month(1, true) == "summer" and Seasons.season_of_month(7, true) == "winter", "the southern hemisphere is six months off")


func _determinism() -> void:
	var a := Seasons.weather_for(123, 20000, 2, "winter")
	var h := Seasons.last_hash
	var b := Seasons.weather_for(123, 20000, 2, "winter")
	_expect(a == b and h == Seasons.last_hash, "the same inputs always give the same weather")
	var seen := {}
	for s in range(400):
		var w := Seasons.weather_for(s, 20000 + s, s % 8, "summer")
		seen[w] = true
		_expect(w != "snow", "no snow outside winter")
	_expect(seen.has("clear") and seen.has("rain"), "summer weather varies (%s)" % str(seen.keys()))
	var snow := false
	for s in range(200):
		if Seasons.weather_for(s, 20000 + s, s % 8, "winter") == "snow":
			snow = true
	_expect(snow, "winter gets snow")


func _overrides() -> void:
	Settings.motion = 0
	Seasons.debug_set("winter", "snow")
	_expect(Seasons.season == "winter" and Seasons.weather == "snow", "overrides apply")
	_expect(is_equal_approx(Seasons.wind_mult, 0.7), "snow calms the wind")
	_expect(Seasons.palette_on, "winter swaps the palette")
	_expect(Seasons.particle_count() > 0 and Seasons.particle_count() <= Tuning.WEATHER_MAX_PARTICLES, "snow falls, within the cap (%d)" % Seasons.particle_count())
	await get_tree().create_timer(Tuning.WEATHER_FADE + 0.6).timeout
	_expect(Seasons.tint_mul.b > Seasons.tint_mul.r, "the winter tint is cool after the crossfade")
	Seasons.debug_set("summer", "snow")
	_expect(Seasons.weather == "rain", "snow outside winter becomes rain")
	Seasons.debug_set("spring", "clear")
	_expect(not Seasons.palette_on, "spring has no palette swap")
	_expect(Seasons.particle_count() == 0, "clear weather: no particles")
	Seasons.debug_set("", "")
	var d0 := Seasons.season
	Seasons.debug_add_days(200)
	_expect(Seasons.day_offset == 200, "the date can be moved forward")
	Seasons.debug_add_days(0)
	_expect(Seasons.day_offset == 0 and Seasons.season == d0, "and reset")


func _motion_and_switch() -> void:
	Seasons.debug_set("autumn", "rain")
	_expect(Seasons.particle_count() > 0, "rain falls")
	Settings.motion = Tuning.MOTION_LEVELS.size() - 1
	Settings.changed.emit()
	_expect(Seasons.particle_count() == 0, "reduce motion: no particles")
	Settings.motion = 0
	Settings.changed.emit()
	Settings.weather_on = false
	Seasons.debug_set("", "")
	_expect(Seasons.weather == "clear" and Seasons.particle_count() == 0, "weather off: always clear")
	Settings.weather_on = true
	Seasons.debug_set("", "")
