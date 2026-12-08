class_name Person
extends Resident
## A person from the bus. Role VISITOR walks around for a while and goes back to the bus; the one
## CANDIDATE waits at the home's door to be welcomed; a RESIDENT lives on the island and spends their
## days on their job and activities (content/residents/: residents.json, jobs.json, activities.json).
##
## Stands still on a timer (no per-frame cost) and only runs _process while walking.

signal left(v: Person)  # boarded the bus (or was removed): the Visits system forgets it

enum Role { VISITOR, CANDIDATE, RESIDENT }

var role := Role.VISITOR
var hue := 0.5
## Which character sheet this person uses ("" = the code-drawn placeholder). See Residents.looks().
var look := ""
## No longer counted down: visitors stay until the evening bus (kept for the code that sends someone away at once).
var stay_left := 60.0
## A resident the player asked to move out; they go when the next bus arrives (Residents.release_asked).
var asked_to_leave := false
## A visitor's type (content/visitors/visitors.json), the coins they came with, whether they are heading for the
## shop window, how many times they found the queue full, and whether they carry a bag from the shop.
var visitor_type := ""
var budget := 0
var shopper := false
var shop_tries := 0
var has_bag := false
var _force_other := false  # showing the "other" frame for a moment (buying, shrugging)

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
var _activity := ""  # what a resident is doing: an activity id, "job" or "rest"
var _anim_slot := "idle"  # which standing sheet to show: "idle" (animated) or "other" (the sit / rest frame)
var _after_wait := Callable()  # runs when the current wait ends (end of a job cycle, coming out of the building)
var _inside := false  # indoors: invisible, cannot be clicked
var _fade: Tween
## 0..1, drifts back to 0.5; clicks cheer a resident up. Tilts what they choose to do (Tuning.MOOD_*).
var mood := 0.5
var _mood_at := 0.0
var _shown_frame := -1  # art frame last drawn (a standing person repaints only when it changes)
var _anim_timer: Timer


func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_wait_done)
	add_child(_timer)
	set_process(false)
	TimeSystem.period_changed.connect(_on_period)
	_anim_timer = Timer.new()
	_anim_timer.wait_time = 0.25
	_anim_timer.autostart = true
	_anim_timer.timeout.connect(_on_anim_tick)
	add_child(_anim_timer)
	Art.reloaded.connect(queue_redraw)
	cell = terrarium.pos_to_cell(position)
	queue_redraw()


## Dawn, dusk and nightfall change what a resident should be doing: drop the current plan and choose again.
func _on_period(_period: int) -> void:
	if role != Role.RESIDENT or _leaving:
		return
	_timer.stop()
	_moving = false
	_then = Callable()
	_after_wait = Callable()
	_path = PackedVector2Array()
	_end_inside()
	_resident_step()


func _exit_tree() -> void:
	if role != Role.RESIDENT:
		Shop.forget(self)
	if role == Role.RESIDENT:
		Residents.set_on_duty(self, 0.0)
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


## Stand about for `game_seconds` somewhere else, then call `then` (a visitor who must wait to try the shop again).
func wander_then(game_seconds: float, then: Callable) -> void:
	var walk := terrarium.map.walkable_cells()
	var arrive := func() -> void:
		_after_wait = then
		_begin_wait(game_seconds)
	if walk.is_empty():
		arrive.call()
		return
	var c: Vector2i = walk[randi_range(0, walk.size() - 1)]
	walk_to(terrarium.map.anchor(c), arrive)


## A shrug (the shop has nothing to sell): a "?" over their head and the "other" frame, then `then`.
func shrug(then: Callable) -> void:
	_force_other = true
	queue_redraw()
	terrarium.spawn_fx("shrug", position + Vector2(0, -18))
	_after_wait = func() -> void:
		_force_other = false
		queue_redraw()
		then.call()
	_begin_wait(Tuning.SHRUG_SECONDS)


## At the counter: face the window and play the buy pose for `game_seconds`, then `done`.
func begin_buying(game_seconds: float, done: Callable) -> void:
	_facing = 1.0  # the window is north of the serving spot, up and to the right on screen
	_force_other = true
	queue_redraw()
	_after_wait = func() -> void:
		_force_other = false
		queue_redraw()
		done.call()
	_begin_wait(game_seconds)


