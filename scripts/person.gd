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

## THE HOP (character sheets only): a purely visual lift of the sprite while the jump_up / fall_down frames show. The logical position,
## y-sort line and click area never move. `_hop_pending` is set by a finished job cycle and consumed by the next step.
var _hop_active := false
var _hop_off := 0.0  # px the sprite is lifted right now (whole pixels)
var _hop_up := true  # jump_up frame (true) or fall_down frame (false)
var _hop_tween: Tween
var _hop_pending := false
const CATCH_COLOR := Color(0.6, 0.85, 1.0)
var _force_leisure := false  # debug: the next step is an activity, whatever the odds
## The fishing bobber: 1 -> 0 while it bobs just before the catch comes up. `_bite_timer` fires it shortly before the cycle ends.
var _bite_t := 0.0
var _bite_timer: Timer

## SLEEP. A resident sleeps between their bedtime and wake time (Schedule: the chronotype's base times in Tuning.SLEEP_SCHEDULE plus
## these two stored offsets, in clock minutes, plus an optional daily jitter). Bedtime never interrupts: the current action ends,
## `_resident_step` delivers what they carry (the rest rule), and they walk to the door and go in. One timer per resident
## (`_sched`) is set for the next bed or wake time and worked out again when the clock jumps or changes speed; nothing polls.
enum Sleep { AWAKE, GOING_TO_BED, ASLEEP_INSIDE, ASLEEP_OUTSIDE }
var bed_offset := 0.0
var wake_offset := 0.0
var _sleep := Sleep.AWAKE
var _bed_forced := false  # debug: bedtime now, whatever the clock says (cleared on waking)
var _sched: Timer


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
	_sched = Timer.new()
	_sched.one_shot = true
	_sched.timeout.connect(_on_sched)
	add_child(_sched)
	_bite_timer = Timer.new()
	_bite_timer.one_shot = true
	_bite_timer.timeout.connect(_on_bite)
	add_child(_bite_timer)
	TimeSystem.clock_jumped.connect(_on_sched)
	TimeSystem.speed_changed.connect(_schedule_next)
	Settings.changed.connect(_schedule_next)
	Art.reloaded.connect(queue_redraw)
	cell = terrarium.pos_to_cell(position)
	queue_redraw()
	if role == Role.RESIDENT:
		_schedule_next()


## Dawn, dusk and nightfall change what a resident should be doing (the lamps, the activities that suit the hour): drop the
## current plan and choose again. Not someone who is in bed or on their way: the schedule decides about them.
func _on_period(_period: int) -> void:
	if role != Role.RESIDENT or _leaving or _sleep != Sleep.AWAKE:
		return
	_release_job_lantern()
	_release_worksite_task()
	_release_fish_spot()
	_release_target()
	_cancel_hop()
	_timer.stop()
	_moving = false
	_then = Callable()
	_after_wait = Callable()
	_path = PackedVector2Array()
	_end_inside()
	_resident_step()


func _exit_tree() -> void:
	_release_target()
	_release_job_lantern()
	_release_worksite_task()
	_release_fish_spot()
	if _inside:
		_inside = false
		Residents.notify_occupancy()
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


## The would-be resident comes to the door, then wanders the island like a visitor (clickable all the while) until
## they are answered or give up on an evening bus (Visits).
func wait_at_door() -> void:
	_leaving = false
	var door := terrarium.map.anchor(terrarium.map.entrance)
	walk_to(door, func() -> void:
		queue_redraw()
		_begin_wait(randf_range(2.0, 6.0)))


## Head for the dock and board the bus.
func leave() -> void:
	if _leaving:
		return
	_leaving = true
	_timer.stop()
	_cancel_hop()
	if _sleep != Sleep.AWAKE:  # moving out in their sleep: up and out
		_sleep = Sleep.AWAKE
		_resting = false
		_end_inside()
		Residents.notify_occupancy()
	_release_target()
	if role == Role.VISITOR and randf() < Tuning.TRASH_CHANCE:
		terrarium.add_trash(terrarium.pos_to_cell(position))
	_release_job_lantern()
	_release_worksite_task()
	_release_fish_spot()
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
	if _leaving:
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


## Working hours are the hours they are awake: from the wake time to the bedtime (see the SLEEP block above).
func _is_active() -> bool:
	return not _wants_bed()


func _chrono() -> String:
	return str(_data().get("chronotype", "any"))


func _seed_key() -> int:
	return hash([terrarium.island_seed if terrarium != null else 0, resident_id])


