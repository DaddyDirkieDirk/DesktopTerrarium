class_name Person
extends Resident
## A person from the bus. Role VISITOR walks around for a while and goes back to the bus; the one
## CANDIDATE waits at the home's door to be welcomed; a RESIDENT lives on the island and spends their
## days on the activities of their archetype (content/residents/residents.json).
##
## Stands still on a timer (no per-frame cost) and only runs _process while walking.

signal left(v: Person)  # boarded the bus (or was removed): the Visits system forgets it

enum Role { VISITOR, CANDIDATE, RESIDENT }

var role := Role.VISITOR
var hue := 0.5
## Real seconds this visitor still wants to stay (counted by Visits.advance).
var stay_left := 60.0

var _path := PackedVector2Array()
var _target := Vector2.ZERO
var _moving := false
var _leaving := false
var _facing := 1.0
var _t := 0.0
var _timer: Timer
var _then := Callable()
var _status := ""
var _resting := false


func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_wait_done)
	add_child(_timer)
	set_process(false)
	TimeSystem.period_changed.connect(_on_period)
	cell = terrarium.pos_to_cell(position)
	queue_redraw()


## Dawn, dusk and nightfall change what a resident should be doing: drop the current plan and choose again.
func _on_period(_period: int) -> void:
	if role != Role.RESIDENT or _leaving:
		return
	_timer.stop()
	_moving = false
	_then = Callable()
	_path = PackedVector2Array()
	_resident_step()


func _exit_tree() -> void:
	if role == Role.RESIDENT:
		Residents.unregister(self)


# ------------------------------------------------------------------ behaviour

## Walks to `pos` (island-local); `then` is called on arrival.
func walk_to(pos: Vector2, then := Callable()) -> void:
	_then = then
	_path = terrarium.find_path(position, pos)
	if _path.is_empty():
		_moving = false
		if then.is_valid():
			then.call()
		return
	_target = _path[0]
	_moving = true
	set_process(true)


func start_wandering() -> void:
	_leaving = false
	_begin_wait(randf_range(0.5, 3.0))


## Stand at the door and wait to be welcomed.
func wait_at_door() -> void:
	_leaving = false
	var door := terrarium.map.anchor(terrarium.map.entrance)
	walk_to(door, queue_redraw)


## Head for the dock and board the bus.
func leave() -> void:
	if _leaving:
		return
	_leaving = true
	_timer.stop()
	var door := terrarium.map.anchor(Visits.door_cell())
	walk_to(door, _board)


func _board() -> void:
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.4)
	tw.finished.connect(remove)


func remove() -> void:
	left.emit(self)
	queue_free()


func _begin_wait(game_seconds: float) -> void:
	_moving = false
	_timer.start(maxf(0.05, game_seconds / TimeSystem.speed()))
	queue_redraw()


func _on_wait_done() -> void:
	if role == Role.CANDIDATE or _leaving:
		return
	if role == Role.RESIDENT:
		_resident_step()
		return
	var walk := terrarium.map.walkable_cells()
	if walk.is_empty():
		_begin_wait(4.0)
		return
	var c: Vector2i = walk[randi_range(0, walk.size() - 1)]
	walk_to(terrarium.map.anchor(c), func() -> void: _begin_wait(randf_range(3.0, 9.0)))


# ------------------------------------------------------------------ a resident's day

func _data() -> Dictionary:
	return Residents.archetype(archetype)


func _speed() -> float:
	return float(_data().get("speed", Tuning.VISITOR_SPEED))


func _is_active() -> bool:
	match str(_data().get("active", "any")):
		"day":
			return not TimeSystem.is_night()
		"night":
			return TimeSystem.is_night()
	return true


## Chooses what to do next: rest by the door outside active hours, otherwise a weighted activity.
func _resident_step() -> void:
	_resting = false
	if not _is_active():
		_resting = true
		_status = "Asleep"
		var door := terrarium.map.anchor(terrarium.map.entrance) if terrarium.map.entrance != IslandMap.NO_CELL \
			else position
		walk_to(door, func() -> void: _begin_wait(randf_range(20.0, 40.0)))
		return
	var acts: Array = _data().get("activities", [])
	var total := 0.0
	for a in acts:
		total += float(a.get("weight", 1.0))
	var pick: Dictionary = {"type": "idle"}
	var r := randf() * total
	for a in acts:
		r -= float(a.get("weight", 1.0))
		if r <= 0.0:
			pick = a
			break
	_status = str(pick.get("status", ""))
	var map := terrarium.map
	var linger := func() -> void: _begin_wait(randf_range(6.0, 14.0))
	match str(pick.get("type", "idle")):
		"wander":
			var walk := map.walkable_cells()
			if walk.is_empty():
				_begin_wait(5.0)
				return
			var c: Vector2i = walk[randi_range(0, walk.size() - 1)]
			walk_to(map.anchor(c), func() -> void: _begin_wait(randf_range(3.0, 8.0)))
		"tend":
			var plants := terrarium.plants.values()
			if plants.is_empty():
				_begin_wait(randf_range(4.0, 9.0))
				return
			var p: Node2D = plants.pick_random()
			var beside := map.nearest_walkable(p.cell + Vector2i(0, 1))
			if beside == IslandMap.NO_CELL:
				_begin_wait(5.0)
				return
			walk_to(map.anchor(beside), linger)
		"dock":
			if map.pier_cell == IslandMap.NO_CELL:
				_begin_wait(5.0)
				return
			walk_to(map.anchor(Visits.door_cell()), func() -> void: _begin_wait(randf_range(20.0, 45.0)))
		"door":
			if map.entrance == IslandMap.NO_CELL:
				_begin_wait(5.0)
				return
			walk_to(map.anchor(map.entrance), linger)
		_:
			_begin_wait(randf_range(6.0, 16.0))