## Done at the shop (bought, gave up or nothing to buy): wander about like any visitor until it is time to go.
func finish_shopping() -> void:
	shopper = false
	_force_other = false
	start_wandering()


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
	_after_wait = Callable()
	_force_other = false
	Shop.forget(self)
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
	if _after_wait.is_valid():
		var cb := _after_wait
		_after_wait = Callable()
		cb.call()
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
# A resident's day: outside their working hours (chronotype) they rest by the door. Otherwise they choose,
# again and again, between one JOB cycle (resident-specific: jobs.json) and one ACTIVITY (anyone can do
# them: activities.json), by Tuning.WORK_SHARE_*. Nothing here runs per frame: each step ends with a wait
# or a walk, and the next step starts from that event.

func _data() -> Dictionary:
	return Residents.archetype(archetype)


func _speed() -> float:
	return float(_data().get("speed", Tuning.VISITOR_SPEED))


## Working hours follow the chronotype: "day" people are up by day, "night" people by night, "any" always.
func _is_active() -> bool:
	match str(_data().get("chronotype", "any")):
		"day":
			return not TimeSystem.is_night()
		"night":
			return TimeSystem.is_night()
	return true


## Mood drifts back towards 0.5 (worked out when asked, not per frame).
func _current_mood() -> float:
	var now := Time.get_ticks_msec() * 0.001
	mood = move_toward(mood, 0.5, Tuning.PERSON_MOOD_DRIFT * (now - _mood_at))
	_mood_at = now
	return mood


## Chance that the next thing is a job cycle: base x time of day x mood (a happy resident works a bit more).
func _work_share() -> float:
	var s := Tuning.WORK_SHARE_BASE * Tuning.WORK_SHARE_PERIOD[TimeSystem.period()] * (0.7 + 0.6 * _current_mood())
	return clampf(s, 0.1, 0.9)


func _resident_step() -> void:
	Residents.set_on_duty(self, 0.0)
	_resting = false
	_anim_slot = "idle"
	var job := Residents.job_for(archetype)
	var next: Callable
	var working := false
	if not _is_active():
		next = _start_rest
	else:
		# The cat's job is run by her own code ("driver"). A resource job waits while the store is full; a
		# service job never does.
		var can_work := not job.is_empty() and str(job.get("driver", "")) == "" \
			and (str(job.get("kind", "")) == "service" or not Residents.resource_jobs_paused())
		working = can_work and randf() < _work_share()
		if working:
			next = _start_job_cycle.bind(job)
		else:
			next = func() -> void: _start_activity(_pick_activity())
	# REST RULE: whoever is about to stop working (rest, an activity) hands in what they carry first. Another
	# cycle of the job only needs a delivery when one more yield would not fit in their hands. If the store
	# has no room they keep it and carry on regardless (they hand it in once there is space).
	var must_deliver := carry > 0 and (not working or carry + job_yield() > carry_capacity())
	if must_deliver and Economy.space() > 0:
		_deliver(next)
	else:
		next.call()


func _start_rest() -> void:
	_resting = true
	_status = "Asleep"
	_activity = "rest"
	_anim_slot = "other"
	var door := terrarium.map.anchor(terrarium.map.entrance) if terrarium.map.entrance != IslandMap.NO_CELL \
		else position
	walk_to(door, func() -> void: _begin_wait(randf_range(20.0, 40.0)))


## The hand-off: walk to the delivery point (the cell in front of the door), stand there for a moment, put
## what fits into the store, then carry on with `then`. Nobody goes inside.
func _deliver(then: Callable) -> void:
	_activity = "deliver"
	_status = "Delivering %d %s" % [carry, Tuning.UNIT_NAME]
	_anim_slot = "idle"
	var hand_in := func() -> void:
		_after_wait = func() -> void:
			hand_over()
			then.call()
		_begin_wait(Tuning.DELIVERY_SECONDS)
	if terrarium.map.entrance != IslandMap.NO_CELL:
		walk_to(terrarium.map.anchor(terrarium.map.entrance), hand_in)
	else:
		hand_in.call()


## One job cycle: walk to the job's spot, work there for the cycle time, hand in the yield (resource jobs).
## A service worker counts towards the island appeal for the whole cycle.
func _start_job_cycle(job: Dictionary) -> void:
	_activity = "job"
	_status = str(job.get("status", "Working"))
	_anim_slot = str(job.get("anim", "idle"))
	if str(job.get("kind", "")) == "service":
		Residents.set_on_duty(self, float(job.get("appeal", 1.0)))
	var cyc: Array = job.get("cycle", [10, 20])
	var dur := randf_range(float(cyc[0]), float(cyc[1]))
	_go_to_spot(str(job.get("spot", "anywhere")), func() -> void:
		_after_wait = _finish_cycle.bind(job)
		_begin_wait(dur))


