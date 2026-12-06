extends Node
## Day/night cycle, speed control and the light dial.

signal speed_changed

const DAY_LENGTH := 180.0  # real seconds per in-game day at 1x
const SPEEDS := [1.0, 4.0, 16.0]

var day_fraction := 0.3  # 0 = midnight, 0.5 = noon
var day_count := 1
var speed_index := 0
## Light dial (0..1): the player's lamp.
var lamp := 0.4
## Seconds of game time that passed this frame. Read by plants and creatures.
var game_delta := 0.0


func _process(delta: float) -> void:
	game_delta = delta * SPEEDS[speed_index]
	day_fraction += game_delta / DAY_LENGTH
	while day_fraction >= 1.0:
		day_fraction -= 1.0
		day_count += 1


func cycle_speed() -> void:
	speed_index = (speed_index + 1) % SPEEDS.size()
	speed_changed.emit()


func speed() -> float:
	return SPEEDS[speed_index]


## Sunlight 0..1, smooth, peaking at noon.
func daylight() -> float:
	return 0.5 + 0.5 * sin((day_fraction - 0.25) * TAU)


## Light the plants actually receive: some sun plus the lamp.
func light_level() -> float:
	return clampf(0.4 * daylight() + 0.6 * lamp, 0.0, 1.0)


func is_night() -> bool:
	return daylight() < 0.35


func clock_text() -> String:
	var hours := day_fraction * 24.0
	return "Day %d   %02d:%02d" % [day_count, int(hours), int(fmod(hours, 1.0) * 60.0)]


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
	speed_index = clampi(int(d.get("speed_index", 0)), 0, SPEEDS.size() - 1)
	lamp = clampf(float(d.get("lamp", lamp)), 0.0, 1.0)
	speed_changed.emit()