func _process(delta: float) -> void:
	_t += delta
	if not _moving:
		set_process(false)
		return
	var to := _target - position
	var step := _speed() * TimeSystem.game_delta
	if to.length() <= step:
		position = _target
		cell = terrarium.pos_to_cell(position)
		_path.remove_at(0)
		if _path.is_empty():
			_moving = false
			set_process(false)
			queue_redraw()
			if _then.is_valid():
				var cb := _then
				_then = Callable()
				cb.call()
			return
		_target = _path[0]
	else:
		position += to.normalized() * step
		cell = terrarium.pos_to_cell(position)
		if absf(to.x) > 1.0:
			_facing = signf(to.x)
	queue_redraw()


# ------------------------------------------------------------------ clicks, info, saving

func hit_test(local_pos: Vector2) -> bool:
	return Rect2(position + Vector2(-8, -30), Vector2(16, 34)).has_point(local_pos)


func clicked() -> void:
	if role == Role.CANDIDATE:
		Visits.candidate_clicked.emit(self)
	else:
		react()


func react() -> void:
	terrarium.spawn_fx("heart", position + Vector2(0, -20))


func status_text() -> String:
	match role:
		Role.CANDIDATE:
			return "%s would like to move in. Click to answer." % display_name
		Role.RESIDENT:
			var s := _status if _status != "" else "Relaxing"
			return "%s the %s: %s" % [display_name, kind_label().to_lower(), s]
	return "%s is visiting." % display_name


func get_state() -> Dictionary:
	return {"id": resident_id, "name": display_name, "hue": hue, "archetype": archetype,
		"x": position.x, "y": position.y}


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	var step := int(_t * 6.0) % 2 if _moving else 0
	var f := _facing
	if Art.draw_variant(self, "visitors.walker", step, Vector2.ZERO, f < 0.0, Color.from_hsv(hue, 0.25, 1.0)):
		pass
	else:
		_placeholder(step, f)
	if role == Role.CANDIDATE:
		# A speech bubble with "!" so the one waiting person is easy to spot.
		draw_circle(Vector2(0, -36), 5.5, Color.WHITE)
		draw_line(Vector2(0, -39), Vector2(0, -36), Color(0.85, 0.2, 0.2), 2.0)
		draw_line(Vector2(0, -34), Vector2(0, -33), Color(0.85, 0.2, 0.2), 2.0)
	elif _resting and not _moving:
		draw_string(ThemeDB.fallback_font, Vector2(5, -30), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1, 1, 1, 0.9))


func _placeholder(step: int, f: float) -> void:
	var skin := Color(0.95, 0.8, 0.65)
	var cloth := Color.from_hsv(hue, 0.55, 0.85)
	var dark := cloth.darkened(0.35)
	# Shadow.
	draw_set_transform(Vector2(0, 1), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, 7.0, Color(0, 0, 0, 0.25))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var l := 2.0 if step == 0 else -2.0
	draw_line(Vector2(-2, -8), Vector2(-2 + l * 0.5, 0), dark, 2.0)
	draw_line(Vector2(2, -8), Vector2(2 - l * 0.5, 0), dark, 2.0)
	draw_rect(Rect2(-5, -20, 10, 13), cloth)
	draw_circle(Vector2(0, -24), 5.0, skin)
	draw_rect(Rect2(-5, -30, 10, 4), dark)  # hat
	draw_circle(Vector2(2.0 * f, -24), 0.8, Color(0.1, 0.1, 0.12))
	# What sets each archetype apart, so they can be told apart at a glance.
	if role == Role.RESIDENT:
		match archetype:
			"gardener":
				draw_rect(Rect2(-8, -27, 16, 2), Color(0.85, 0.75, 0.4))  # wide straw brim
			"angler":
				draw_line(Vector2(4.0 * f, -16), Vector2(12.0 * f, -30), Color(0.45, 0.32, 0.2), 1.0)  # rod
			"night_owl":
				draw_circle(Vector2(0, -14), 1.5, Color(1, 0.95, 0.6))  # a little moon on the cloak
