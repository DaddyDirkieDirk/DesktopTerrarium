extends Node
## The floating bus, its visitors, the one waiting would-be resident and the residents so far.
##
## A visit: the bus slides in to the dock, passengers step off one by one (1 to BUS_PASSENGERS_MAX).
## Visitors wander for a while and walk back to the bus; the bus leaves when they are aboard. If no
## candidate is waiting (and there is room), the first passenger may be a CANDIDATE: they walk to the
## home's door and wait there, for as long as it takes, until the player welcomes them or says "not now".
## While a candidate waits, every other passenger is only a visitor, so the island fills slowly.
##
## Everything runs on REAL play seconds from Terrarium's tick (clamped to 5 s there), never while the
## game is closed. A visit that is under way when the game closes is simply over on the next start.

signal candidate_clicked(v: Person)
signal changed

enum Phase { IDLE, ARRIVING, DWELL, DEPARTING }

const NAMES := ["Pip", "Juniper", "Moss", "Tansy", "Bramble", "Wren", "Clover", "Otto", "Fennel", "Saffron",
	"Thistle", "Nettle", "Basil", "Marlow", "Poppy", "Rowan", "Sorrel", "Quill", "Hazel", "Dill"]

var terrarium: Terrarium
var bus: Bus
## Off in the idle-cost benchmark: buses are short events, not part of the resting cost.
var enabled := true
var phase := Phase.IDLE
## Visitors and the waiting candidate currently on the island (residents live in Residents).
var visitors: Array[Person] = []
var candidate_node: Person
var candidate_record := {}  # {name, hue} while someone waits (saved)

var _next_in := 0.0
var _dwell := 0.0
var _unloading := 0
var _force_candidate := false
var _rng := RandomNumberGenerator.new()
var _name_counter := 0


func _ready() -> void:
	_rng.randomize()
	_next_in = _rng.randf_range(Tuning.VISIT_FIRST_MIN, Tuning.VISIT_FIRST_MAX)


func attach(t: Terrarium) -> void:
	terrarium = t


func has_dock() -> bool:
	return terrarium != null and terrarium.map.pier_cell != IslandMap.NO_CELL


## The platform's outer end: where passengers step on and off.
func door_cell() -> Vector2i:
	var e := terrarium.map.pier_cell
	return e + Vector2i(0, IslandPlots.PIER_D)


# ------------------------------------------------------------------ clock

## Called by Terrarium's tick with the real seconds since the last one.
func advance(real: float) -> void:
	if not enabled or not has_dock():
		return
	for v in visitors.duplicate():
		if v.role == Person.Role.VISITOR:
			v.stay_left -= real
			if v.stay_left <= 0.0:
				v.leave()
	match phase:
		Phase.IDLE:
			_next_in -= real
			if _next_in <= 0.0:
				start_visit()
		Phase.DWELL:
			_dwell += real
			if _dwell >= Tuning.VISIT_DWELL_CAP:
				for v in visitors.duplicate():
					if v.role == Person.Role.VISITOR:
						v.leave()
			if _dwell >= Tuning.VISIT_DWELL_CAP + Tuning.VISIT_DWELL_FORCE:
				for v in visitors.duplicate():
					if v.role == Person.Role.VISITOR:
						v.remove()
			_check_departure()


# ------------------------------------------------------------------ a visit

func start_visit() -> void:
	if phase != Phase.IDLE or not has_dock():
		return
	phase = Phase.ARRIVING
	if bus == null or not is_instance_valid(bus):
		bus = Bus.new()
		terrarium.add_child(bus)
		bus.arrived.connect(_on_arrived)
		bus.departed.connect(_on_departed)
	var stop := _bus_stop()
	var start := _bus_start(stop)
	_set_lane(start, stop)
	bus.arrive(start, stop)
	changed.emit()