## This resident's bed or wake time (a day fraction) on `day`.
func _event_fraction(wake: bool, day: int) -> float:
	if wake:
		return Schedule.wake_fraction(_chrono(), wake_offset, _seed_key(), day)
	return Schedule.bed_fraction(_chrono(), bed_offset, _seed_key(), day)


func bed_time() -> float:
	return _event_fraction(false, TimeSystem.day_count)


func wake_time() -> float:
	return _event_fraction(true, TimeSystem.day_count)


func _asleep_by_clock() -> bool:
	return Schedule.asleep_between(TimeSystem.day_fraction, bed_time(), wake_time())


func _wants_bed() -> bool:
	return _bed_forced or _asleep_by_clock()


## Debug and the rest of the game: where they are in the sleep cycle.
func sleep_state_name() -> String:
	return Sleep.keys()[_sleep]


func is_awake_inside() -> bool:
	return _inside and _sleep != Sleep.ASLEEP_INSIDE


func is_asleep_inside() -> bool:
	return _sleep == Sleep.ASLEEP_INSIDE


## Sets the timer for the next wake time (while asleep by the clock) or bedtime. Runs again when the clock jumps or changes speed.
func _schedule_next() -> void:
	if role != Role.RESIDENT or _sched == null or not is_inside_tree():
		return
	var f := TimeSystem.day_fraction
	var wake := _asleep_by_clock()
	var target := _event_fraction(wake, TimeSystem.day_count)
	if target <= f:
		target = _event_fraction(wake, TimeSystem.day_count + 1)
	_sched.start(clampf(TimeSystem.real_seconds_until(target), 0.5, 90000.0))


## The timer fired, or the clock jumped: wake up if it is time, and set the timer again. Going to bed is not done from
## here (a resident in the middle of something finishes it first): `_resident_step` asks `_wants_bed`.
func _on_sched() -> void:
	if role != Role.RESIDENT or _leaving:
		return
	if not _wants_bed() and _sleep != Sleep.AWAKE:
		_wake_up()
	_schedule_next()


## Bedtime for someone who has just finished an action (and delivered what they carried): go in and sleep. Inside the
## building when they can; when they cannot (an upgrade is under construction, no door, no way to it) they sleep outdoors
## next to the door, as before.
func _start_sleep() -> void:
	_cancel_hop()
	_resting = false
	_activity = "sleep"
	_status = "Heading to bed"
	_anim_slot = "idle"
	_sleep = Sleep.GOING_TO_BED
	if not _can_sleep_inside():
		_sleep_outside()
		return
	var map := terrarium.map
	if cell == map.entrance:
		_fall_asleep_inside()
	else:
		walk_to(map.anchor(map.entrance), _fall_asleep_inside)


func _can_sleep_inside() -> bool:
	var map := terrarium.map
	if Home.building != "" or map.entrance == IslandMap.NO_CELL or map.door_cell == IslandMap.NO_CELL:
		return false
	return cell == map.entrance or not terrarium.find_path(position, map.anchor(map.entrance)).is_empty()


func _fall_asleep_inside() -> void:
	if _sleep != Sleep.GOING_TO_BED:
		return
	_fade_to(0.0, func() -> void:
		if _sleep != Sleep.GOING_TO_BED:
			return
		_sleep = Sleep.ASLEEP_INSIDE
		_inside = true
		visible = false
		_status = "Asleep"
		_timer.stop()
		_after_wait = Callable()
		Residents.notify_occupancy())


func _sleep_outside() -> void:
	_sleep = Sleep.ASLEEP_OUTSIDE
	_resting = true
	_status = "Asleep"
	_activity = "rest"
	_anim_slot = "other"
	var map := terrarium.map
	if map.entrance != IslandMap.NO_CELL:
		walk_to(map.anchor(map.entrance), queue_redraw)
	queue_redraw()


## Wake time: out of the door (or up from where they lie), then the day goes on. Also cancels the walk to bed.
func _wake_up() -> void:
	_bed_forced = false
	var was := _sleep
	if was == Sleep.AWAKE:
		return
	_sleep = Sleep.AWAKE
	_timer.stop()
	_after_wait = Callable()
	if was == Sleep.ASLEEP_INSIDE:
		_leave_building()  # fades in at the door, a moment, then the next thing
	else:
		_moving = false
		_path = PackedVector2Array()
		_then = Callable()
		_end_inside()
		_resident_step()
	Residents.notify_occupancy()


