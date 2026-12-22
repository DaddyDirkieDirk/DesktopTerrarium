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
## A VISITOR wears the sheet of this character (an id in residents.json; chosen by Visits.choose_visitor_sheet, with `sheet_why` saying why).
## Residents and candidates wear their own entry's sheet (`archetype`) and ignore this.
var sheet_char := ""
var sheet_why := ""
## No longer counted down: visitors stay until the evening bus (kept for the code that sends someone away at once).
var stay_left := 60.0
## A resident the player asked to move out; they go when the next bus arrives (Residents.release_asked).
var asked_to_leave := false
## A visitor's type (content/visitors/visitors.json), the coins they came with, whether they are heading for the
## shop window, how many times they found the queue full, and whether they carry a bag from the shop.
var visitor_type := ""
var budget := 0
var shopper := false
var dined := false  # had a meal at the restaurant this visit (one per visit)
## The resource this visitor came for (fish, produce or goods), and the stall they are queueing at.
var want := "fish"
var shop_stall: Stall
var shop_tries := 0
var has_bag := false
## The shopkeeper: units fetched from the store for the shelf (in his hands), standing at the stall's post, on a restock trip.
var kiosk_load := 0
var _trip := false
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
	_soft_release()
	stand_up()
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
	_soft_release()  # a walk that is not "stand around here" gives up the soft tile claim
	_walk_raw(pos, then)


## The walk itself (no claim handling: the caller holds, or has deliberately dropped, a soft claim).
func _walk_raw(pos: Vector2, then := Callable()) -> void:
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


# ------------------------------------------------------------------ soft tile claims (see scripts/soft_claims.gd)

var _share_off := 0  # whole pixels this character is drawn sideways while sharing a tile (visual only)
var _yield_timer: Timer


## Should this character hold a soft tile claim right now? Not indoors, not on the way to the bus.
func holds_claim() -> bool:
	return not _inside and not _leaving and _sleep != Sleep.ASLEEP_INSIDE


func _soft_release() -> void:
	if terrarium != null and terrarium.soft != null:
		terrarium.soft.release(self)


func _set_share_offset(px: int) -> void:
	if px != _share_off:
		_share_off = px
		queue_redraw()


## Walks to a tile near `target` that nobody else stands on or is walking to (soft claim, residents first), then `then`.
func _walk_stand(target: Vector2i, then: Callable) -> void:
	var soft := terrarium.soft
	var c := soft.pick(self, target)
	soft.claim(self, c)
	_walk_raw(terrarium.map.anchor(c), then)


## A resident took the tile this visitor holds: after a small random delay they step aside (see `_soft_yield`).
func _soft_yield_later() -> void:
	if _yield_timer == null:
		_yield_timer = Timer.new()
		_yield_timer.one_shot = true
		_yield_timer.timeout.connect(_soft_yield)
		add_child(_yield_timer)
	if _yield_timer.is_stopped():
		_yield_timer.start(randf_range(Tuning.CLAIM_YIELD_DELAY.x, Tuning.CLAIM_YIELD_DELAY.y))


func _soft_yield() -> void:
	var soft := terrarium.soft
	if not holds_claim() or not soft.contested_by_higher(self):
		return
	var from := soft.cell_of(self)
	var to := soft.pick(self, from)
	if to == from:
		soft.shares += 1  # nowhere better in range: they share
		return
	soft.yields += 1
	soft.claim(self, to)
	if _moving:  # still on their way: carry on to the new tile with the same plan
		_walk_raw(terrarium.map.anchor(to), _then)
	elif not _timer.is_stopped():  # standing: step over and carry on waiting for what is left of the time
		var left := _timer.time_left
		_timer.stop()
		_walk_raw(terrarium.map.anchor(to), func() -> void:
			_timer.start(maxf(left, 0.05))
			queue_redraw())


func start_wandering() -> void:
	_leaving = false
	if role == Role.VISITOR and Seats.has_free(false) and randf() < Tuning.SIT_CHANCE:  # a decoration seat: sit a while
		var seat := Seats.free_seat(false, position)
		if not seat.is_empty():
			Seats.reserve(seat, self)
			sit_at(seat, randf_range(Tuning.SIT_SECONDS[0], Tuning.SIT_SECONDS[1]), start_wandering)
			return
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
	_walk_stand(walk[randi_range(0, walk.size() - 1)], arrive)


# ------------------------------------------------------------------ sitting (Seats)

var _seat := {}  # the seat this person sits on right now (see Seats), {} = not sitting
var _sit_lift := 0.0  # px the sitting sprite is raised to fit the chair


## Walk to the (already reserved) seat, sit for `secs` game seconds (`on_seated` runs the moment they sit), stand up, then `then`.
func sit_at(seat: Dictionary, secs: float, then: Callable, on_seated := Callable()) -> void:
	_timer.stop()
	_after_wait = Callable()
	walk_to(terrarium.map.anchor(seat["cell"]), func() -> void:
		if seat["taken"] != self:  # the seat was taken away on the way
			then.call()
			return
		_seat = seat
		_sit_lift = float(seat["lift"])
		_facing = float(seat["face"])
		_moving = false
		queue_redraw()
		if on_seated.is_valid():
			on_seated.call()
		_after_wait = func() -> void:
			stand_up()
			then.call()
		_begin_wait(secs))