func _on_arrived() -> void:
	phase = Phase.DWELL
	_dwell = 0.0
	var n := _rng.randi_range(1, Tuning.BUS_PASSENGERS_MAX)
	var want_candidate := candidate_node == null and candidate_record.is_empty() \
		and Residents.people_count() < Tuning.MAX_RESIDENTS \
		and (_force_candidate or _rng.randf() < Tuning.CANDIDATE_CHANCE)
	_force_candidate = false
	_unloading = n
	for i in n:
		get_tree().create_timer(float(i) * Tuning.BUS_UNLOAD_GAP).timeout.connect(
			_unload_one.bind(want_candidate and i == 0))
	changed.emit()


func _unload_one(as_candidate: bool) -> void:
	_unloading = maxi(0, _unloading - 1)
	if phase != Phase.DWELL or terrarium == null:
		return
	# A would-be resident is one person from the pool who does not live here yet (nobody left: a plain visitor).
	var arch := Residents.pick_candidate(_rng) if as_candidate else ""
	as_candidate = arch != ""
	var v := _spawn(Residents.entry_name(arch) if as_candidate else _new_name(), _rng.randf(),
		terrarium.map.anchor(door_cell()), Person.Role.CANDIDATE if as_candidate else Person.Role.VISITOR)
	v.archetype = arch
	var own_look := Residents.look_of(arch)
	v.look = own_look if own_look != "" else Residents.pick_look(_rng)
	v.modulate.a = 0.0
	create_tween().tween_property(v, "modulate:a", 1.0, 0.4)
	if as_candidate:
		candidate_node = v
		candidate_record = {"name": v.display_name, "hue": v.hue, "archetype": arch, "look": v.look}
		v.wait_at_door()
	else:
		v.stay_left = _rng.randf_range(Tuning.VISIT_STAY_MIN, Tuning.VISIT_STAY_MAX)
		Shop.roll_visitor(v, _rng)
		if v.shopper:
			Shop.join(v)
		else:
			v.start_wandering()
	changed.emit()


func _check_departure() -> void:
	if phase != Phase.DWELL or _unloading > 0:
		return
	for v in visitors:
		if v.role == Person.Role.VISITOR:
			return
	phase = Phase.DEPARTING
	bus.depart(_bus_start(bus.position))
	changed.emit()


func _on_departed() -> void:
	phase = Phase.IDLE
	_next_in = _rng.randf_range(Tuning.VISIT_GAP_MIN, Tuning.VISIT_GAP_MAX)
	_clear_lane()
	changed.emit()


func _spawn(vname: String, hue: float, pos: Vector2, role: Person.Role) -> Person:
	var v := Person.new()
	v.terrarium = terrarium
	v.display_name = vname
	v.hue = hue
	v.role = role
	v.position = pos
	terrarium._entities.add_child(v)
	visitors.append(v)
	v.left.connect(_on_left)
	return v


func _on_left(v: Person) -> void:
	visitors.erase(v)
	if v == candidate_node:
		candidate_node = null
		candidate_record = {}
	_check_departure()
	changed.emit()


func _new_name() -> String:
	_name_counter += 1
	return NAMES[(_rng.randi() + _name_counter) % NAMES.size()]


# ------------------------------------------------------------------ the candidate

func accept_candidate() -> void:
	var v := candidate_node
	if v == null:
		return
	candidate_node = null
	candidate_record = {}
	visitors.erase(v)  # from now on the Residents registry looks after them
	Residents.adopt(v)
	terrarium.toast.emit("%s the %s moved in!" % [v.display_name, v.kind_label().to_lower()])
	changed.emit()


## "Not now": the candidate leaves; a later bus may bring someone else.
func dismiss_candidate() -> void:
	var v := candidate_node
	if v == null:
		return
	candidate_node = null
	candidate_record = {}
	v.role = Person.Role.VISITOR
	v.stay_left = 0.0
	v.leave()
	terrarium.toast.emit("%s heads back to the dock." % v.display_name)
	changed.emit()


# ------------------------------------------------------------------ clicks

func hit_visitor(local_pos: Vector2) -> Person:
	for i in range(visitors.size() - 1, -1, -1):
		if visitors[i].hit_test(local_pos):
			return visitors[i]
	return null


# ------------------------------------------------------------------ bus geometry and the window outline

