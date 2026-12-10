class_name WorksiteOverlay
extends Node2D
## An animated overlay on a worksite body: the bees buzzing around a hive. Driven by a Timer, not per frame, and only
## while visible: hidden at night (def `overlay.hide_at`), slower in "Calm" motion and a single still frame (no timer at
## all) when Motion is Off. Art: the def's `art.overlay` sheet (4 frames, same canvas and pivot as the body); without art a few
## code-drawn bees bob around.

var ws: Worksite
var _frame := 0
var _timer: Timer


func _ready() -> void:
	_timer = Timer.new()
	_timer.timeout.connect(_on_tick)
	add_child(_timer)
	TimeSystem.period_changed.connect(_on_period)
	Settings.changed.connect(_update)
	_update()


func _on_period(_p: int) -> void:
	_update()


## The overlay's settings: the def's `overlay` (the bees), or for a campfire the COOKING state's `overlay`
## ({"sheet", "fps"}): the flames only exist while it is cooking.
func _cfg() -> Dictionary:
	var o: Dictionary = ws.def.get("overlay", {})
	if o.is_empty():
		o = ws.def.get("states", {}).get("cooking", {}).get("overlay", {})
	return o


func _hidden_now() -> bool:
	if ws.behaviour() == "campfire" and not ws.is_cooking():
		return true
	return str(_cfg().get("hide_at", "")) == "night" and TimeSystem.period() == TimeSystem.Period.NIGHT


## The worksite's state changed (the fire was lit or put out): show or hide, start or stop the animation.
func refresh_state() -> void:
	_update()


func _fps() -> float:
	var base := float(_cfg().get("fps", 6))
	match Settings.motion:
		0:
			return base
		1:
			return base * 0.5
	return 0.0  # Motion Off: still


func _update() -> void:
	visible = not _hidden_now()
	var fps := _fps()
	if visible and fps > 0.0:
		_timer.wait_time = 1.0 / fps
		if _timer.is_stopped():
			_timer.start()
	else:
		_timer.stop()
		_frame = 0
	queue_redraw()


func _on_tick() -> void:
	_frame += 1
	queue_redraw()


## No art yet: three flickering tongues of flame (a short placeholder animation to be swapped for real art).
func _placeholder_flames() -> void:
	for i in 3:
		var h := 5.0 + float((_frame + i) % 3) * 2.0 + (3.0 if i == 1 else 0.0)
		var x := float(i - 1) * 2.5
		draw_colored_polygon(PackedVector2Array([Vector2(x - 2, -4), Vector2(x, -4 - h), Vector2(x + 2, -4)]), Color(0.95, 0.45, 0.12))
		draw_colored_polygon(PackedVector2Array([Vector2(x - 1, -4), Vector2(x, -4 - h * 0.6), Vector2(x + 1, -4)]), Color(1.0, 0.85, 0.3))


func _draw() -> void:
	var id := str(_cfg().get("sheet", ws.def.get("art", {}).get("overlay", "")))
	var sh: Art.Sheet = Art.sheet(id) if id != "" else null
	if sh != null:
		Art.draw(self, id, _frame % maxi(1, sh.count))
		return
	if ws.behaviour() == "campfire":
		_placeholder_flames()
		return
	for i in 3:
		var ph := (float(_frame) + i * 1.3) * TAU / 4.0
		var p := Vector2(cos(ph) * (5.0 + i), -9.0 - i * 2.0 + sin(ph * 2.0))
		draw_rect(Rect2(p, Vector2(2, 1)), Color(1.0, 0.85, 0.15))
		draw_rect(Rect2(p + Vector2(0, 1), Vector2(1, 1)), Color(0.18, 0.13, 0.1))