func stand_up() -> void:
	Seats.release(self)
	if not _seat.is_empty():
		_seat = {}
		_sit_lift = 0.0
		queue_redraw()


## The chair was removed or taken up under them: they stand up and carry on with what was planned after sitting.
func seat_lost() -> void:
	stand_up()


func is_sitting() -> bool:
	return not _seat.is_empty()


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
	if role == Role.VISITOR and not dined and not _leaving and randf() < Tuning.DINE_AFTER_CHANCE and Shop.dine(self):  # done at the stall: sit down for a meal?
		return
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
	_soft_release()
	_timer.stop()
	_cancel_hop()
	if _sleep != Sleep.AWAKE:  # moving out in their sleep: up and out
		_sleep = Sleep.AWAKE
		_resting = false
		_end_inside()
		Residents.notify_occupancy()
	stand_up()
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
	_walk_stand(walk[randi_range(0, walk.size() - 1)], func() -> void: _begin_wait(randf_range(3.0, 9.0)))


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


func is_sleeping() -> bool:
	return _sleep == Sleep.ASLEEP_INSIDE or _sleep == Sleep.ASLEEP_OUTSIDE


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
	var bed := Residents.bed_cell(self)
	if cell == bed:
		_fall_asleep_inside()
	else:
		walk_to(terrarium.map.anchor(bed), _fall_asleep_inside)


## Where this resident goes to bed: the door of their own house, or the main building's entrance.
func _bed_cell() -> Vector2i:
	return Residents.bed_cell(self)


## A house is always open; the main building only once it is finished. Either way the door must be reachable.
func _can_sleep_inside() -> bool:
	var map := terrarium.map
	var bed := _bed_cell()
	if bed == IslandMap.NO_CELL:
		return false
	if bed == map.entrance and (Home.building != "" or map.door_cell == IslandMap.NO_CELL):
		return false
	return cell == bed or not terrarium.find_path(position, map.anchor(bed)).is_empty()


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
	var bed := _bed_cell()
	if bed != IslandMap.NO_CELL:
		walk_to(terrarium.map.anchor(bed), queue_redraw)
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
	var bed := _bed_cell()
	if bed != IslandMap.NO_CELL:
		position = map.anchor(bed)
		cell = bed
	if _can_sleep_inside():
		_soft_release()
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
		# A resource job waits while the store is full; every other job (service, stall, workshop, stand) never does: a keeper whose resource
		# store is full (he has none; it defaulted to fish) must still do his work first.
		var can_work := not job.is_empty() \
			and (str(job.get("kind", "")) != "resource" or not Residents.resource_jobs_paused(carry_resource()))
		if can_work and str(job.get("kind", "")) == "shop":
			var my_stall := Kiosk.of_keeper(self)
			can_work = my_stall != null and my_stall.post_cell() != IslandMap.NO_CELL
		if can_work and str(job.get("kind", "")) == "builder":
			can_work = Workshop.exists() and Workshop.post_cell() != IslandMap.NO_CELL
		if can_work and str(job.get("kind", "")) == "gardener":
			can_work = Groundskeeper.exists() and Groundskeeper.post_cell() != IslandMap.NO_CELL
		if can_work and str(job.get("kind", "")) == "waiter":
			can_work = Restaurant.exists() and Restaurant.post_cell() != IslandMap.NO_CELL
		working = can_work and not leisure_now and (randf() < _work_share() or _shop_needs_me(job))
		if working:
			next = _start_job_cycle.bind(job)
		else:
			next = func() -> void: _start_activity(_pick_activity(), hop)
	# REST RULE: whoever is about to stop working (rest, an activity) hands in what they carry first. Another
	# cycle of the job only needs a delivery when one more yield would not fit in their hands. If the store
	# has no room they keep it and carry on regardless (they hand it in once there is space).
	var must_deliver := carry > 0 and (not working or carry + job_yield() > carry_capacity())
	if must_deliver and Economy.space(carry_resource()) > 0:
		_deliver(next)
	else:
		next.call()


## The hand-off: walk to the delivery point (the cell in front of the door), stand there for a moment, put
## what fits into the store, then carry on with `then`. Nobody goes inside.
func _deliver(then: Callable) -> void:
	_activity = "deliver"
	_status = "Delivering %d %s" % [carry, Content.resource_name(carry_resource())]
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
	if str(job.get("kind", "")) == "shop":
		_start_shop_cycle(job)
		return
	if str(job.get("kind", "")) == "builder":
		_start_builder_cycle(job)
		return
	if str(job.get("kind", "")) == "gardener":
		_start_gardener_cycle(job)
		return
	if str(job.get("kind", "")) == "waiter":
		_start_waiter_cycle(job)
		return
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



# ------------------------------------------------------------------ the shopkeeper (the market stall)