func _window_rect() -> Rect2:
	return Rect2(-terrarium.position, Tuning.WINDOW_SIZE)


## Where the bus hovers: just past the platform's outer end, kept inside the window.
func _bus_stop() -> Vector2:
	var e := terrarium.map.pier_cell
	var p := IslandMap.corner(float(e.x), float(e.y) + float(IslandPlots.PIER_D) + Tuning.BUS_STOP_CELLS)
	var w := _window_rect()
	var half := Tuning.BUS_SIZE.x * 0.5 + 2.0
	p.x = clampf(p.x, w.position.x + half, w.end.x - half)
	p.y = clampf(p.y, w.position.y + Tuning.BUS_SIZE.y + 6.0, w.end.y - 6.0)
	return p.round()


## A point outside the window to the left of `stop`, from where the bus slides in and goes away to.
func _bus_start(stop: Vector2) -> Vector2:
	var w := _window_rect()
	return Vector2(w.position.x - Tuning.BUS_SIZE.x, stop.y + 30.0).round()


## While the bus is out, the clickable and visible outline also covers its lane (inside the window).
func _set_lane(start: Vector2, stop: Vector2) -> void:
	var r := Bus.rect_at(start).merge(Bus.rect_at(stop)).intersection(_window_rect())
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		_clear_lane()
		return
	terrarium.map.set_visit_points(PackedVector2Array([
		r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]))
	terrarium.hull_changed()


func _clear_lane() -> void:
	if terrarium != null:
		terrarium.map.set_visit_points(PackedVector2Array())
		terrarium.hull_changed()


# ------------------------------------------------------------------ scene reset, saving

## The island is being cleared or replaced: drop every node (the records stay for set_state).
func reset_scene() -> void:
	Shop.reset_scene()
	for v in visitors:
		if is_instance_valid(v):
			v.queue_free()
	visitors.clear()
	candidate_node = null
	if bus != null and is_instance_valid(bus):
		bus.hide_now()
	phase = Phase.IDLE
	_unloading = 0
	if terrarium != null:
		_clear_lane()


## A brand-new island: no candidate.
func reset_all() -> void:
	reset_scene()
	candidate_record = {}
	_next_in = _rng.randf_range(Tuning.VISIT_FIRST_MIN, Tuning.VISIT_FIRST_MAX)
	changed.emit()


## The bus timer and the waiting candidate. (Residents are saved by the Residents autoload.)
func get_state() -> Dictionary:
	return {"next_in": _next_in, "candidate": candidate_record}


func set_state(d: Dictionary) -> void:
	reset_scene()
	candidate_record = {}
	_next_in = float(d.get("next_in", _rng.randf_range(Tuning.VISIT_FIRST_MIN, Tuning.VISIT_FIRST_MAX)))
	if terrarium == null:
		return
	var cand: Dictionary = d.get("candidate", {})
	if not cand.is_empty() and terrarium.map.entrance != IslandMap.NO_CELL:
		candidate_record = {"name": str(cand.get("name", "Person")), "hue": float(cand.get("hue", 0.5)),
			"archetype": str(cand.get("archetype", "")), "look": str(cand.get("look", ""))}
		candidate_node = _spawn(candidate_record["name"], candidate_record["hue"],
			terrarium.map.anchor(terrarium.map.entrance), Person.Role.CANDIDATE)
		candidate_node.archetype = candidate_record["archetype"]
		candidate_node.look = candidate_record["look"] if candidate_record["look"] != "" else Residents.look_for_name(candidate_record["name"])
		candidate_node.wait_at_door()
	changed.emit()


# ------------------------------------------------------------------ debug

func debug_call_bus(with_candidate := false) -> void:
	if phase != Phase.IDLE:
		return
	_force_candidate = with_candidate
	start_visit()


func debug_clear_people() -> void:
	reset_scene()
	Residents.debug_clear()
	candidate_record = {}
	_next_in = _rng.randf_range(Tuning.VISIT_GAP_MIN, Tuning.VISIT_GAP_MAX)
	changed.emit()


func debug_skip_to_next_bus() -> void:
	_next_in = 0.0
