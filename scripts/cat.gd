class_name Cat
extends Resident
## The cat who lives on the island: a humanoid cat driven by a small state machine.
##
##   IDLE ──> WANDER ───────────────┐
##     │  └─> WALK_TO_SPOT ─> FISH  ├─> back to IDLE
##     │  └─> WALK_TO_SPOT ─> NAP ──┘
##     └── (click, from any state) ─> REACT ─> resumes what it was doing
##
## Art: each animation in ANIMATIONS is a sprite sheet "cat.<name>" declared in art/sprites.json
## (PNGs in art/cat/); one that is missing is drawn from the placeholder shapes below. See
## ART_GUIDE.md. Cost: nothing runs per frame while the cat sits, naps or idles (unless her
## art gives that animation more than one frame).

signal reacted
const CATCH_COLOR := Color(0.6, 0.85, 1.0)
signal caught(units: int)  # a catch came up and went into her hands

enum State { IDLE, WANDER, WALK_TO_SPOT, FISH, NAP, REACT, DELIVER }

## The animation slots real art should provide.
const ANIMATIONS := ["idle", "walk", "sit", "fish", "nap", "react"]

const FUR := Color(0.93, 0.62, 0.28)
const FUR_DARK := Color(0.76, 0.44, 0.17)
const CREAM := Color(0.99, 0.91, 0.76)
const TUNIC := Color(0.28, 0.56, 0.62)
const TUNIC_DARK := Color(0.20, 0.42, 0.48)
const PANTS := Color(0.36, 0.32, 0.50)
const INK := Color(0.16, 0.12, 0.12)
const PINK := Color(0.96, 0.60, 0.65)

var state := State.IDLE
var facing := 1.0  # 1 = right, -1 = left
var stamina := 1.0
var mood := 0.5
## When on, the sitting cat plays "fish" (rod out, line hanging) instead of "sit".
var fishing_enabled := Tuning.FISHING_ENABLED

var _pending := State.IDLE  # what to do on arriving at a spot
var _spot := {}
var _target := Vector2.ZERO
## Waypoints still to walk to reach _target (found by grid pathfinding around cliffs and obstacles).
var _path := PackedVector2Array()
var _state_len := 0.0  # game seconds the current timed state was set for
var _resume := State.IDLE  # state to go back to after a click
var _resume_left := 0.0  # game seconds that state had left when the click interrupted it
var _saved := {}  # state from the save file, applied in _ready
var _last_pick := -1  # last activity chosen (0 wander, 1 fish, 2 nap), to avoid repeats
var _timer: Timer
var _bite_timer: Timer
var _bite_t := 0.0  # 1 -> 0 while the bobber is bobbing, before the catch comes up
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _react_t := 0.0
var _anim := "idle"
var _f := 1.0  # facing used while drawing
var _shown_frame := -1  # art frame last drawn (idle animations redraw only when it changes)
## Set only by tools/make_placeholders.gd: no brain, just poses to render into sprite sheets.
var bare := false

func _init() -> void:
	display_name = Tuning.CAT_NAME
	resident_id = "cat"
	archetype = "cat"


func _ready() -> void:
	if bare:
		return
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_timer)
	add_child(_timer)
	_bite_timer = Timer.new()
	_bite_timer.one_shot = true
	_bite_timer.timeout.connect(_on_bite_timer)
	add_child(_bite_timer)
	_rng.randomize()
	set_process(false)
	cell = terrarium.pos_to_cell(position)
	if not _restore():
		_enter(State.IDLE)


# ------------------------------------------------------------------ public

func react() -> void:
	if state != State.REACT:
		_resume = state
		_resume_left = _timer.time_left * TimeSystem.speed() if not _timer.is_stopped() else 0.0
	_timer.stop()
	mood = minf(1.0, mood + Tuning.CAT_MOOD_PER_CLICK)
	terrarium.spawn_fx("heart", position + Vector2(0, -14) * Tuning.FIXED_SCALE)
	Sfx.play("cat_react")
	_enter(State.REACT)
	reacted.emit()