## The stall is not open, or its shelf is low: the keeper goes to work instead of rolling for leisure.
func _shop_needs_me(job: Dictionary) -> bool:
	if str(job.get("kind", "")) == "builder":
		return Workshop.exists() and not Workshop.jobs.is_empty()
	if str(job.get("kind", "")) == "gardener":
		return Groundskeeper.exists() and Groundskeeper.has_orders()
	if str(job.get("kind", "")) == "waiter":
		return Restaurant.exists()
	var s := Kiosk.of_keeper(self)
	return str(job.get("kind", "")) == "shop" and s != null \
		and (not s.is_open() or s.needs_restock() or Kiosk.visitors_present())


## The stall was just built (or the keeper just woke): start the shift now instead of wandering first.
func start_shift_now() -> void:
	if _leaving or _wants_bed() or role != Role.RESIDENT or _trip:
		return
	_timer.stop()
	_after_wait = Callable()
	_resident_step()

## A shift at the stall: walk to the post behind the counter, open the stall, stay for the cycle (restock trips happen inside it).
func _start_shop_cycle(job: Dictionary) -> void:
	var cyc: Array = job.get("cycle", [40, 70])
	var s := Kiosk.of_keeper(self)
	if s == null:
		return
	var post := s.post_cell()
	_trip = false
	_walk_raw(terrarium.map.anchor(post), func() -> void:
		_facing = 1.0
		s.at_post = true
		_post_wait(randf_range(float(cyc[0]), float(cyc[1])))
		s.keeper_changed())


## Standing at the post for `secs` game seconds, then the shift ends. A trip interrupts it and starts a fresh one when he is back.
func _post_wait(secs: float) -> void:
	_after_wait = _end_shift.bind(secs)
	_begin_wait(secs)


func _end_shift(secs: float) -> void:
	# Visitors are about: the shift simply carries on, he does not wander off.
	var s := Kiosk.of_keeper(self)
	if s != null and s.at_post and Kiosk.visitors_present() and not _wants_bed():
		_post_wait(secs)
		return
	_leave_post()
	_transition("job_cycle_finished")
	_resident_step()


func _leave_post() -> void:
	var s := Kiosk.of_keeper(self)
	if s != null:
		s.at_post = false
		s.on_trip = false
		s.keeper_changed()
	_trip = false


## The shelf is low: fetch units from the store at the delivery point, carry them back and put them on the shelf. The stall shows its
## back-soon sign meanwhile. Called by the Kiosk only when he stands idle at his post.
func begin_restock() -> void:
	var s := Kiosk.of_keeper(self)
	if s == null or _trip or _leaving or not s.at_post or terrarium.map.entrance == IslandMap.NO_CELL:
		return
	_trip = true
	s.on_trip = true
	s.keeper_changed()
	_timer.stop()
	_after_wait = Callable()
	_status = "Fetching stock"
	walk_to(terrarium.map.anchor(terrarium.map.entrance), func() -> void:
		_after_wait = _trip_loaded
		_begin_wait(Tuning.DELIVERY_SECONDS))


func _trip_loaded() -> void:
	var s := Kiosk.of_keeper(self)
	if s == null:
		_trip = false
		return
	var res := s.resource()
	var n := mini(mini(carry_capacity(), s.free_space()), Economy.stock_of(res))
	if n > 0:
		kiosk_load = Economy.take_stock(n, res)
	_status = "Carrying stock to the stall"
	queue_redraw()
	walk_to(terrarium.map.anchor(s.post_cell()), func() -> void:
		var added := s.add(kiosk_load)
		if added < kiosk_load:
			Economy.add_stock(kiosk_load - added, res)
		kiosk_load = 0
		_trip = false
		s.on_trip = false
		_status = "Minding the stall"
		_post_wait(30.0)
		s.keeper_changed())


# ------------------------------------------------------------------ the builder (the workshop)

## A shift at the workshop: walk to the post, wait for orders. An order sends him out (see begin_build); a long idle shift just ends.
func _start_builder_cycle(job: Dictionary) -> void:
	var cyc: Array = job.get("cycle", [40, 70])
	var post := Workshop.post_cell()
	_trip = false
	_walk_raw(terrarium.map.anchor(post), func() -> void:
		_facing = 1.0
		Workshop.at_post = true
		_builder_wait(randf_range(float(cyc[0]), float(cyc[1])))
		Workshop.keeper_changed())


func _builder_wait(secs: float) -> void:
	_after_wait = _end_builder_shift.bind(secs)
	_begin_wait(secs)


func _end_builder_shift(_secs: float) -> void:
	_leave_builder_post()
	_transition("job_cycle_finished")
	_resident_step()


func _leave_builder_post() -> void:
	if Workshop.keeper == self:
		Workshop.at_post = false
		Workshop.on_trip = false
		Workshop.keeper_changed()
	_trip = false


## Orders are waiting: leave the post and go to the first spot. Called by the Workshop only when he stands idle at his post.
func begin_build() -> void:
	if _trip or _leaving or not Workshop.at_post:
		return
	var job := Workshop.next_job()
	if job.is_empty():
		return
	_trip = true
	Workshop.on_trip = true
	Workshop.keeper_changed()
	_timer.stop()
	_after_wait = Callable()
	_go_build(job)