## Debug: bedtime or wake time for this resident right now, whatever the clock says.
func debug_bed() -> void:
	if role != Role.RESIDENT or _leaving or _sleep != Sleep.AWAKE:
		return
	_bed_forced = true
	_cancel_hop()
	_timer.stop()
	_after_wait = Callable()
	_moving = false
	_path = PackedVector2Array()
	_then = Callable()
	_release_job_lantern()
	_release_worksite_task()
	_release_fish_spot()
	_release_target()
	_end_inside()
	_resident_step()


func debug_wake() -> void:
	if role != Role.RESIDENT or _leaving:
		return
	_bed_forced = false
	if _sleep != Sleep.AWAKE:
		_wake_up()
	else:
		_bed_forced = false


## On launch: someone whose bedtime it is is already in bed (no walk there is simulated); everyone else is where the save
## put them. Call after the resident has been created.
func place_by_clock() -> void:
	if role != Role.RESIDENT or _leaving:
		return
	var asleep := _asleep_by_clock()
	if asleep == (_sleep != Sleep.AWAKE):
		return  # already as the clock says (or on the way to bed)
	var map := terrarium.map
	_timer.stop()
	_after_wait = Callable()
	_moving = false
	_path = PackedVector2Array()
	_schedule_next()
	if not asleep:  # up already: at the door, and the day goes on
		_sleep = Sleep.AWAKE
		_resting = false
		_end_inside()
		_begin_wait(randf_range(0.5, 3.0))
		return
	if map.entrance != IslandMap.NO_CELL:
		position = map.anchor(map.entrance)
		cell = map.entrance
	if _can_sleep_inside():
		_sleep = Sleep.ASLEEP_INSIDE
		_inside = true
		visible = false
		modulate.a = 0.0
		_status = "Asleep"
		Residents.notify_occupancy()
	else:
		_sleep_outside()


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
	# A job cycle that just ended asks for a hop, but only if what comes next is a LEISURE ACTIVITY (not bed, not another cycle).
	var hop := _hop_pending
	_hop_pending = false
	var leisure_now := _force_leisure
	_force_leisure = false
	if _wants_bed():
		next = _start_sleep
	else:
		# A resource job waits while the store is full; a service job never does.
		var can_work := not job.is_empty() \
			and (str(job.get("kind", "")) == "service" or not Residents.resource_jobs_paused())
		working = can_work and not leisure_now and randf() < _work_share()
		if working:
			next = _start_job_cycle.bind(job)
		else:
			next = func() -> void: _start_activity(_pick_activity(), hop)
	# REST RULE: whoever is about to stop working (rest, an activity) hands in what they carry first. Another
	# cycle of the job only needs a delivery when one more yield would not fit in their hands. If the store
	# has no room they keep it and carry on regardless (they hand it in once there is space).
	var must_deliver := carry > 0 and (not working or carry + job_yield() > carry_capacity())
	if must_deliver and Economy.space() > 0:
		_deliver(next)
	else:
		next.call()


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
	if str(job.get("spot", "")) == "worksite":
		_start_worksite_cycle()
		return
	if str(job.get("spot", "")) == "fishing":
		_start_fishing()
		return
	_work_prop = str(job.get("prop", ""))
	if str(job.get("spot", "")) in ["weed", "trash"]:
		_start_target_cycle(job, randf_range(float(cyc[0]), float(cyc[1])))
		return
	var dur := randf_range(float(cyc[0]), float(cyc[1]))
	if str(job.get("spot", "")) == "lantern" and terrarium.pick_unlit_lantern(position) != null:
		_lamp_next(job, dur)  # a round: every unlit lantern, one after the other
		return
	_go_to_spot(str(job.get("spot", "anywhere")), func() -> void:
		_after_wait = _finish_cycle.bind(job)
		_begin_wait(dur))


func _finish_cycle(job: Dictionary) -> void:
	_light_job_lantern()
	if str(job.get("kind", "")) == "resource":
		Residents.produce(self, int(job.get("yield", 1)))
	_transition("job_cycle_finished")
	_resident_step()


## A named state transition happened: remember it if it should make the resident hop (the list is in animations.json, `hop_on`).
func _transition(name: String) -> void:
	if name in (CharacterSheets.data().get("hop_on", []) as Array):
		_hop_pending = true


## An activity id from this resident's preferences, weighted by preference x time-of-day suitability x
## mood (happy: lively activities, low: calm ones). "idle" if nothing fits.
func _pick_activity() -> String:
	var prefs: Dictionary = _data().get("activities", {})
	if prefs.is_empty():  # no preferences filled in yet: every activity, equally likely (residents.json explains)
		prefs = {}
		for id in Residents.activities:
			prefs[id] = 1.0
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