## True if a point (island-local) is on the cat's body.
func hit_test(local_pos: Vector2) -> bool:
	var sh := _sheet()
	if sh != null:
		# Real art: the sprite's own rectangle, scaled the way it is drawn.
		var k := float(sh.scale)
		return Rect2(position - sh.pivot * k, Vector2(sh.frame) * k).has_point(local_pos)
	return Rect2(position + Vector2(-22, -66) * Tuning.FIXED_SCALE, Vector2(44, 76) * Tuning.FIXED_SCALE).has_point(local_pos)


func status_text() -> String:
	var s := ""
	match state:
		State.IDLE:
			s = "Standing around"
		State.WANDER:
			s = "Out for a stroll"
		State.WALK_TO_SPOT:
			s = "Heading to the edge" if _pending == State.FISH else "Looking for a cosy spot"
		State.FISH:
			s = "Fishing" if fishing_enabled else "Sitting at the edge"
		State.NAP:
			s = "Napping"
		State.REACT:
			s = "Delighted"
		State.DELIVER:
			s = "Handing in the catch"
	s += carry_text()
	if mood > 0.75:
		s += " (happy)"
	elif mood < 0.25:
		s += " (grumpy)"
	return s


## Saved so that closing and reopening the game puts her back doing the same thing.
func get_state() -> Dictionary:
	# A click mid-reaction saves what she was doing before it.
	var s := _resume if state == State.REACT else state
	if s == State.DELIVER:
		s = State.IDLE  # the hand-off is not resumed: she just carries on and delivers at her next choice
	var spot_data := {}
	if not _spot.is_empty():
		var off: Vector2 = _spot["offset"]
		spot_data = {"cell": [_spot["cell"].x, _spot["cell"].y], "facing": _spot["facing"],
			"offset": [off.x, off.y]}
	return {
		"x": position.x, "y": position.y, "facing": facing,
		"stamina": stamina, "mood": mood,
		"state": s, "pending": _pending,
		"tx": _target.x, "ty": _target.y, "spot": spot_data,
		# Game seconds left on the current timed state.
		"left": _resume_left if state == State.REACT else (_timer.time_left * TimeSystem.speed() if not _timer.is_stopped() else 0.0),
		"last_pick": _last_pick,
		"carry": carry,
	}


## Called before the cat enters the tree; the state is applied in _ready (see _restore).
func set_state(d: Dictionary) -> void:
	_saved = d
	if d.has("x") and d.has("y"):
		position = Vector2(float(d["x"]), float(d["y"]))
	var f := float(d.get("facing", facing))
	facing = 1.0 if f >= 0.0 else -1.0
	stamina = clampf(float(d.get("stamina", stamina)), 0.0, 1.0)
	mood = clampf(float(d.get("mood", mood)), 0.0, 1.0)
	_last_pick = int(d.get("last_pick", -1))
	carry = maxi(0, int(d.get("carry", 0)))


## Puts her back in the saved state. Returns false if the save has none (older saves).
func _restore() -> bool:
	if not _saved.has("state"):
		return false
	var s := clampi(int(_saved["state"]), 0, State.size() - 1) as State
	_resume = State.IDLE
	match s:
		State.WANDER, State.WALK_TO_SPOT:
			_target = Vector2(float(_saved.get("tx", position.x)), float(_saved.get("ty", position.y)))
			_pending = clampi(int(_saved.get("pending", State.IDLE)), 0, State.size() - 1) as State
			var sp: Dictionary = _saved.get("spot", {})
			if s == State.WALK_TO_SPOT:
				if not (sp.has("cell") and sp.has("offset")):
					return false  # a walk to a spot without a spot cannot be resumed
				_spot = {"cell": Vector2i(int(sp["cell"][0]), int(sp["cell"][1])),
					"facing": float(sp.get("facing", 1.0)),
					"offset": Vector2(float(sp["offset"][0]), float(sp["offset"][1]))}
			state = s
			_begin_walk()
			_apply_anim()
		State.IDLE, State.FISH, State.NAP:
			state = s
			_start_timer(maxf(1.0, float(_saved.get("left", 5.0))))
			_apply_anim()
		_:
			return false  # REACT is never saved
	return true


