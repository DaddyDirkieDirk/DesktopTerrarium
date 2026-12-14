extends Node
## Checks window scale stepping (Ctrl + wheel / Ctrl +/-) and the corner grip's rounding. Never writes your settings.
## A headless run has no real screen (only 1x fits), so the multi-step parts run only where more than one scale is available.
## Run: godot --headless --path . res://tools/check_scale.tscn

var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _ready() -> void:
	Settings.persist = false
	var scales := Settings.available_scales()
	Settings.set_window_scale(scales[0])
	Settings.step_window_scale(-1)
	_expect(Settings.effective_scale() == scales[0], "stepping down stops at the smallest")
	_expect(Settings.nearest_scale(0.2) == 1, "grip: tiny drag -> 1x")
	_expect(Settings.nearest_scale(99.0) == scales[-1], "grip: never beyond the screen")
	if scales.size() > 1:
		Settings.step_window_scale(1)
		_expect(Settings.effective_scale() == scales[1], "one step up")
		for i in 20:
			Settings.step_window_scale(1)
		_expect(Settings.effective_scale() == scales[-1], "stepping up stops at the biggest that fits the screen")
		_expect(Settings.nearest_scale(1.4) == 1 and Settings.nearest_scale(1.6) == scales[1] or scales[1] != 2, "grip: rounds to the nearest scale")
	else:
		print("(only 1x fits this screen: multi-step checks skipped)")
	print("check_scale: %d failures" % _bad)
	get_tree().quit(1 if _bad > 0 else 0)