func _finish_cycle(job: Dictionary) -> void:
	if str(job.get("kind", "")) == "resource":
		Residents.produce(self, int(job.get("yield", 1)))
	_resident_step()


## An activity id from this resident's preferences, weighted by preference x time-of-day suitability x
## mood (happy: lively activities, low: calm ones). "idle" if nothing fits.
func _pick_activity() -> String:
	var prefs: Dictionary = _data().get("activities", {})
	var period := TimeSystem.period()
	var m := _current_mood()
	var weights := {}
	var total := 0.0
	for id in prefs:
		var a := Residents.activity(str(id))
		if a.is_empty():
			continue
		var w := float(prefs[id]) * Residents.suitability(a, period)
		w *= maxf(0.1, 1.0 + (m - 0.5) * (float(a.get("energy", 0.5)) - 0.5) * 2.0 * Tuning.MOOD_ACTIVITY_EFFECT)
		if w > 0.0:
			weights[str(id)] = w
			total += w
	if total <= 0.0:
		return "idle"
	var r := randf() * total
	for id in weights:
		r -= float(weights[id])
		if r <= 0.0:
			return str(id)
	return "idle"


func _start_activity(id: String) -> void:
	var a := Residents.activity(id)
	_activity = id
	_status = str(a.get("status", id.capitalize()))
	_anim_slot = str(a.get("anim", "idle"))
	var d: Array = a.get("duration", [6, 14])
	var dur := randf_range(float(d[0]), float(d[1]))
	if str(a.get("place", "outdoor")) == "indoor":
		_go_to_spot("door", func() -> void: _enter_building(dur))
	else:
		_go_to_spot(str(a.get("spot", "anywhere")), func() -> void: _begin_wait(dur))


## Walks to a kind of place and calls `then` on arrival. A kind the island does not have (no plants, no
## dock) falls back to a random walkable cell.
func _go_to_spot(spot: String, then: Callable) -> void:
	var map := terrarium.map
	match spot:
		"here":
			then.call()
		"plant":
			var plants := terrarium.plants.values()
			if not plants.is_empty():
				var p: Node2D = plants.pick_random()
				var beside := map.nearest_walkable(p.cell + Vector2i(0, 1))
				if beside != IslandMap.NO_CELL:
					walk_to(map.anchor(beside), then)
					return
			_go_to_spot("anywhere", then)
		"dock":
			if map.pier_cell != IslandMap.NO_CELL:
				walk_to(map.anchor(Visits.door_cell()), then)
				return
			_go_to_spot("anywhere", then)
		"door":
			if map.entrance != IslandMap.NO_CELL:
				walk_to(map.anchor(map.entrance), then)
				return
			_go_to_spot("anywhere", then)
		"edge":
			if not map.fish_spots.is_empty():
				var s: Dictionary = map.fish_spots.pick_random()
				var f := float(s["facing"])
				walk_to(s["pos"], func() -> void:
					_facing = f
					then.call())
				return
			_go_to_spot("anywhere", then)
		_:
			var walk := map.walkable_cells()
			if walk.is_empty():
				then.call()
				return
			var c: Vector2i = walk[randi_range(0, walk.size() - 1)]
			walk_to(map.anchor(c), then)


## Indoor activities: at the door the resident fades out ("goes in"), is out of sight for `dur` game
## seconds, then comes back out. Nothing is simulated inside.
func _enter_building(dur: float) -> void:
	_fade_to(0.0, func() -> void:
		_inside = true
		visible = false
		_after_wait = _leave_building
		_begin_wait(dur))


func _leave_building() -> void:
	_inside = false
	visible = true
	_fade_to(1.0, Callable())
	_begin_wait(0.5)  # a moment at the door, then the next thing


func _fade_to(alpha: float, done: Callable) -> void:
	if _fade != null:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", alpha, Tuning.INDOOR_FADE)
	if done.is_valid():
		_fade.finished.connect(done)


## A period change cut an indoor stay short (or any fade): back outside, fully visible.
func _end_inside() -> void:
	if _fade != null:
		_fade.kill()
		_fade = null
	_inside = false
	visible = true
	modulate.a = 1.0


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
	if _inside:
		return false
	var sh: Art.Sheet = Art.sheet("people.%s.idle" % look) if look != "" else null
	if sh != null:
		var k := float(sh.scale)
		return Rect2(position - sh.pivot * k, Vector2(sh.frame) * k).has_point(local_pos)
	return Rect2(position + Vector2(-8, -30), Vector2(16, 34)).has_point(local_pos)