# ------------------------------------------------------------ state machine

func _enter(s: State) -> void:
	state = s
	if s != State.WALK_TO_SPOT and s != State.FISH and s != State.REACT:
		release_fish_spot()
	_bite_timer.stop()
	_bite_t = 0.0
	match s:
		State.IDLE:
			_start_timer(randf_range(Tuning.CAT_IDLE_MIN, Tuning.CAT_IDLE_MAX))
		State.WANDER:
			_target = terrarium.cell_to_pos(
				terrarium.cat_wander_cell(cell, Tuning.CAT_WANDER_RADIUS))
			_begin_walk()
		State.WALK_TO_SPOT:
			_begin_walk()
		State.FISH:
			_start_timer(randf_range(Tuning.CAT_SIT_MIN, Tuning.CAT_SIT_MAX))
			_schedule_bite()
		State.NAP:
			_start_timer(randf_range(Tuning.CAT_NAP_MIN, Tuning.CAT_NAP_MAX))
		State.REACT:
			_react_t = 1.0
			set_process(true)
		State.DELIVER:
			_start_timer(Tuning.DELIVERY_SECONDS)  # standing at the door, handing the catch over
	_apply_anim()


## Timed states cost nothing while they wait: a Timer, not a per-frame countdown.
func _start_timer(game_seconds: float) -> void:
	_state_len = game_seconds
	_timer.start(maxf(0.05, game_seconds / TimeSystem.speed()))


func _on_timer() -> void:
	match state:
		State.IDLE:
			stamina = maxf(0.0, stamina - Tuning.CAT_STAMINA_REST_DRAIN * _state_len)
			_drift_mood(_state_len)
			_choose_next()
		State.FISH:
			_end_fish_session(_state_len)
		State.NAP:
			stamina = minf(1.0, stamina + Tuning.CAT_STAMINA_NAP_RESTORE * _state_len)
			_drift_mood(_state_len)
			_enter(State.IDLE)
		State.DELIVER:
			hand_over()
			_enter(State.IDLE)


## She stops fishing (the session ran out, her hands are full, or the store is full) after `spent` game
## seconds. REST RULE: she hands in what she carries first, unless the store has no room (then she keeps it).
func _end_fish_session(spent: float) -> void:
	stamina = maxf(0.0, stamina - Tuning.CAT_STAMINA_REST_DRAIN * spent)
	_drift_mood(spent)
	_timer.stop()
	if carry > 0 and Economy.space() > 0:
		_go_deliver()
	else:
		_enter(State.IDLE)


## Walk to the cell in front of the door and hand over what she carries (the DELIVER state).
func _go_deliver() -> void:
	var e := terrarium.map.entrance
	if e == IslandMap.NO_CELL:
		hand_over()
		_enter(State.IDLE)
		return
	_walk_to_spot({"cell": e, "facing": facing, "offset": terrarium.map.anchor(e) - terrarium.cell_to_pos(e)},
		State.DELIVER)


func _choose_next() -> void:
	# REST RULE: before choosing anything else she hands in what she carries, if the store has room.
	if carry > 0 and Economy.space() > 0:
		_go_deliver()
		return
	if stamina < Tuning.CAT_TIRED_BELOW:
		_go_nap()
		return
	var nap_weight := Tuning.CAT_WEIGHT_NAP
	if TimeSystem.is_night():
		nap_weight *= Tuning.CAT_NIGHT_NAP_BOOST
	var weights := [Tuning.CAT_WEIGHT_WANDER, Tuning.CAT_WEIGHT_FISH, nap_weight, Tuning.CAT_WEIGHT_IDLE]
	# Never fish or nap twice in a row: she should move on to something else.
	if _last_pick == 1 or _last_pick == 2:
		weights[_last_pick] = 0.0
	# A resource job waits while the store is full (and resumes below the resume threshold).
	if Economy.jobs_paused():
		weights[1] = 0.0
	var total := 0.0
	for w in weights:
		total += w
	var r := randf() * total
	var pick := weights.size() - 1
	for i in weights.size():
		r -= weights[i]
		if r <= 0.0:
			pick = i
			break
	_last_pick = pick if pick < 3 else -1
	match pick:
		0:
			_enter(State.WANDER)
		1:
			_go_fish()
		2:
			_go_nap()
		_:
			_enter(State.IDLE)


