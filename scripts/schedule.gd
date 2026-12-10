class_name Schedule
extends RefCounted
## Sleep times: pure functions of the chronotype, a resident's stored offsets and the day. Nothing here keeps
## state or runs per frame; Person asks it when to set its next timer and whether it is bedtime.
## All times are FRACTIONS of the day (0 = midnight, 0.5 = noon), offsets are clock minutes.


static func _base(chrono: String) -> Dictionary:
	return Tuning.SLEEP_SCHEDULE.get(chrono, Tuning.SLEEP_SCHEDULE["any"])


## Today's small random shift for one resident, in clock minutes (0 when the jitter is off). The same
## resident on the same day always gets the same number, so nothing needs saving.
static func jitter(seed_key: int, day: int, salt: int) -> float:
	if Tuning.SLEEP_DAILY_JITTER <= 0.0:
		return 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_key, day, salt])
	return rng.randf_range(-Tuning.SLEEP_DAILY_JITTER, Tuning.SLEEP_DAILY_JITTER)


static func bed_fraction(chrono: String, bed_offset: float, seed_key: int, day: int) -> float:
	var h := float(_base(chrono)["bed"]) + (bed_offset + jitter(seed_key, day, 1)) / 60.0
	return fposmod(h / 24.0, 1.0)


static func wake_fraction(chrono: String, wake_offset: float, seed_key: int, day: int) -> float:
	var h := float(_base(chrono)["wake"]) + (wake_offset + jitter(seed_key, day, 2)) / 60.0
	return fposmod(h / 24.0, 1.0)


## A day fraction from a clock hour plus an offset in minutes (animals: base time + their own small offset).
static func at(hour: float, offset_minutes: float) -> float:
	return fposmod((hour + offset_minutes / 60.0) / 24.0, 1.0)


## True if clock fraction `f` lies in the sleeping stretch from `bed` to `wake` (which may wrap past midnight).
static func asleep_between(f: float, bed: float, wake: float) -> bool:
	if is_equal_approx(bed, wake):
		return false
	if bed < wake:
		return f >= bed and f < wake
	return f >= bed or f < wake


## The share of the day this chronotype is awake (offsets ignored): for offline production.
static func active_share(chrono: String) -> float:
	var b := _base(chrono)
	var asleep := fposmod((float(b["wake"]) - float(b["bed"])) / 24.0, 1.0)
	return 1.0 - asleep


## "06:30" for a day fraction.
static func clock_text(f: float) -> String:
	var minutes := int(round(fposmod(f, 1.0) * 1440.0)) % 1440
	return "%02d:%02d" % [minutes / 60, minutes % 60]