## Starts a leisure activity. `hop`: the resident has just finished work, so they hop once (standing up) and then walk to it.
func _start_activity(id: String, hop := false) -> void:
	var a := Residents.activity(id)
	_activity = id
	_status = str(a.get("status", id.capitalize()))
	_anim_slot = str(a.get("anim", "idle"))
	var d: Array = a.get("duration", [6, 14])
	var dur := randf_range(float(d[0]), float(d[1]))
	var go := func() -> void:
		if str(a.get("place", "outdoor")) == "indoor":
			_go_to_spot("door", func() -> void: _enter_building(dur))
		else:
			_go_to_spot(str(a.get("spot", "anywhere")), func() -> void: _begin_wait(dur))
	if hop and _can_hop():
		_play_hop(1, go)
	else:
		go.call()


## Walks to a kind of place and calls `then` on arrival. A kind the island does not have (no weeds, no
## dock) falls back to a random walkable cell.
func _go_to_spot(spot: String, then: Callable) -> void:
	var map := terrarium.map
	match spot:
		"here":
			then.call()
		"lantern":  # nothing to light right now: just stroll about on duty
			_go_to_spot("anywhere", then)
		"door":
			if map.entrance != IslandMap.NO_CELL:
				walk_to(map.anchor(map.entrance), then)
				return
			_go_to_spot("anywhere", then)
		"edge":
			var free_spots: Array[Dictionary] = []
			for fs in map.fish_spots:
				if map.occ.claimed_by(fs["cell"]) == null:
					free_spots.append(fs)
			if not free_spots.is_empty():
				var s: Dictionary = free_spots.pick_random()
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
		Residents.notify_occupancy()
		_begin_wait(dur))


func _leave_building() -> void:
	_inside = false
	visible = true
	_fade_to(1.0, Callable())
	Residents.notify_occupancy()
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
	var was_inside := _inside
	_inside = false
	visible = true
	modulate.a = 1.0
	if was_inside:
		Residents.notify_occupancy()


func _process(delta: float) -> void:
	_t += delta
	if _bite_t > 0.0:
		_bite_t = maxf(0.0, _bite_t - delta / maxf(Tuning.FISH_BITE_SECONDS, 0.1))
		queue_redraw()
	if not _moving:
		if _bite_t <= 0.0:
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
	var sh: Art.Sheet = Art.sheet("people.%s.idle" % look) if look != "" and not _has_character_sheet() else null
	var body := Rect2(position + Vector2(-8, -30), Vector2(16, 34))
	if _has_character_sheet():
		# One 16x16 frame, plus the height of the hop so a jumping resident can still be clicked.
		var pv := CharacterSheets.pivot(_data())
		var fs := CharacterSheets.frame_size()
		body = Rect2(position - pv - Vector2(0, Tuning.HOP_HEIGHT), Vector2(fs) + Vector2(0, Tuning.HOP_HEIGHT))
	elif sh != null:
		var k := float(sh.scale)
		body = Rect2(position - sh.pivot * k, Vector2(sh.frame) * k)
	if role == Role.CANDIDATE:
		# The "!" bubble above the head is part of him: clicking it counts, and so does the gap between it and the head.
		var top := _bubble_top(sh)
		body = body.merge(Rect2(position + Vector2(-8, top - 8.0), Vector2(16, 16)))
	return body.has_point(local_pos)


## Height of the "!" bubble / the sleeping "z" above the feet.
func _bubble_top(sh: Art.Sheet) -> float:
	if _has_character_sheet():
		return -float(CharacterSheets.frame_size().y) - 8.0 - Tuning.HOP_HEIGHT
	return (-float(sh.frame.y) * float(sh.scale) - 8.0) if sh != null else -36.0


func clicked() -> void:
	if role == Role.CANDIDATE:
		Visits.candidate_clicked.emit(self)
	else:
		react()


func react() -> void:
	if _has_character_sheet():
		# Character sheets have no react frames: a couple of hops (the same frames as the work-done hop).
		mood = minf(1.0, _current_mood() + Tuning.PERSON_MOOD_PER_CLICK)
		terrarium.spawn_fx("heart", position + Vector2(0, -20))
		if not _hop_active and _can_hop():
			_play_hop(Tuning.REACT_HOPS)
		return
	_react_until = Time.get_ticks_msec() + 1200
	queue_redraw()
	get_tree().create_timer(1.25).timeout.connect(queue_redraw)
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
		"x": position.x, "y": position.y, "carry": carry, "leaving": asked_to_leave,
		"bed_offset": bed_offset, "wake_offset": wake_offset}