func _go_fish() -> void:
	var spot := terrarium.cat_edge_spot(cell)
	if spot.is_empty():
		_enter(State.IDLE)  # no reachable cliff edge right now
	else:
		_fish_cell = spot["cell"]  # claimed in Terrarium.cat_edge_spot
		_walk_to_spot(spot, State.FISH)


## The fishing spot she holds (see Terrarium.claim_fishing_spot): released when she stops fishing.
var _fish_cell := Vector2i(-1, -1)


func release_fish_spot() -> void:
	if _fish_cell != Vector2i(-1, -1):
		terrarium.map.occ.release(_fish_cell, Terrarium.CAT_CLAIM)
		_fish_cell = Vector2i(-1, -1)


## After loading a save in the middle of a fishing session: she holds the spot she stands on.
func reclaim_fish_spot() -> void:
	if state == State.FISH:
		_fish_cell = terrarium.pos_to_cell(position)
		terrarium.map.occ.claim(_fish_cell, Terrarium.CAT_CLAIM)


func _go_nap() -> void:
	var spot := terrarium.cat_nap_spot()
	if spot.is_empty():
		_enter(State.IDLE)
	else:
		_walk_to_spot(spot, State.NAP)


func _walk_to_spot(spot: Dictionary, then: State) -> void:
	_spot = spot
	_pending = then
	_target = terrarium.cell_to_pos(spot["cell"]) + spot["offset"]
	_enter(State.WALK_TO_SPOT)


func _begin_walk() -> void:
	_timer.stop()
	_path = terrarium.find_path(position, _target)
	if _path.is_empty():
		# Nowhere reachable to go: stay put and carry on with something else.
		_target = position
		_spot = {}
		_pending = State.IDLE
		_path = PackedVector2Array([position])
	else:
		_target = _path[_path.size() - 1]
	if absf(_path[0].x - position.x) > 1.0:
		facing = signf(_path[0].x - position.x)
	set_process(true)


func _arrive() -> void:
	position = _target
	cell = terrarium.pos_to_cell(position)
	if state == State.WALK_TO_SPOT and not _spot.is_empty():
		facing = _spot["facing"]
		var next := _pending
		_spot = {}
		_enter(next)
	else:
		_enter(State.IDLE)


func _after_react() -> void:
	match _resume:
		State.WANDER, State.WALK_TO_SPOT:
			state = _resume  # keep walking to the same target
			_apply_anim()
		_:
			# IDLE, FISH, NAP carry on with the time they had left.
			state = _resume
			_start_timer(maxf(1.0, _resume_left))
			if state == State.FISH:
				_schedule_bite()
			_apply_anim()


# ---------------------------------------------------------------- fishing

## The next bite comes after a random wait. A Timer, so waiting costs nothing.
func _schedule_bite() -> void:
	if not fishing_enabled:
		return
	_bite_t = 0.0
	_bite_timer.start(maxf(0.05, randf_range(Tuning.FISH_WAIT_MIN, Tuning.FISH_WAIT_MAX)
		/ TimeSystem.speed()))


func _on_bite_timer() -> void:
	if state == State.FISH:
		_bite_t = 1.0  # the bobber bobs for a moment, then the catch comes up
		set_process(true)


## Where the hook hangs, relative to the cat's feet.
func hook_local() -> Vector2:
	var tip := Vector2(Tuning.CAT_ROD_TIP.x * facing, Tuning.CAT_ROD_TIP.y)
	var bob := absf(sin(_t * 16.0)) * 6.0 if _bite_t > 0.0 else 0.0
	return tip + Vector2(0, Tuning.FISH_LINE_LENGTH + bob)


