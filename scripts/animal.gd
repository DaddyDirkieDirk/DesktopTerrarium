class_name Animal
extends Node2D
## One animal that lives at a home object (a chicken at its coop). Not a resident: no job, no housing, not counted towards the
## resident cap. Defined in content/creatures/creatures.json. The manager is the Animals autoload.
##
## A minimal state machine driven by timers, never per frame while it stands: every few game seconds it decides to wander, stand
## about or peck; at its own bedtime (base time plus a stored offset) it walks to the home and goes inside, where it is hidden
## with no collision and no pathfinding, and it comes out at its wake time. Only walking runs _process.

var terrarium: Terrarium
var kind := "chicken"
var home  # a Worksite (chickens at their coop) or the animal house's PlacedObject (pets, scripts/pet.gd)
var cell := Vector2i.ZERO
## Own sleep offsets in clock minutes (rolled once, saved).
var bed_offset := 0.0
var wake_offset := 0.0
## In the home: hidden, cannot be clicked, no path.
var inside := false

var _path := PackedVector2Array()
var _target := Vector2.ZERO
var _moving := false
var _then := Callable()
var _homing := false  # on the way to bed
var _pecking := false
var _facing := 1.0
var _t := randf() * 10.0
var _react_until := 0
var _shown_frame := -1
var _timer: Timer
var _sched: Timer
var _anim_timer: Timer


func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_decide)
	add_child(_timer)
	_sched = Timer.new()
	_sched.one_shot = true
	_sched.timeout.connect(_on_sched)
	add_child(_sched)
	_anim_timer = Timer.new()
	_anim_timer.wait_time = 0.25
	_anim_timer.autostart = not inside
	_anim_timer.timeout.connect(_on_anim_tick)
	add_child(_anim_timer)
	TimeSystem.clock_jumped.connect(_on_sched)
	TimeSystem.speed_changed.connect(_schedule_next)
	Settings.changed.connect(_schedule_next)
	Art.reloaded.connect(queue_redraw)
	set_process(false)
	cell = terrarium.pos_to_cell(position)
	_schedule_next()
	visible = not inside
	if not inside:
		_think(randf_range(0.5, 3.0))


func _def() -> Dictionary:
	return Animals.def(kind)


func _exit_tree() -> void:
	if inside and home != null:
		inside = false
		Animals.notify(home)


# ------------------------------------------------------------------ sleep

func _sleep_cfg() -> Dictionary:
	return _def().get("sleep", {"bed": 19.0, "wake": 5.5})


func _bed_fraction() -> float:
	return Schedule.at(float(_sleep_cfg().get("bed", 19.0)), bed_offset)


func _wake_fraction() -> float:
	return Schedule.at(float(_sleep_cfg().get("wake", 5.5)), wake_offset)


func asleep_by_clock() -> bool:
	return Schedule.asleep_between(TimeSystem.day_fraction, _bed_fraction(), _wake_fraction())


## One timer for the next bed or wake time; set again when the clock jumps or changes speed.
func _schedule_next() -> void:
	if _sched == null or not is_inside_tree():
		return
	_sched.start(clampf(TimeSystem.real_seconds_until(_wake_fraction() if asleep_by_clock() else _bed_fraction()), 0.5, 90000.0))


func _on_sched() -> void:
	if asleep_by_clock():
		if not inside and not _homing:
			_go_home()
	elif inside:
		_leave_home()
	_schedule_next()


func _home_live() -> bool:
	return home != null and Worksites.is_live(home)


## Bedtime: walk to the home's door and go in. Without a way there they simply go in.
func _go_home() -> void:
	_homing = true
	_timer.stop()
	_pecking = false
	_moving = false
	_path = PackedVector2Array()
	var door := Animals.door_cell(home)
	if door == IslandMap.NO_CELL or not _home_live():
		_enter_home()
		return
	if cell == door:
		_enter_home()
		return
	var p := Animals.path(cell, door)
	if p.is_empty():
		_enter_home()
		return
	_walk(p, _enter_home)


func _enter_home() -> void:
	_homing = false
	inside = true
	visible = false
	_moving = false
	_path = PackedVector2Array()
	_timer.stop()
	_anim_timer.stop()
	set_process(false)
	if home != null:
		Animals.notify(home)