# ------------------------------------------------------------------ drawing

## Art sheet id for what the person is doing now ("" = no art for this look): walking, standing about,
## or (resting, tending a weed, sitting at the dock) the single "other" frame.
func _sheet_id() -> String:
	if look == "":
		return ""
	var kind := "idle"
	if _moving:
		kind = "walk"
	elif Time.get_ticks_msec() < _react_until:
		kind = _slot_or("react", "idle")
	elif _resting and role == Role.RESIDENT:
		kind = _slot_or("sleep", _slot_or("rest", "other"))
	elif _force_other or (role == Role.RESIDENT and _anim_slot in ["other", "lie"]):
		kind = _slot_or("rest", "other") if _anim_slot in ["other", "lie"] and not _force_other else "other"
	elif role == Role.RESIDENT and _anim_slot == "work":
		kind = _slot_or("work", "idle")
	return "people.%s.%s" % [look, kind]


## `slot` if this look has a sheet for it, else `fallback` (so a look with only idle/walk/other still works).
func _slot_or(slot: String, fallback: String) -> String:
	return slot if Art.sheet("people.%s.%s" % [look, slot]) != null else fallback


## What they hold while doing a worksite task (a props.<name> sheet, e.g. the smoker), "" = nothing.
var _work_prop := ""
var _react_until := 0


## A standing person with an animated idle repaints only when the frame actually changes (and never
## when Motion is Off).
func _on_anim_tick() -> void:
	if _moving or Settings.motion >= 2 or _hop_active or _inside:
		return
	if _has_character_sheet():
		var a := _current_anim()
		if int(a.get("count", 1)) > 1 and CharacterSheets.frame_at(a, Time.get_ticks_msec() * 0.001) != _shown_frame:
			queue_redraw()
		return
	var sh: Art.Sheet = Art.sheet(_sheet_id()) if look != "" else null
	if sh != null and sh.count > 1 and sh.fps > 0.0 and sh.frame_at(Time.get_ticks_msec() * 0.001) != _shown_frame:
		queue_redraw()


# ------------------------------------------------------------------ character sheets (art/characters, content/characters/animations.json)

## The sheet this person wears ("" = the old look system / the code placeholder). Set in their residents.json entry.
func _sheet_path() -> String:
	return str(_data().get("sheet", ""))


func _has_character_sheet() -> bool:
	return _sheet_path() != ""


## The shared-map animation to show now. A hop beats everything; then walking; lying (asleep outdoors); a standing pose
## (waiting, shop pose); the job's work animation while they work; sitting for the sit activities; else idle.
func _anim_name() -> String:
	if _hop_active:
		return "jump_up" if _hop_up else "fall_down"
	if _moving:
		return "walk"
	if _resting and role == Role.RESIDENT:
		return "lie"
	if _force_other:
		return "idle"
	if role == Role.RESIDENT:
		if _activity == "job":
			return _work_anim()
		if _anim_slot == "other":
			return "sit"
		if _anim_slot == "lie":
			return "lie"
	return "idle"


## What this resident does while working: their own `work_animation` (residents.json), else the job's (jobs.json), else "job_idle".
func _work_anim() -> String:
	var ch := _data()
	if ch.has("work_animation"):
		return str(ch["work_animation"])
	return str(Residents.job_for(archetype).get("work_animation", "job_idle"))


## The animation actually drawn: the wanted one, or "idle" (warning once per character) if this sheet does not have it.
func _current_anim_name() -> String:
	var n := _anim_name()
	if CharacterSheets.supports(_sheet_path(), n, _data()):
		return n
	CharacterSheets.warn_once("anim:%s:%s" % [archetype, n], "%s has no '%s' animation on %s; showing idle." % [display_name, n, _sheet_path()])
	return "idle"


func _current_anim() -> Dictionary:
	return CharacterSheets.anim(_current_anim_name(), _data())


## Mirror the frame? The frame map says which way the art faces (`faces_right`, per character).
func _flip_for(face: float) -> bool:
	return (face < 0.0) if bool(_data().get("faces_right", true)) else (face > 0.0)


## Where a prop attaches to the current animation (relative to the feet, mirrored by `face`).
func hand_offset(face: float) -> Vector2:
	if _has_character_sheet():
		return CharacterSheets.hand(_current_anim_name(), _data(), face)
	return super.hand_offset(face)


func _draw_character(face: float) -> void:
	var a := _current_anim()
	var frame := int(a.get("first", 0))
	if not _hop_active and not (Settings.motion >= 2 and not _moving):
		frame = CharacterSheets.frame_at(a, Time.get_ticks_msec() * 0.001)
	_shown_frame = frame
	CharacterSheets.draw(self, _sheet_path(), frame, Vector2.ZERO, _flip_for(face), _data())