func _go_build(job: Dictionary) -> void:
	var picking := Workshop.needs_pickup(job)
	var stand := Workshop.stand_for(job, cell, picking)
	_status = ("Heading to pick up the %s" if picking else "Heading to build the %s") % Workshop.job_name(job)
	_anim_slot = "idle"
	if stand == IslandMap.NO_CELL:
		_build_done(job)  # nowhere to stand: finish() will refuse or place it
		return
	walk_to(terrarium.map.anchor(stand), func() -> void:
		if not Workshop.has_job(job):
			_build_next()
			return
		_status = ("Taking up the %s" if picking else "Building the %s") % Workshop.job_name(job)
		_anim_slot = "work"
		queue_redraw()
		_after_wait = _build_done.bind(job)
		_begin_wait(Workshop.building.work_seconds(Tuning.BUILD_SECONDS) if Workshop.exists() else Tuning.BUILD_SECONDS))


func _build_done(job: Dictionary) -> void:
	_anim_slot = "idle"
	if Workshop.needs_pickup(job):
		Workshop.pickup(job)
		if Workshop.has_job(job):
			_go_build(job)  # a move: on to the new spot
			return
	else:
		Workshop.finish(job)
	_build_next()


## The next spot, or back to the post when the queue is empty.
func _build_next() -> void:
	var nxt := Workshop.next_job()
	if not nxt.is_empty():
		_go_build(nxt)
		return
	_status = "Walking back to the workshop"
	walk_to(terrarium.map.anchor(Workshop.post_cell()), func() -> void:
		_trip = false
		Workshop.on_trip = false
		_status = "Waiting for work"
		_builder_wait(30.0)
		Workshop.keeper_changed())


# ------------------------------------------------------------------ the waiter (the restaurant)

var fetch_load := {}  # food (resource id -> units) carried from the store to the restaurant's pantry


## A shift at the restaurant: walk to the post, stay for the cycle (fetching trips happen inside it). While visitors are about the shift carries on.
func _start_waiter_cycle(job: Dictionary) -> void:
	var cyc: Array = job.get("cycle", [40, 70])
	var post := Restaurant.post_cell()
	_trip = false
	_walk_raw(terrarium.map.anchor(post), func() -> void:
		_facing = 1.0
		Restaurant.at_post = true
		_waiter_wait(randf_range(float(cyc[0]), float(cyc[1])))
		Restaurant.keeper_changed())


func _waiter_wait(secs: float) -> void:
	_after_wait = _end_waiter_shift.bind(secs)
	_begin_wait(secs)


func _end_waiter_shift(secs: float) -> void:
	if Restaurant.at_post and Kiosk.visitors_present() and not _wants_bed():
		_waiter_wait(secs)
		return
	if Restaurant.keeper == self:
		Restaurant.at_post = false
		Restaurant.on_trip = false
		Restaurant.keeper_changed()
	_trip = false
	_transition("job_cycle_finished")
	_resident_step()


## The pantry is low: walk to the delivery point at the main building, take food out of the store, carry it back and fill the pantry.
## Called by the Restaurant only when he stands idle at his post.
func begin_fetch() -> void:
	if _trip or _leaving or not Restaurant.at_post or terrarium.map.entrance == IslandMap.NO_CELL:
		return
	_trip = true
	Restaurant.on_trip = true
	Restaurant.keeper_changed()
	_timer.stop()
	_after_wait = Callable()
	_status = "Fetching food"
	walk_to(terrarium.map.anchor(terrarium.map.entrance), func() -> void:
		_after_wait = _fetch_loaded
		_begin_wait(Tuning.DELIVERY_SECONDS))


func _fetch_loaded() -> void:
	fetch_load = Restaurant.take_load(carry_capacity())
	_status = "Carrying food to the restaurant"
	queue_redraw()
	var post := Restaurant.post_cell()
	if post == IslandMap.NO_CELL:
		for res in fetch_load:
			Economy.add_stock(int(fetch_load[res]), str(res))
		fetch_load = {}
		_trip = false
		return
	walk_to(terrarium.map.anchor(post), func() -> void:
		Restaurant.deliver(fetch_load)
		fetch_load = {}
		_trip = false
		Restaurant.on_trip = false
		_status = "Minding the restaurant"
		_waiter_wait(30.0)
		Restaurant.keeper_changed())


# ------------------------------------------------------------------ the groundskeeper (the stand)

## A shift at the stand: walk to the post, wait for orders. An order sends him out (see begin_ground_work); a long idle shift just ends.
func _start_gardener_cycle(job: Dictionary) -> void:
	var cyc: Array = job.get("cycle", [40, 70])
	var post := Groundskeeper.post_cell()
	_trip = false
	_walk_raw(terrarium.map.anchor(post), func() -> void:
		_facing = 1.0
		Groundskeeper.at_post = true
		_gardener_wait(randf_range(float(cyc[0]), float(cyc[1])))
		Groundskeeper.keeper_changed())


func _gardener_wait(secs: float) -> void:
	_after_wait = _end_gardener_shift
	_begin_wait(secs)