func _leave_home() -> void:
	var door := Animals.door_cell(home) if home != null else IslandMap.NO_CELL
	if door != IslandMap.NO_CELL:
		position = terrarium.map.anchor(door)
		cell = door
	inside = false
	_homing = false
	visible = true
	_anim_timer.start()
	queue_redraw()
	if home != null:
		Animals.notify(home)
	_think(randf_range(0.5, 2.5))


## On launch (or after the clock moved while the game was closed): in bed or out as the clock says, with no walk simulated.
func place_by_clock() -> void:
	var asleep := asleep_by_clock()
	if asleep and not inside:
		var door := Animals.door_cell(home) if home != null else IslandMap.NO_CELL
		if door != IslandMap.NO_CELL:
			position = terrarium.map.anchor(door)
			cell = door
		_enter_home()
	elif not asleep and inside:
		_leave_home()
	_schedule_next()


## Debug: bedtime or wake time now.
func debug_bed() -> void:
	if not inside and not _homing:
		_go_home()


func debug_wake() -> void:
	if inside:
		_leave_home()
	elif _homing:
		_homing = false
		_moving = false
		_path = PackedVector2Array()
		_think(1.0)


# ------------------------------------------------------------------ decisions

func _think(game_seconds: float) -> void:
	_timer.start(maxf(0.05, game_seconds / TimeSystem.speed()))


func _on_decide() -> void:
	if inside or _homing:
		return
	_pecking = false
	if asleep_by_clock():
		_go_home()
		return
	var w: Dictionary = _def().get("weights", {"wander": 3, "idle": 3, "peck": 4})
	var total := 0.0
	for k in w:
		total += float(w[k])
	var r := randf() * total
	var pick := "idle"
	for k in w:
		r -= float(w[k])
		if r <= 0.0:
			pick = str(k)
			break
	var gap: Array = _def().get("decide", [3, 8])
	match pick:
		"wander":
			var c := Animals.pick_stop(cell, int(_def().get("wander_radius", 4)))
			var p := Animals.path(cell, c) if c != IslandMap.NO_CELL else PackedVector2Array()
			if p.is_empty():
				_think(randf_range(float(gap[0]), float(gap[1])))
			else:
				_walk(p, func() -> void: _think(randf_range(float(gap[0]) * 0.3, float(gap[1]) * 0.5)))
		"peck":
			_pecking = true
			queue_redraw()
			var ps: Array = _def().get("peck_seconds", [1.5, 3.5])
			_think(randf_range(float(ps[0]), float(ps[1])))
		_:
			queue_redraw()
			_think(randf_range(float(gap[0]), float(gap[1])))


func _walk(points: PackedVector2Array, then: Callable) -> void:
	_then = then
	_path = points.duplicate()  # packed arrays are passed by reference: never consume the cached path itself
	_target = _path[0]
	_moving = true
	_pecking = false
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	if not _moving:
		set_process(false)
		return
	var to := _target - position
	var step := float(_def().get("speed", 14.0)) * TimeSystem.game_delta
	if to.length() <= step:
		position = _target
		cell = terrarium.pos_to_cell(position)
		if _path.is_empty():
			push_warning("animal path empty: homing=%s inside=%s queued=%s tree=%s" % [_homing, inside, is_queued_for_deletion(), is_inside_tree()])
			_moving = false
			return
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
		if absf(to.x) > 0.5:
			_facing = signf(to.x)
	queue_redraw()


# ------------------------------------------------------------------ clicks

func hit_test(local_pos: Vector2) -> bool:
	if inside:
		return false
	var sh := _sheet("idle")
	if sh != null:
		var k := float(sh.scale)
		return Rect2(position - sh.pivot * k, Vector2(sh.frame) * k).has_point(local_pos)
	return Rect2(position + Vector2(-6, -12), Vector2(12, 14)).has_point(local_pos)


func clicked() -> void:
	_react_until = Time.get_ticks_msec() + 1200
	queue_redraw()
	get_tree().create_timer(1.25).timeout.connect(queue_redraw)
	Sfx.play(str(_def().get("react_sound", "")))
	Animals.clucked.emit(self)


