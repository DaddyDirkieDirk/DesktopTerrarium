extends Node
## Player preferences, kept in their own small file (not the game save, so changing a setting
## never touches the save version).

signal changed

const PATH := "user://settings.cfg"

## Index into Tuning.MOTION_LEVELS: 0 = Full, 1 = Calm, 2 = Off ("reduce motion").
var motion := 0


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		motion = clampi(int(cfg.get_value("display", "motion", 0)), 0, Tuning.MOTION_LEVELS.size() - 1)


func motion_name() -> String:
	return Tuning.MOTION_LEVELS[motion]["name"]


func cycle_motion() -> void:
	set_motion((motion + 1) % Tuning.MOTION_LEVELS.size())


func set_motion(level: int) -> void:
	level = clampi(level, 0, Tuning.MOTION_LEVELS.size() - 1)
	if level == motion:
		return
	motion = level
	var cfg := ConfigFile.new()
	cfg.load(PATH)  # keep any other keys; a missing file is fine
	cfg.set_value("display", "motion", motion)
	cfg.save(PATH)
	changed.emit()