func _end_gardener_shift() -> void:
	if Groundskeeper.keeper == self:
		Groundskeeper.at_post = false
		Groundskeeper.on_trip = false
		Groundskeeper.keeper_changed()
	_trip = false
	_transition("job_cycle_finished")
	_resident_step()


## Orders are waiting: leave the post and go to the nearest ordered tile. Called by the Groundskeeper only when he stands idle at his post.
func begin_ground_work() -> void:
	if _trip or _leaving or not Groundskeeper.at_post or not Groundskeeper.has_orders():
		return
	_trip = true
	Groundskeeper.on_trip = true
	Groundskeeper.keeper_changed()
	_timer.stop()
	_after_wait = Callable()
	_go_lay()


## Walk onto the nearest ordered tile, work there, lay it, hop, and on to the next.
func _go_lay() -> void:
	var c := Groundskeeper.next_order(cell)
	if c == IslandMap.NO_CELL:
		_lay_finished()
		return
	_status = "Heading to lay the ground"
	_anim_slot = "idle"
	walk_to(terrarium.map.anchor(c), func() -> void:
		if not Groundskeeper.orders.has(c):
			_go_lay()
			return
		_status = "Laying the ground"
		_anim_slot = "work"
		queue_redraw()
		_after_wait = func() -> void:
			_anim_slot = "idle"
			Groundskeeper.complete(c)
			if _can_hop():
				_play_hop(1, _go_lay)
			else:
				_go_lay()
		_begin_wait(Groundskeeper.building.work_seconds(Tuning.GROUND_SECONDS) if Groundskeeper.exists() else Tuning.GROUND_SECONDS))


func _lay_finished() -> void:
	var post := Groundskeeper.post_cell()
	if post == IslandMap.NO_CELL:
		_trip = false
		Groundskeeper.on_trip = false
		return
	_status = "Walking back to the stand"
	walk_to(terrarium.map.anchor(post), func() -> void:
		_trip = false
		Groundskeeper.on_trip = false
		_status = "Waiting for work"
		_gardener_wait(30.0)
		Groundskeeper.keeper_changed())


## Called before the keeper is removed with the stall: nothing he holds is lost.
func prepare_removal() -> void:
	_timer.stop()
	_after_wait = Callable()
	_leaving = true

## A named state transition happened: remember it if it should make the resident hop (the list is in animations.json, `hop_on`).
func _transition(name: String) -> void:
	if name in (CharacterSheets.data().get("hop_on", []) as Array):
		_hop_pending = true


## An activity id from this resident's preferences, weighted by preference x time-of-day suitability x
## mood (happy: lively activities, low: calm ones). "idle" if nothing fits.
func _pick_activity(exclude_spots: Array = []) -> String:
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
		if a.is_empty() or str(a.get("spot", "")) in exclude_spots or not Residents.activity_available(a, terrarium):
			continue  # unknown, tried and full, or its requirements are not met: skipped, the rest renormalise
		var w := float(prefs[id]) * Residents.favourite_weight(archetype, str(id)) * Residents.suitability(a, period)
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
func _start_activity(id: String, hop := false, depth := 0) -> void:
	var a := Residents.activity(id)
	# Single-holder spots (cliff edge, dock edge, beside the coop): none free -> another activity, then just standing here.
	var spot := str(a.get("spot", "anywhere"))
	if spot in SINGLE_SPOTS and _free_spots(spot).is_empty():
		if depth == 0:
			_start_activity(_pick_activity(SINGLE_SPOTS), hop, 1)
		else:
			_start_activity("idle", hop, 2)
		return
	_activity = id
	_status = str(a.get("status", id.capitalize()))
	_anim_slot = str(a.get("anim", "idle"))
	var d: Array = a.get("duration", [6, 14])
	var dur := randf_range(float(d[0]), float(d[1]))
	var go := func() -> void:
		if str(a.get("place", "outdoor")) == "indoor":
			_go_to_spot("door", func() -> void: _enter_building(dur))
		else:
			_go_to_spot(spot, func() -> void:
				if a.has("sound"):
					Sfx.play(str(a["sound"]))  # sound hook: res://audio/sfx/<id>.ogg when it exists
				if spot == "coop_side":
					Animals.call_chickens(cell)  # one-shot: the chickens come to see
				_begin_wait(dur))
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
			_walk_stand(cell, then)  # stand about here, but not on top of someone
		"lantern":  # nothing to light right now: just stroll about on duty
			_go_to_spot("anywhere", then)
		"door":
			if map.entrance != IslandMap.NO_CELL:
				walk_to(map.anchor(map.entrance), then)
				return
			_go_to_spot("anywhere", then)
		"edge", "dock_edge", "cliff_edge", "coop_side":
			var free_spots := _free_spots(spot)
			if not free_spots.is_empty():
				var s: Dictionary = free_spots.pick_random()
				var f := float(s["facing"])
				terrarium.soft.claim(self, s["cell"])  # one person per spot, first come first served
				_walk_raw(s["pos"], func() -> void:
					_facing = f
					then.call())
				return
			_go_to_spot("anywhere", then)
		"feathers":
			_feather_walk(then)
		_:
			var walk := map.walkable_cells()
			if walk.is_empty():
				then.call()
				return
			_walk_stand(walk[randi_range(0, walk.size() - 1)], then)


