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


func _cfg() -> Dictionary:
	return ws.def.get("overlay", {})


func _hidden_now() -> bool:
	return str(_cfg().get("hide_at", "")) == "night" and TimeSystem.period() == TimeSystem.Period.NIGHT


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


func _draw() -> void:
	var id := str(ws.def.get("art", {}).get("overlay", ""))
	var sh: Art.Sheet = Art.sheet(id) if id != "" else null
	if sh != null:
		Art.draw(self, id, _frame % maxi(1, sh.count))
		return
	for i in 3:
		var ph := (float(_frame) + i * 1.3) * TAU / 4.0
		var p := Vector2(cos(ph) * (5.0 + i), -9.0 - i * 2.0 + sin(ph * 2.0))
		draw_rect(Rect2(p, Vector2(2, 1)), Color(1.0, 0.85, 0.15))
		draw_rect(Rect2(p + Vector2(0, 1), Vector2(1, 1)), Color(0.18, 0.13, 0.1))