# ---- the hop

## Whether a hop can play: Motion is not Off (unless Tuning.HOP_IN_REDUCE_MOTION) and the sheet has the jump frames.
func _can_hop() -> bool:
	if not _has_character_sheet() or _inside:
		return false
	if Settings.motion >= 2 and not Tuning.HOP_IN_REDUCE_MOTION:
		return false
	var ch := _data()
	if CharacterSheets.supports(_sheet_path(), "jump_up", ch) and CharacterSheets.supports(_sheet_path(), "fall_down", ch):
		return true
	CharacterSheets.warn_once("hop:" + archetype, "%s has no jump_up / fall_down frames on %s; no hop." % [display_name, _sheet_path()])
	return false


## `count` hops in a row (jump_up frame while rising, fall_down while falling), then `then`. The sprite is lifted in whole pixels;
## position, y-sort and click area stay where they are. One tween, no per-frame polling.
func _play_hop(count: int, then := Callable()) -> void:
	if _hop_tween != null:
		_hop_tween.kill()
	_hop_active = true
	_hop_up = true
	_hop_off = 0.0
	var secs := Tuning.HOP_SECONDS * randf_range(1.0 - Tuning.HOP_VARIATION, 1.0 + Tuning.HOP_VARIATION)
	_hop_tween = create_tween()
	for i in maxi(1, count):
		_hop_tween.tween_method(_hop_step, 0.0, 1.0, secs)
	_hop_tween.finished.connect(func() -> void:
		_end_hop()
		if then.is_valid():
			then.call())
	_hop_step(0.0)


## p = 0..1 through one hop: rising until Tuning.HOP_PEAK, falling after.
func _hop_step(p: float) -> void:
	var peak := clampf(Tuning.HOP_PEAK, 0.1, 0.9)
	var h := sin(p / peak * PI * 0.5) if p < peak else cos((p - peak) / (1.0 - peak) * PI * 0.5)
	var off := roundf(h * Tuning.HOP_HEIGHT)
	var up := p < peak
	if off != _hop_off or up != _hop_up:
		_hop_off = off
		_hop_up = up
		queue_redraw()


func _end_hop() -> void:
	_hop_active = false
	_hop_off = 0.0
	_hop_up = true
	queue_redraw()


## Stops a hop in progress without calling what it was going to do (the resident's plan changed under it).
func _cancel_hop() -> void:
	_hop_pending = false
	if _hop_tween != null:
		_hop_tween.kill()
		_hop_tween = null
	if _hop_active:
		_end_hop()


## Debug: the next step is a leisure activity (with the hop, as after work), whatever the odds. Cuts the current plan short.
func debug_force_leisure() -> void:
	if role != Role.RESIDENT or _leaving or _sleep != Sleep.AWAKE:
		return
	_force_leisure = true
	_hop_pending = true
	_cancel_hop()
	_hop_pending = true
	_timer.stop()
	_after_wait = Callable()
	_moving = false
	_path = PackedVector2Array()
	_then = Callable()
	_release_job_lantern()
	_release_worksite_task()
	_release_fish_spot()
	_release_target()
	_end_inside()
	_resident_step()


# ---- fishing: rod, line, bobber

func _on_bite() -> void:
	if _fish_spot.is_empty():
		return
	_bite_t = 1.0  # the bobber bobs for a moment, then the catch comes up
	set_process(true)


## Where the hook hangs, relative to the feet: straight down from the rod tip (so over the water, off the cliff edge or dock).
func hook_local() -> Vector2:
	var tip := Vector2(Tuning.ROD_TIP.x * _facing, Tuning.ROD_TIP.y)
	var bob := absf(sin(Time.get_ticks_msec() * 0.016)) * 3.0 if _bite_t > 0.0 else 0.0
	return tip + Vector2(0, Tuning.FISH_LINE_LENGTH + roundf(bob))


func _draw_rod(face: float) -> void:
	var hand := hand_offset(face)
	var tip := Vector2(Tuning.ROD_TIP.x * face, Tuning.ROD_TIP.y)
	draw_line(hand, tip, Color(0.45, 0.32, 0.2), 1.0)
	var hook := hook_local()
	hook.x += roundf(sin(Time.get_ticks_msec() * 0.022) * 1.5 * _bite_t) if _bite_t > 0.0 else 0.0
	draw_line(tip, hook, Color(1, 1, 1, 0.8), 1.0)
	draw_circle(Vector2(lerpf(tip.x, hook.x, 0.9), hook.y - 3.0), 1.5, Color(0.92, 0.25, 0.25))  # the bobber
	draw_line(hook, hook + Vector2(0, 2), Color(0.8, 0.8, 0.85), 1.0)