## Spots only one person may use at a time (soft claim, first come first served; fallback: another free one, another activity, then here).
const SINGLE_SPOTS := ["edge", "dock_edge", "cliff_edge", "coop_side"]


## The free spots of a single-holder kind: {cell, pos, facing}. Never the bus stop, the dock approach, a tile a fisher has reserved
## or a tile somebody else holds.
func _free_spots(spot: String) -> Array[Dictionary]:
	var map := terrarium.map
	var out: Array[Dictionary] = []
	if spot == "coop_side":
		var seen := {}
		for ws in Worksites.instances:
			if ws.id != "coop":
				continue
			for c in ws.cells:
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = c + d
					if ws.cells.has(n) or seen.has(n) or not _spot_free(n):
						continue
					seen[n] = true
					var fx := signf(map.anchor(c).x - map.anchor(n).x)
					out.append({"cell": n, "pos": map.anchor(n), "facing": fx if fx != 0.0 else 1.0})
		return out
	var src: Array[Dictionary] = map.fishing_spots if spot == "dock_edge" else map.fish_spots
	for fs in src:
		if spot == "dock_edge" and str(fs.get("kind", "")) != "dock":
			continue
		var c: Vector2i = fs["cell"]
		if map.occ.has_tag(c, Occupancy.Tag.BUS_STOP) or map.occ.has_tag(c, Occupancy.Tag.DOCK_APPROACH):
			continue
		if map.occ.claimed_by(c) != null or not terrarium.soft.is_free_for(self, c):
			continue
		out.append(fs)
	return out


func _spot_free(c: Vector2i) -> bool:
	var map := terrarium.map
	return map.is_walkable(c) and not map.occ.has_any_ground(c) and not map.occ.has_any_tag(c) \
		and map.occ.claimed_by(c) == null and terrarium.soft.is_free_for(self, c)


## Feather collecting: 2 to 4 open tiles close to the cliff edge, visited in a row with a short pause (and a feather pop) at each.
func _feather_walk(then: Callable) -> void:
	var map := terrarium.map
	var near: Array[Vector2i] = []
	var seen := {}
	var r := Tuning.FEATHER_EDGE_RADIUS
	for fs in map.fish_spots:
		var base: Vector2i = fs["cell"]
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var c := base + Vector2i(dx, dy)
				if not seen.has(c):
					seen[c] = true
					if terrarium.soft.standable(map, c):
						near.append(c)
	if near.is_empty():
		_go_to_spot("anywhere", then)
		return
	var list: Array[Vector2i] = [near.pick_random()]
	var stops := randi_range(Tuning.FEATHER_STOPS.x, Tuning.FEATHER_STOPS.y)
	while list.size() < stops:
		var last: Vector2i = list.back()
		var opts := near.filter(func(c: Vector2i) -> bool:
			return not list.has(c) and maxi(absi(c.x - last.x), absi(c.y - last.y)) <= 2)
		if opts.is_empty():
			break
		list.append(opts.pick_random())
	_feather_step(list, 0, then)


func _feather_step(list: Array[Vector2i], i: int, then: Callable) -> void:
	_walk_stand(list[i], func() -> void:
		terrarium.spawn_fx("feather", position + Vector2(0, -10))
		if i + 1 >= list.size():
			then.call()
			return
		_after_wait = func() -> void: _feather_step(list, i + 1, then)
		_begin_wait(Tuning.FEATHER_PAUSE))


## Indoor activities: at the door the resident fades out ("goes in"), is out of sight for `dur` game
## seconds, then comes back out. Nothing is simulated inside.
func _enter_building(dur: float) -> void:
	_soft_release()  # indoors holds no tile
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
	var body := Rect2(position + Vector2(-8, -30), Vector2(16, 34))  # no sheet at all: the code placeholder
	if _has_character_sheet():
		# One 16x16 frame, plus the height of the hop so a jumping resident can still be clicked.
		var pv := CharacterSheets.pivot(_char())
		var fs := CharacterSheets.frame_size()
		body = Rect2(position - pv - Vector2(0, Tuning.HOP_HEIGHT), Vector2(fs) + Vector2(0, Tuning.HOP_HEIGHT))
	if role == Role.CANDIDATE:
		# The "!" bubble above the head is part of him: clicking it counts, and so does the gap between it and the head.
		var top := _bubble_top()
		body = body.merge(Rect2(position + Vector2(-8, top - 8.0), Vector2(16, 16)))
	return body.has_point(local_pos)


## Height of the "!" bubble / the sleeping "z" above the feet.
func _bubble_top() -> float:
	if _has_character_sheet():
		return -float(CharacterSheets.frame_size().y) - 8.0 - Tuning.HOP_HEIGHT
	return -36.0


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
	return {"id": resident_id, "name": display_name, "hue": hue, "archetype": archetype,
		"x": position.x, "y": position.y, "carry": carry, "leaving": asked_to_leave,
		"bed_offset": bed_offset, "wake_offset": wake_offset}