## A catch comes up: it goes into her hands (jobs.json "fishing" yield, capped by what she can carry). Returns
## true if she keeps fishing; false if she stopped (her hands are full, or the store is full: a resource
## job finishes its current action, then stops), in which case the next state has already begun.
func _catch() -> bool:
	var taken := receive(job_yield())
	mood = minf(1.0, mood + 0.04)
	var at := position + hook_local()
	terrarium.spawn_fx("fish_pop", at, {"color": CATCH_COLOR, "text": "+%d" % taken, "dir": -facing})
	Sfx.play("fish_catch")
	caught.emit(taken)
	if Economy.jobs_paused() or carry + job_yield() > carry_capacity():
		_end_fish_session(_state_len - _timer.time_left * TimeSystem.speed())
		return false
	return true


func _drift_mood(game_seconds: float) -> void:
	mood = move_toward(mood, 0.5, Tuning.CAT_MOOD_DRIFT * game_seconds)


# --------------------------------------------------------------- per frame

## Only runs while walking or reacting; the cat switches it off otherwise.
func _process(delta: float) -> void:
	_t += delta
	match state:
		State.REACT:
			_react_t -= delta / Tuning.CAT_REACT_SECONDS
			if _react_t <= 0.0:
				_react_t = 0.0
				_after_react()
		State.WANDER, State.WALK_TO_SPOT:
			_walk()
		State.FISH:
			# Per-frame only while the bobber bobs (or her art animates); then the catch comes up.
			if _bite_t > 0.0:
				_bite_t -= delta / Tuning.FISH_BITE_SECONDS
				if _bite_t <= 0.0:
					_bite_t = 0.0
					if _catch():
						_schedule_bite()
						_sleep_unless_animated()
			else:
				_sleep_unless_animated()
		_:
			_sleep_unless_animated()
	# A resting pose with an animated sheet redraws only when its frame changes.
	var sh := _sheet() if _art_animated() else null
	if sh == null or _bite_t > 0.0 or _art_frame(sh) != _shown_frame:
		queue_redraw()


func _sleep_unless_animated() -> void:
	if not _art_animated():
		set_process(false)


var _touch_cell := Vector2i(-99, -99)
var _touch_pos := Vector2.ZERO


## The foliage bends when she enters a new tile, or after she has walked a short way.
func _touch_grass(dir: Vector2) -> void:
	if cell != _touch_cell or position.distance_to(_touch_pos) >= Tuning.PUSH_STEP_DISTANCE:
		_touch_cell = cell
		_touch_pos = position
		Wind.touch(position, dir.normalized(), Tuning.CAT_PUSH)


func _walk() -> void:
	var dt := TimeSystem.game_delta
	var tired_factor := lerpf(0.6, 1.0, stamina)
	var step := Tuning.CAT_SPEED * tired_factor * dt
	stamina = maxf(0.0, stamina - Tuning.CAT_STAMINA_WALK_DRAIN * dt)
	if _path.is_empty():
		_arrive()
		return
	var to := _path[0] - position
	if to.length() <= step:
		position = _path[0]
		_path.remove_at(0)
		cell = terrarium.pos_to_cell(position)
		_touch_grass(to)
		if _path.is_empty():
			_arrive()
		return
	position += to.normalized() * step
	cell = terrarium.pos_to_cell(position)
	_touch_grass(to)
	if absf(to.x) > 1.0:
		facing = signf(to.x)


# -------------------------------------------------------------------- art

func _anim_for(s: State) -> String:
	match s:
		State.WANDER, State.WALK_TO_SPOT:
			return "walk"
		State.FISH:
			return "fish" if fishing_enabled else "sit"
		State.NAP:
			return "nap"
		State.REACT:
			return "react"
	return "idle"


func _apply_anim() -> void:
	_anim = _anim_for(state)
	_shown_frame = -1
	if _art_animated():
		set_process(true)
	queue_redraw()


## The sheet for the current animation, or null (no art: the placeholder is drawn).
func _sheet() -> Art.Sheet:
	return Art.sheet("cat." + _anim)


## True if the art for a still pose (idle, sit, fish, nap) has several frames to play. That is
## the one case where a resting cat needs per-frame updates; "Off" motion keeps her still.
func _art_animated() -> bool:
	if state == State.WANDER or state == State.WALK_TO_SPOT or state == State.REACT:
		return false  # these already run every frame
	var sh := _sheet()
	return sh != null and sh.count > 1 and sh.fps > 0.0 and Settings.motion < 2