func status_text() -> String:
	var what := "pecking about" if _pecking else ("heading home" if _homing else ("walking" if _moving else "standing about"))
	return "%s - %s. Click to say hi." % [str(_def().get("name", kind.capitalize())), what]


# ------------------------------------------------------------------ drawing

func _slot() -> String:
	if _moving:
		return "walk"
	if Time.get_ticks_msec() < _react_until:
		return "react"
	if _pecking:
		return "peck"
	return "idle"


## The art sheet for a slot; a slot without art falls back to idle.
func _sheet(slot: String) -> Art.Sheet:
	var art: Dictionary = _def().get("art", {})
	var id := str(art.get(slot, ""))
	var sh: Art.Sheet = Art.sheet(id) if id != "" else null
	if sh == null and slot != "idle":
		id = str(art.get("idle", ""))
		sh = Art.sheet(id) if id != "" else null
	return sh


func _sheet_id(slot: String) -> String:
	var art: Dictionary = _def().get("art", {})
	var id := str(art.get(slot, ""))
	if id == "" or Art.sheet(id) == null:
		id = str(art.get("idle", ""))
	return id


func _on_anim_tick() -> void:
	if _moving or inside or Settings.motion >= 2:
		return
	var sh := _sheet(_slot())
	if sh != null and sh.count > 1 and sh.fps > 0.0 and sh.frame_at(Time.get_ticks_msec() * 0.001) != _shown_frame:
		queue_redraw()


func _draw() -> void:
	var slot := _slot()
	var sh := _sheet(slot)
	if sh != null:
		var frame := 0 if (Settings.motion >= 2 and not _moving) else sh.frame_at(Time.get_ticks_msec() * 0.001)
		_shown_frame = frame
		Art.draw(self, _sheet_id(slot), frame, Vector2.ZERO, _facing < 0.0)
		return
	_placeholder(slot)


## No art yet: a small white hen drawn in code.
func _placeholder(slot: String) -> void:
	var f := _facing
	var bob := float(int(_t * 6.0) % 2) if _moving else 0.0
	draw_set_transform(Vector2(0, 1), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, 5.0, Color(0, 0, 0, 0.22))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_line(Vector2(-1, -3), Vector2(-1, 0), Color(0.9, 0.6, 0.2), 1.0)
	draw_line(Vector2(2, -3), Vector2(2, 0), Color(0.9, 0.6, 0.2), 1.0)
	draw_circle(Vector2(0, -6.0 - bob), 4.0, Color(0.97, 0.97, 0.94))
	var head := Vector2(4.0 * f, -9.0 - bob + (4.0 if slot == "peck" else 0.0))
	draw_circle(head, 2.2, Color(0.97, 0.97, 0.94))
	draw_rect(Rect2(head + Vector2(-0.5, -3.2), Vector2(1.5, 1.5)), Color(0.85, 0.2, 0.2))
	draw_rect(Rect2(head + Vector2(1.5 * f - (0.5 if f > 0 else 1.5), 0), Vector2(2, 1)), Color(0.95, 0.65, 0.15))
	draw_rect(Rect2(head + Vector2(0.5 * f, -0.5), Vector2(1, 1)), Color(0.1, 0.1, 0.12))
	if slot == "react":
		draw_line(Vector2(-3, -8), Vector2(-5, -11), Color(0.9, 0.9, 0.86), 1.0)


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	return {"kind": kind, "x": position.x, "y": position.y, "inside": inside,
		"bed_offset": bed_offset, "wake_offset": wake_offset}


## Walk once to a spot near `c` (a feeder) if close enough, then carry on as normal.
func come_to(c: Vector2i) -> void:
	if inside or _homing or maxi(absi(cell.x - c.x), absi(cell.y - c.y)) > Tuning.CHICKEN_FEED_RADIUS:
		return
	var stop := Animals.pick_stop(c, 2)
	var p := Animals.path(cell, stop) if stop != IslandMap.NO_CELL else PackedVector2Array()
	if p.is_empty():
		return
	_timer.stop()
	_walk(p, func() -> void: _think(randf_range(2.0, 5.0)))