# ------------------------------------------------------------------ drawing

## What they hold while doing a worksite task (a props.<name> sheet, e.g. the smoker), "" = nothing.
var _work_prop := ""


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


# ------------------------------------------------------------------ character sheets (art/characters, content/characters/animations.json)

## The character whose sheet this person wears: their own entry (residents, candidates, and residents who moved out), else the sheet a
## visitor was given.
func _char_id() -> String:
	if archetype != "" and Residents.has_sheet(archetype):
		return archetype
	return sheet_char


## That character's data entry (sheet, faces_right, per-character overrides of animations, hands and pivot).
func _char() -> Dictionary:
	return Residents.archetype(_char_id())


## The sheet file this person wears ("" = none: the code placeholder).
func _sheet_path() -> String:
	return str(_char().get("sheet", ""))


func _has_character_sheet() -> bool:
	return _sheet_path() != ""


## The shared-map animation to show now. A hop beats everything; then walking; lying (asleep outdoors); a standing pose
## (waiting, shop pose); the job's work animation while they work; sitting for the sit activities; else idle.
func _anim_name() -> String:
	if _hop_active:
		return "jump_up" if _hop_up else "fall_down"
	if _moving:
		return "walk"
	if not _seat.is_empty():
		return "sit"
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
		if _anim_slot == "job_idle":
			return "job_idle"
	return "idle"


## What this resident does while working: their own `work_animation` (residents.json), else the job's (jobs.json), else "job_idle".
func _work_anim() -> String:
	var ch := _char()
	if ch.has("work_animation"):
		return str(ch["work_animation"])
	return str(Residents.job_for(archetype).get("work_animation", "job_idle"))


## The animation actually drawn: the wanted one, or "idle" (warning once per character) if this sheet does not have it.
func _current_anim_name() -> String:
	var n := _anim_name()
	if CharacterSheets.supports(_sheet_path(), n, _char()):
		return n
	CharacterSheets.warn_once("anim:%s:%s" % [_char_id(), n], "%s has no '%s' animation on %s; showing idle." % [display_name, n, _sheet_path()])
	return "idle"


func _current_anim() -> Dictionary:
	return CharacterSheets.anim(_current_anim_name(), _char())


## Mirror the frame? The frame map says which way the art faces (`faces_right`, per character).
func _flip_for(face: float) -> bool:
	return (face < 0.0) if bool(_char().get("faces_right", true)) else (face > 0.0)


## Where a prop attaches to the current animation (relative to the feet, mirrored by `face`).
func hand_offset(face: float) -> Vector2:
	if _has_character_sheet():
		return CharacterSheets.hand(_current_anim_name(), _char(), face)
	return super.hand_offset(face)


func _draw_character(face: float) -> void:
	var a := _current_anim()
	var frame := int(a.get("first", 0))
	if not _hop_active and not (Settings.motion >= 2 and not _moving):
		frame = CharacterSheets.frame_at(a, Time.get_ticks_msec() * 0.001)
	_shown_frame = frame
	CharacterSheets.draw(self, _sheet_path(), frame, Vector2.ZERO, _flip_for(face), _char())


# ---- the hop