func _draw() -> void:
	var step := int(_t * 6.0) % 2 if _moving else 0
	var f := _facing
	if _has_character_sheet():
		draw_set_transform(Vector2(0, -_hop_off))
		_draw_character(f)
		if not _fish_spot.is_empty() and not _moving and _activity == "job" and not _hop_active:
			_draw_rod(f)
		_draw_carry_prop(f)
		_draw_work_prop(f)
		_draw_bag(f)
		if role == Role.CANDIDATE:
			var ctop := _bubble_top(null) + Tuning.HOP_HEIGHT
			draw_circle(Vector2(0, ctop), 5.5, Color.WHITE)
			draw_line(Vector2(0, ctop - 3), Vector2(0, ctop), Color(0.85, 0.2, 0.2), 2.0)
			draw_line(Vector2(0, ctop + 2), Vector2(0, ctop + 3), Color(0.85, 0.2, 0.2), 2.0)
		return
	var id := _sheet_id()
	var sh: Art.Sheet = Art.sheet(id) if id != "" else null
	if sh != null:
		var frame := 0 if (Settings.motion >= 2 and not _moving) else sh.frame_at(Time.get_ticks_msec() * 0.001)
		_shown_frame = frame
		Art.draw(self, id, frame, Vector2.ZERO, f < 0.0)
	else:
		_placeholder(step, f)
	_draw_carry_prop(f)
	_draw_work_prop(f)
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
	var at := hand_offset(face)
	if Art.draw(self, "props.bag", 0, at, face < 0.0):
		return
	draw_rect(Rect2(at + Vector2(-2, -5), Vector2(4, 5)), Color(0.93, 0.88, 0.76))
	draw_rect(Rect2(at + Vector2(-2, -5), Vector2(4, 1)), Color(0.75, 0.68, 0.55))


## The lantern a lamplighter is working on (spot "lantern"): lit when the cycle ends, released if it is cut short.
var _job_lantern: Lantern = null


func _release_job_lantern() -> void:
	if _job_lantern != null and is_instance_valid(_job_lantern):
		_job_lantern.targeted = false
	_job_lantern = null


## One stop of the lamplighter's round: walk to the nearest unlit lantern, stay `per_stop` game seconds, light it, go on.
## The round ends (and the cycle with it) when no unlit lantern is left. A lantern is claimed while the lamplighter heads for it.
func _lamp_next(job: Dictionary, per_stop: float) -> void:
	var lamp := terrarium.pick_unlit_lantern(position)
	if lamp == null:
		_finish_cycle(job)
		return
	lamp.targeted = true
	_job_lantern = lamp
	var beside := terrarium.map.nearest_walkable(lamp.cell + Vector2i(0, 1))
	var arrived := func() -> void:
		_after_wait = func() -> void:
			_light_job_lantern()
			_lamp_next(job, per_stop)
		_begin_wait(per_stop)
	if beside == IslandMap.NO_CELL:
		arrived.call()
	else:
		walk_to(terrarium.map.anchor(beside), arrived)


func _light_job_lantern() -> void:
	if _job_lantern != null and is_instance_valid(_job_lantern):
		_job_lantern.targeted = false
		_job_lantern.lit = true
	_job_lantern = null


## The fishing spot this resident holds (claimed in Terrarium.claim_fishing_spot), {} if none.
var _fish_spot := {}


func _release_fish_spot() -> void:
	_bite_timer.stop()
	_bite_t = 0.0
	if not _fish_spot.is_empty() and terrarium != null:
		terrarium.release_fishing_spot(_fish_spot, get_instance_id())
	_fish_spot = {}


## The fishing job: claim a free spot (cliff edge or dock, by the resident's preference), walk there, fish for the
## spot type's cycle time and yield (jobs.json `by_spot`), then let go of the spot. No free spot: an activity instead.
func _start_fishing() -> void:
	var pref := str(Residents.archetype(archetype).get("spot_preference", "any"))
	var spot := terrarium.claim_fishing_spot(get_instance_id(), pref, cell)
	if spot.is_empty():
		_start_activity(_pick_activity())
		return
	_fish_spot = spot
	var job := Residents.job_for(archetype, str(spot["kind"]))
	_status = str(job.get("status", "Fishing"))
	var cyc: Array = job.get("cycle", [20, 45])
	var dur := randf_range(float(cyc[0]), float(cyc[1]))
	var f := float(spot["facing"])
	walk_to(spot["pos"], func() -> void:
		_facing = f
		_after_wait = _finish_fishing.bind(job)
		_bite_timer.start(maxf(0.05, dur / TimeSystem.speed() - Tuning.FISH_BITE_SECONDS))
		_begin_wait(dur))