## The art frame to show now: walking and idling follow time, the react jump follows its progress.
func _art_frame(sh: Art.Sheet) -> int:
	if state == State.REACT:
		return clampi(int((1.0 - _react_t) * sh.count), 0, sh.count - 1)
	return sh.frame_at(_t)


## Draws the current animation frame from art. False if there is none.
func _draw_art() -> bool:
	var sh := _sheet()
	if sh == null:
		return false
	_shown_frame = _art_frame(sh)
	return Art.draw(self, "cat." + _anim, _shown_frame, Vector2.ZERO, facing < 0.0)


# ------------------------------------------------------- placeholder drawing

func _draw() -> void:
	# The line hangs from Tuning.CAT_ROD_TIP whether the cat is placeholder or real art.
	if state == State.FISH and fishing_enabled:
		_draw_line()
	if _draw_art():
		_draw_carry_prop(facing)
		return
	_f = facing
	_ellipse(Vector2.ZERO, 15, 6, Color(0, 0, 0, 0.2))
	match _anim:
		"walk":
			_pose_stand(true, 0.0, false)
		"sit":
			_pose_sit(false)
		"fish":
			_pose_sit(true)
		"nap":
			_pose_nap()
		"react":
			_pose_stand(false, sin(_react_t * PI) * 16.0, true)
		_:
			_pose_stand(false, 0.0, false)


## Fishing line, bobber and hook, hanging in open air below the island edge.
func _draw_line() -> void:
	var tip := Vector2(Tuning.CAT_ROD_TIP.x * facing, Tuning.CAT_ROD_TIP.y)
	var hook := hook_local()
	var tug := sin(_t * 22.0) * 2.5 * _bite_t if _bite_t > 0.0 else 0.0
	hook.x += tug
	draw_line(tip, hook, Color(1, 1, 1, 0.8), 1.2)
	var bob := hook - Vector2(0, 14) * Tuning.FIXED_SCALE
	bob.x = lerpf(tip.x, hook.x, 0.82)
	draw_circle(bob, 4.5, Color(0.96, 0.96, 0.96))
	draw_circle(bob + Vector2(0, -1.5), 3.3, Color(0.92, 0.25, 0.25))
	draw_line(hook, hook + Vector2(0, 5), Color(0.8, 0.8, 0.85), 1.2)


## Point in the cat's own space; x is mirrored with the facing.
func _p(x: float, y: float) -> Vector2:
	return Vector2(x * _f, y)