## Whether a hop can play: Motion is not Off (unless Tuning.HOP_IN_REDUCE_MOTION) and the sheet has the jump frames.
func _can_hop() -> bool:
	if not _has_character_sheet() or _inside or role == Role.VISITOR:  # visitors never hop (not even when clicked)
		return false
	if Settings.motion >= 2 and not Tuning.HOP_IN_REDUCE_MOTION:
		return false
	var ch := _char()
	if CharacterSheets.supports(_sheet_path(), "jump_up", ch) and CharacterSheets.supports(_sheet_path(), "fall_down", ch):
		return true
	CharacterSheets.warn_once("hop:" + _char_id(), "%s has no jump_up / fall_down frames on %s; no hop." % [display_name, _sheet_path()])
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
		draw_set_transform(Vector2(0 if _moving else _share_off, -_hop_off - _sit_lift))
		_draw_character(f)
		if not _fish_spot.is_empty() and not _moving and _activity == "job" and not _hop_active:
			_draw_rod(f)
		_draw_carry_prop(f)
		_draw_work_prop(f)
		_draw_bag(f)
		if role == Role.CANDIDATE:
			var ctop := _bubble_top() + Tuning.HOP_HEIGHT
			draw_circle(Vector2(0, ctop), 5.5, Color.WHITE)
			draw_line(Vector2(0, ctop - 3), Vector2(0, ctop), Color(0.85, 0.2, 0.2), 2.0)
			draw_line(Vector2(0, ctop + 2), Vector2(0, ctop + 3), Color(0.85, 0.2, 0.2), 2.0)
		return
	_placeholder(step, f)
	_draw_carry_prop(f)
	_draw_work_prop(f)
	_draw_bag(f)
	if role == Role.CANDIDATE:
		# A speech bubble with "!" so the one waiting person is easy to spot.
		var top := -36.0
		draw_circle(Vector2(0, top), 5.5, Color.WHITE)
		draw_line(Vector2(0, top - 3), Vector2(0, top), Color(0.85, 0.2, 0.2), 2.0)
		draw_line(Vector2(0, top + 2), Vector2(0, top + 3), Color(0.85, 0.2, 0.2), 2.0)
	elif _resting and not _moving:
		draw_string(ThemeDB.fallback_font, Vector2(6, -30.0), "z",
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


## No work object yet: now and then a bubble with its icon says what this resident is waiting for (pooled, rate limited).
var _owed_next_ms := 0


func _owed_bubble() -> void:
	var now := Time.get_ticks_msec()
	if now < _owed_next_ms or terrarium.bubbles == null:
		return
	var o := Worksites.owed(archetype)
	if o.is_empty():
		return
	_owed_next_ms = now + int(Tuning.OWED_BUBBLE_REPEAT * 1000.0)
	terrarium.bubbles.show_bubble(self, o[0])
	Hints.fire("owed", {"who": self, "icon": o[0]})

## A worksite job (the farmer): do the next step the object needs (till, plant, water, harvest) at its stand tile.
## Nothing to do right now (the crops are growing), or no object (the island had no room): an activity instead.
func _start_worksite_cycle() -> void:
	var ws := Worksites.for_owner(archetype)
	if ws == null:
		_owed_bubble()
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
var _target_stand := IslandMap.NO_CELL  # a gardener's tile beside the weed


func _release_target() -> void:
	if _target_kind != "" and terrarium != null:
		terrarium.release_target(_target_cell, get_instance_id())
		if _target_stand != IslandMap.NO_CELL:
			terrarium.release_target(_target_stand, get_instance_id())
	_target_kind = ""
	_target_stand = IslandMap.NO_CELL


## One cycle: claim the nearest weed / litter, walk to it, work for `dur`, then remove it if it is still there (it may
## have been removed meanwhile; then there is simply nothing to do). Nothing to work on: stroll about on duty.
## Debug: divides the gardener's / sweeper's cycle time.
static var debug_service_speed := 1.0


func _start_target_cycle(job: Dictionary, dur: float) -> void:
	dur /= debug_service_speed
	var kind := str(job.get("spot", ""))
	if kind == "weed":
		_start_weed_cycle(job, dur)
		return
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


## The gardener's cycle: walk to the free tile BESIDE the weed, face it, sit down with the shears (work_animation "sit" and the prop) for
## `dur`, then the weed is cut at the end of the cycle. A weed with no usable neighbour tile is skipped; none at all: stroll about on duty.
func _start_weed_cycle(job: Dictionary, dur: float) -> void:
	var pick := terrarium.pick_weed_job(position, get_instance_id())
	if pick.is_empty():
		_go_to_spot("anywhere", func() -> void:
			_after_wait = _finish_cycle.bind(job)
			_begin_wait(dur))
		return
	_target_kind = "weed"
	_target_cell = pick["cell"]
	_target_stand = pick["stand"]
	var weed_pos := terrarium.map.anchor(_target_cell)
	walk_to(terrarium.map.anchor(_target_stand), func() -> void:
		var dx := weed_pos.x - position.x
		if absf(dx) > 0.5:
			_facing = signf(dx)
		queue_redraw()
		_after_wait = func() -> void:
			terrarium.work_target("weed", _target_cell)
			_release_target()
			_finish_cycle(job)
		_begin_wait(dur))


## Debug: stop what they are doing and go stand near `c` for a while (soft claim like any "stand around" choice).
func debug_stand_near(c: Vector2i, game_seconds := 12.0) -> void:
	if _leaving:
		return
	_timer.stop()
	_after_wait = Callable()
	_end_inside()
	_walk_stand(c, func() -> void: _begin_wait(game_seconds))


## Something was just placed on `cells`: leave them. A character standing on them steps to the nearest free tile and carries on with
## what they were doing (the wait goes on where it was); anyone walking re-plans the rest of the way around the new object.
func step_aside(cells: Array[Vector2i]) -> void:
	if _inside or terrarium == null:
		return
	var map := terrarium.map
	if _moving and not _path.is_empty():
		var dest: Vector2 = _path[_path.size() - 1]
		if cells.has(terrarium.pos_to_cell(dest)):  # the place they were heading for is gone: the nearest free tile instead
			dest = map.anchor(terrarium.soft.pick(self, map.nearest_walkable(terrarium.pos_to_cell(dest))))
		_walk_raw(dest, _then)
		return
	if not cells.has(cell):
		return
	var best := IslandMap.NO_CELL
	var best_d := 1000000
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			var n := cell + Vector2i(dx, dy)
			if cells.has(n) or not map.is_walkable(n):
				continue
			var d := dx * dx + dy * dy
			if d < best_d:
				best_d = d
				best = n
	if best == IslandMap.NO_CELL:
		return
	var left := _timer.time_left if not _timer.is_stopped() else 0.0
	_timer.stop()
	_walk_stand(best, func() -> void:
		_begin_wait(1.0)
		if left > 0.0:
			_timer.start(left)
		queue_redraw())