## The catch comes up: a splash with "+n" where the hook is, the sound, then the usual end of a cycle.
func _finish_fishing(job: Dictionary) -> void:
	var at := position + hook_local()
	var face := _facing
	_bite_t = 0.0
	_release_fish_spot()
	terrarium.spawn_fx("fish_pop", at, {"color": CATCH_COLOR, "text": "+%d" % int(job.get("yield", 1)), "dir": -face})
	Sfx.play("fish_catch")
	_finish_cycle(job)


## A worksite job (the farmer): do the next step the object needs (till, plant, water, harvest) at its stand tile.
## Nothing to do right now (the crops are growing), or no object (the island had no room): an activity instead.
func _start_worksite_cycle() -> void:
	var ws := Worksites.for_owner(archetype)
	var task := ws.next_task() if ws != null else {}
	if task.is_empty():
		_start_activity(_pick_activity())
		return
	_status = str(task["status"])
	_anim_slot = "work"
	_work_prop = str(task.get("prop", ""))
	var dur := float(task["duration"])
	var face := ws.facing_from_stand()
	walk_to(terrarium.map.anchor(ws.stand), func() -> void:
		_facing = face
		_task_ws = ws
		ws.begin_task(task)  # a campfire starts COOKING now
		_after_wait = _finish_worksite.bind(ws, task)
		_begin_wait(dur))


func _finish_worksite(ws: Worksite, task: Dictionary) -> void:
	_task_ws = null
	if Worksites.is_live(ws):  # it may have been removed while they worked
		var units := ws.apply_task(task, carry_capacity() - carry)
		if units > 0:
			Residents.produce(self, units)
	_transition("job_cycle_finished")
	_resident_step()


## The worksite whose task they are doing right now (null otherwise).
var _task_ws: Worksite = null


## They were called away mid-task (a period change, bedtime forced, moving out): the object goes back to its idle state.
func _release_worksite_task() -> void:
	if _task_ws != null and Worksites.is_live(_task_ws):
		_task_ws.cancel_task()
	_task_ws = null


## The tool in their hands during a worksite task (art "props.<name>", pivot at its bottom centre), same hand spot as the carry prop.
func _draw_work_prop(face: float) -> void:
	if _work_prop == "" or _anim_slot != "work" or _moving:
		return
	var at := hand_offset(face)
	if Art.draw(self, "props.%s" % _work_prop, 0, at, face < 0.0):
		return
	# No art yet: a small stick with a coloured head (shears / broom / ...).
	draw_line(at, at + Vector2(0, -7), Color(0.45, 0.32, 0.2), 1.0)
	draw_rect(Rect2(at + Vector2(-2, -9), Vector2(4, 3)), Color(0.75, 0.78, 0.8))


## The weed or litter a service worker (gardener, sweeper) is working on: kind "weed" or "trash", claimed in the occupancy
## layer while they head for it and work, released when they finish or are interrupted.
var _target_kind := ""
var _target_cell := Vector2i(-1, -1)


func _release_target() -> void:
	if _target_kind != "" and terrarium != null:
		terrarium.release_target(_target_cell, get_instance_id())
	_target_kind = ""


## One cycle: claim the nearest weed / litter, walk to it, work for `dur`, then remove it if it is still there (it may
## have been removed meanwhile; then there is simply nothing to do). Nothing to work on: stroll about on duty.
## Debug: divides the gardener's / sweeper's cycle time.
static var debug_service_speed := 1.0


func _start_target_cycle(job: Dictionary, dur: float) -> void:
	dur /= debug_service_speed
	var kind := str(job.get("spot", ""))
	var c := terrarium.pick_target(kind, position, get_instance_id())
	if c == IslandMap.NO_CELL:
		_go_to_spot("anywhere", func() -> void:
			_after_wait = _finish_cycle.bind(job)
			_begin_wait(dur))
		return
	_target_kind = kind
	_target_cell = c
	walk_to(terrarium.map.anchor(c), func() -> void:
		_after_wait = func() -> void:
			terrarium.work_target(_target_kind, _target_cell)
			_release_target()
			_finish_cycle(job)
		_begin_wait(dur))