func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	draw_set_transform(c, 0.0, Vector2(rx, ry))
	draw_circle(Vector2.ZERO, 1.0, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _pose_stand(walking: bool, jump: float, cheering: bool) -> void:
	var phase := _t * 9.0
	var swing := sin(phase) * 5.0 if walking else 0.0
	var lift := -(absf(sin(phase)) * 2.0 if walking else 0.0) - jump
	# Tail.
	var tail := PackedVector2Array([
		_p(-7, -24 + lift), _p(-17, -26 + lift),
		_p(-23, -36 + lift), _p(-20, -46 + lift + (sin(phase * 0.5) * 3.0 if walking else 0.0))])
	draw_polyline(tail, FUR_DARK, 5.0, true)
	draw_circle(tail[3], 3.0, CREAM)
	# Far arm, legs, body, near arm, head.
	var far_hand := _p(-12, -57 + lift) if cheering else _p(-9 + swing * 0.6, -28 + lift)
	draw_line(_p(-6, -40 + lift), far_hand, FUR_DARK, 4.0)
	draw_line(_p(-3, -20 + lift), _p(-3 + swing, -2), PANTS, 6.0)
	draw_line(_p(4, -20 + lift), _p(4 - swing, -2), PANTS, 6.0)
	_ellipse(_p(-3 + swing, -2), 5, 3, FUR_DARK)
	_ellipse(_p(4 - swing, -2), 5, 3, FUR_DARK)
	_ellipse(_p(0, -31 + lift), 9, 12, TUNIC)
	draw_line(_p(-8, -26 + lift), _p(8, -26 + lift), TUNIC_DARK, 2.0)
	var near_hand := _p(13, -58 + lift) if cheering else _p(9 - swing * 0.6, -27 + lift)
	draw_line(_p(6, -40 + lift), near_hand, FUR, 4.0)
	_head(_p(2, -53 + lift), false, cheering)
	if cheering:
		draw_string(ThemeDB.fallback_font, _p(-3, -76 + lift), "!", HORIZONTAL_ALIGNMENT_LEFT,
			-1, 18, Color(1.0, 0.85, 0.3))


func _pose_sit(with_rod: bool) -> void:
	draw_polyline(PackedVector2Array([_p(-8, -6), _p(-20, -4), _p(-27, -11)]), FUR_DARK, 5.0, true)
	draw_line(_p(-4, -9), _p(14, -4), PANTS, 6.0)
	_ellipse(_p(17, -3), 5, 3, FUR_DARK)
	draw_line(_p(-6, -30), _p(-6, -14), FUR_DARK, 4.0)
	_ellipse(_p(0, -21), 9, 12, TUNIC)
	draw_line(_p(-8, -16), _p(8, -16), TUNIC_DARK, 2.0)
	if with_rod:
		draw_line(_p(6, -30), _p(17, -23), FUR, 4.0)
		draw_line(_p(14, -24), _p(Tuning.CAT_ROD_TIP.x, Tuning.CAT_ROD_TIP.y), Color(0.45, 0.30, 0.18), 2.0)
	else:
		draw_line(_p(6, -30), _p(12, -13), FUR, 4.0)
	_head(_p(2, -42), false, false)


func _pose_nap() -> void:
	draw_polyline(PackedVector2Array([_p(18, -8), _p(27, -13), _p(23, -21), _p(14, -18)]),
		FUR_DARK, 5.0, true)
	_ellipse(_p(2, -8), 17, 8, TUNIC)
	_ellipse(_p(15, -6), 6, 4, PANTS)
	draw_line(_p(-4, -10), _p(6, -4), FUR, 4.0)
	_head(_p(-16, -10), true, false)
	var font := ThemeDB.fallback_font
	draw_string(font, _p(-8, -30), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.85))
	draw_string(font, _p(0, -40), "Z", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.7))


## Head, ears and face centred on `c` (already in cat space).
func _head(c: Vector2, asleep: bool, open_mouth: bool) -> void:
	var f := _f
	# Ears.
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-8 * f, -7), c + Vector2(-6 * f, -18), c + Vector2(0, -9)]), FUR)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(-6.5 * f, -8), c + Vector2(-5.5 * f, -14.5), c + Vector2(-2 * f, -9.5)]), PINK)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(3 * f, -10), c + Vector2(8 * f, -18), c + Vector2(11 * f, -6)]), FUR)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(5 * f, -10.5), c + Vector2(8 * f, -15), c + Vector2(9.5 * f, -8)]), PINK)
	# Head and face.
	draw_circle(c, 11.0, FUR)
	_ellipse(c + Vector2(6 * f, 4), 5, 4, CREAM)
	for ex in [0.0, 8.0]:
		var e := c + Vector2(ex * f, -1)
		if asleep:
			draw_line(e + Vector2(-2, 0), e + Vector2(2, 0), INK, 1.5)
		else:
			draw_circle(e, 2.0, INK)
			draw_circle(e + Vector2(0.6 * f, -0.7), 0.7, Color.WHITE)
	draw_circle(c + Vector2(9.5 * f, 2.5), 1.4, PINK)
	if open_mouth:
		_ellipse(c + Vector2(7 * f, 6.5), 2, 2.5, INK)
	else:
		draw_line(c + Vector2(7 * f, 5), c + Vector2(9 * f, 6.5), INK, 1.0)
	draw_line(c + Vector2(11 * f, 3), c + Vector2(18 * f, 1), Color(1, 1, 1, 0.6), 1.0)
	draw_line(c + Vector2(11 * f, 4.5), c + Vector2(18 * f, 5.5), Color(1, 1, 1, 0.6), 1.0)