func clicked() -> void:
	if role == Role.CANDIDATE:
		Visits.candidate_clicked.emit(self)
	else:
		react()


func react() -> void:
	mood = minf(1.0, _current_mood() + Tuning.PERSON_MOOD_PER_CLICK)
	terrarium.spawn_fx("heart", position + Vector2(0, -20))


func status_text() -> String:
	match role:
		Role.CANDIDATE:
			return "%s would like to move in. Click to answer." % display_name
		Role.RESIDENT:
			var s := _status if _status != "" else "Relaxing"
			return "%s the %s: %s%s" % [display_name, kind_label().to_lower(), s, carry_text()]
	var kind := Shop.type_name(visitor_type).to_lower() if visitor_type != "" else "visitor"
	return "%s the %s is visiting%s." % [display_name, kind, " (with a bag)" if has_bag else ""]


func get_state() -> Dictionary:
	return {"id": resident_id, "name": display_name, "hue": hue, "archetype": archetype, "look": look,
		"x": position.x, "y": position.y, "carry": carry, "leaving": asked_to_leave}


# ------------------------------------------------------------------ drawing

## Art sheet id for what the person is doing now ("" = no art for this look): walking, standing about,
## or (resting, tending a plant, sitting at the dock) the single "other" frame.
func _sheet_id() -> String:
	if look == "":
		return ""
	var kind := "idle"
	if _moving:
		kind = "walk"
	elif _force_other or (role == Role.RESIDENT and (_resting or _anim_slot == "other")):
		kind = "other"
	return "people.%s.%s" % [look, kind]


## A standing person with an animated idle repaints only when the frame actually changes (and never
## when Motion is Off).
func _on_anim_tick() -> void:
	if _moving or Settings.motion >= 2:
		return
	var sh: Art.Sheet = Art.sheet(_sheet_id()) if look != "" else null
	if sh != null and sh.count > 1 and sh.fps > 0.0 and sh.frame_at(Time.get_ticks_msec() * 0.001) != _shown_frame:
		queue_redraw()


func _draw() -> void:
	var step := int(_t * 6.0) % 2 if _moving else 0
	var f := _facing
	var id := _sheet_id()
	var sh: Art.Sheet = Art.sheet(id) if id != "" else null
	if sh != null:
		var frame := 0 if (Settings.motion >= 2 and not _moving) else sh.frame_at(Time.get_ticks_msec() * 0.001)
		_shown_frame = frame
		Art.draw(self, id, frame, Vector2.ZERO, f < 0.0)
	else:
		_placeholder(step, f)
	_draw_carry_prop(f)
	_draw_bag(f)
	if role == Role.CANDIDATE:
		# A speech bubble with "!" so the one waiting person is easy to spot.
		var top := (-float(sh.frame.y) * float(sh.scale) - 8.0) if sh != null else -36.0
		draw_circle(Vector2(0, top), 5.5, Color.WHITE)
		draw_line(Vector2(0, top - 3), Vector2(0, top), Color(0.85, 0.2, 0.2), 2.0)
		draw_line(Vector2(0, top + 2), Vector2(0, top + 3), Color(0.85, 0.2, 0.2), 2.0)
	elif _resting and not _moving:
		draw_string(ThemeDB.fallback_font, Vector2(6, (-float(sh.frame.y) * float(sh.scale) - 2.0) if sh != null else -30.0), "z",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1, 1, 1, 0.9))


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


## The bag from the shop (visitors who bought something). Art id "props.bag" (pivot at the bag's bottom
## centre) if drawn, else a small paper-bag placeholder in the same hand position as the carry prop.
func _draw_bag(face: float) -> void:
	if not has_bag:
		return
	var at := Vector2(Tuning.CARRY_PROP_OFFSET.x * face, Tuning.CARRY_PROP_OFFSET.y)
	if Art.draw(self, "props.bag", 0, at, face < 0.0):
		return
	draw_rect(Rect2(at + Vector2(-2, -5), Vector2(4, 5)), Color(0.93, 0.88, 0.76))
	draw_rect(Rect2(at + Vector2(-2, -5), Vector2(4, 1)), Color(0.75, 0.68, 0.55))
