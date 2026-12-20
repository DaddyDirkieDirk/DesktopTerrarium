
extends Node
## The floating bus, its visitors, the one waiting would-be resident and the residents so far.
##
## The bus runs on the GAME CLOCK, twice a day:
## - the MORNING bus (Tuning.BUS_MORNING_FRACTION of the day) drops off 1 to BUS_PASSENGERS_MAX passengers, one by
##   one, and leaves as soon as the last one is off. If no candidate is waiting, the first passenger may be a
##   CANDIDATE: they walk to the home's door and wait there, for as long as it takes, until the player answers.
##   While a candidate waits, every other passenger is only a visitor.
## - the EVENING bus (Tuning.BUS_EVENING_FRACTION) brings nobody. Every visitor on the island walks to it, residents who
##   were asked to leave go with it, and it leaves when they are aboard (or the dwell cap runs out).
## Visitors stay until the evening bus. A visit is started when the clock passes its time of day (a jump of the
## clock serves only the latest due bus), so changing the hour in debug or a save made earlier in the day both work.
##
## Everything runs on REAL play seconds from Terrarium's tick (clamped to 5 s there), never while the
## game is closed. A visit that is under way when the game closes is simply over on the next start.

@warning_ignore("unused_signal")
signal candidate_clicked(v: Person)
signal changed

enum Phase { IDLE, ARRIVING, DWELL, DEPARTING }
enum Kind { MORNING, EVENING }
const NO_SLOT := -1000000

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
var candidate_record := {}  # {name, hue, archetype, arrived} while someone waits (saved)
## When the waiting candidate arrived, in days (TimeSystem.day_count + day_fraction). They give up on the first evening bus
## Tuning.CANDIDATE_STAY_DAYS later.
var candidate_arrived := 0.0
## Buses that have pulled in so far (saved). With the island seed it seeds who is offered on each bus.
var bus_count := 0
## Debug: what the last morning bus decided about offering a candidate (shown in the home panel debug).
var last_offer := "no morning bus yet"

var _kind := Kind.MORNING
var _served_slot := NO_SLOT  # the scheduled bus most recently started (see _current_slot)
var _dwell := 0.0
var _unloading := 0
var _force_candidate := false
var _rng := RandomNumberGenerator.new()
var _offer_rng := RandomNumberGenerator.new()  # seeded per bus: island seed + bus count
var _name_counter := 0


func _ready() -> void:
	_rng.randomize()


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
	match phase:
		Phase.IDLE:
			_check_schedule()
		Phase.DWELL:
			_dwell += real
			if _kind == Kind.EVENING:
				if _dwell >= Tuning.VISIT_DWELL_CAP:
					for v in visitors.duplicate():
						if v.role == Person.Role.VISITOR:
							v.leave()
				if _dwell >= Tuning.VISIT_DWELL_CAP + Tuning.VISIT_DWELL_FORCE:
					for v in visitors.duplicate():
						if v.role == Person.Role.VISITOR:
							v.remove()
			_check_departure()


# ------------------------------------------------------------------ the timetable

## Which scheduled bus is the latest one the clock has passed: day x 2 for a morning bus, day x 2 + 1 for an evening one
## (the evening of the day before is day x 2 - 1).
func _current_slot() -> int:
	var f := TimeSystem.day_fraction
	var day := TimeSystem.day_count * 2
	if f >= Tuning.BUS_EVENING_FRACTION:
		return day + 1
	return day if f >= Tuning.BUS_MORNING_FRACTION else day - 1


## Starts the bus whose time has come. The first call after a launch or a new game only notes the slot, so a
## bus that "was due" before the game opened does not appear at once.
func _check_schedule() -> void:
	var slot := _current_slot()
	if _served_slot == NO_SLOT:
		_served_slot = slot
		return
	if slot == _served_slot:
		return
	_served_slot = slot
	start_visit(Kind.MORNING if slot % 2 == 0 else Kind.EVENING)


## The clock hour of the next scheduled bus (for the debug "next bus now").
func next_bus_hour() -> float:
	var f := TimeSystem.day_fraction
	if f < Tuning.BUS_MORNING_FRACTION:
		return Tuning.BUS_MORNING_FRACTION * 24.0
	if f < Tuning.BUS_EVENING_FRACTION:
		return Tuning.BUS_EVENING_FRACTION * 24.0
	return 0.0  # midnight; the morning bus follows


# ------------------------------------------------------------------ a visit

func start_visit(kind := Kind.MORNING) -> void:
	if phase != Phase.IDLE or not has_dock():
		return
	_kind = kind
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
	if _kind == Kind.EVENING:
		_unloading = 0
		Residents.release_asked()
		if candidate_node != null and _now_days() - candidate_arrived >= Tuning.CANDIDATE_STAY_DAYS:
			dismiss_candidate(true)  # nobody answered for days: they board this bus with the visitors
		for v in visitors.duplicate():
			if v.role == Person.Role.VISITOR:
				v.leave()
		changed.emit()
		return
	bus_count += 1  # morning buses are the ones that count towards offers and cooldowns
	_offer_rng.seed = hash([terrarium.island_seed, bus_count])
	var n := _rng.randi_range(1, Tuning.BUS_PASSENGERS_MAX)
	# A leftover record without a person at the door is stale (the island was rebuilt); it must not block offers.
	var want_candidate := candidate_node == null \
		and (_force_candidate or _offer_rng.randf() < Tuning.CANDIDATE_CHANCE)
	last_offer = "bus %d: forced=%s, candidate at door=%s, will offer=%s" % [bus_count, _force_candidate,
		candidate_node != null, want_candidate]
	_force_candidate = false
	_unloading = n
	for i in n:
		get_tree().create_timer(float(i) * Tuning.BUS_UNLOAD_GAP).timeout.connect(
			_unload_one.bind(want_candidate and i == 0))
	changed.emit()


func _unload_one(as_candidate: bool) -> void:
	_unloading = maxi(0, _unloading - 1)
	if phase != Phase.DWELL or terrarium == null:
		last_offer += "; passenger skipped (bus no longer waiting)"
		return
	# A would-be resident is one person from the pool who does not live here yet (nobody left: a plain visitor).
	var arch := Residents.pick_candidate(_offer_rng) if as_candidate else ""
	if as_candidate:
		last_offer += "; first passenger picked '%s'" % arch
		if arch == "":
			last_offer += " (nobody can be offered: %s)" % Residents.offer_report()
			push_warning("Visits: a candidate was due but nobody can be offered. %s" % Residents.offer_report())
	as_candidate = arch != ""
	var v := _spawn(Residents.entry_name(arch) if as_candidate else _new_name(), _rng.randf(),
		terrarium.map.anchor(door_cell()), Person.Role.CANDIDATE if as_candidate else Person.Role.VISITOR)
	v.archetype = arch
	v.modulate.a = 0.0
	create_tween().tween_property(v, "modulate:a", 1.0, 0.4)
	if as_candidate:
		candidate_node = v
		Hints.fire("candidate", {"who": v})
		candidate_arrived = _now_days()
		candidate_record = {"name": v.display_name, "hue": v.hue, "archetype": arch, "arrived": candidate_arrived}
		v.wait_at_door()
	else:
		give_visitor_sheet(v)
		_start_visitor(v)
	changed.emit()


## A new visitor starts their visit: maybe heads for the shop window, else wanders (behaviour unchanged by the new sheets).
func _start_visitor(v: Person) -> void:
	Shop.roll_visitor(v, _rng)
	Kiosk.visitor_arrived()  # the keeper goes back to his stall if he was off wandering
	if v.shopper:
		Shop.join(v)
	elif randf() < Tuning.WALKIN_DINE_CHANCE and Shop.dine(v):  # not here to shop, but hungry
		pass
	else:
		v.start_wandering()


func _check_departure() -> void:
	if phase != Phase.DWELL or _unloading > 0:
		return
	if _kind == Kind.EVENING:  # the evening bus waits until everyone is aboard; the morning bus only for the unloading
		for v in visitors:
			if v.role == Person.Role.VISITOR:
				return
	phase = Phase.DEPARTING
	bus.depart(_bus_start(bus.position))
	changed.emit()


func _on_departed() -> void:
	phase = Phase.IDLE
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

## Welcomes the waiting candidate. When the island is full, `replace` (a resident, not the cat) must move out
## to make room; without one nothing happens. Returns whether the candidate moved in.
func accept_candidate(replace: Person = null) -> bool:
	var v := candidate_node
	if v == null:
		return false
	if Residents.is_full():
		if replace == null or replace.role != Person.Role.RESIDENT:
			return false
		Residents.release(replace)
	candidate_node = null
	candidate_record = {}
	visitors.erase(v)  # from now on the Residents registry looks after them
	Residents.adopt(v)
	Chronicle.note("resident_arrived", 1, {"name": v.display_name})
	terrarium.toast.emit("%s the %s moved in!" % [v.display_name, v.kind_label().to_lower()])
	changed.emit()
	return true


func _now_days() -> float:
	return float(TimeSystem.day_count) + TimeSystem.day_fraction


## "Not now": the candidate leaves; a later bus may bring someone else. `gave_up`: nobody answered in time.
func dismiss_candidate(gave_up := false) -> void:
	var v := candidate_node
	if v == null:
		return
	Residents.declined[v.archetype] = bus_count
	candidate_node = null
	candidate_record = {}
	v.role = Person.Role.VISITOR
	v.stay_left = 0.0
	v.leave()
	terrarium.toast.emit(("%s gave up waiting and heads for the bus." if gave_up else "%s heads back to the dock.") % v.display_name)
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
	bus_count = 0
	_served_slot = NO_SLOT
	changed.emit()


## The bus timer and the waiting candidate. (Residents are saved by the Residents autoload.)
func get_state() -> Dictionary:
	return {"candidate": candidate_record, "bus_count": bus_count}


func set_state(d: Dictionary) -> void:
	reset_scene()
	candidate_record = {}
	_served_slot = NO_SLOT  # the first tick after loading just notes which bus is due, so none appears at once
	bus_count = maxi(0, int(d.get("bus_count", 0)))
	if terrarium == null:
		return
	var cand: Dictionary = d.get("candidate", {})
	if not cand.is_empty() and terrarium.map.entrance != IslandMap.NO_CELL:
		candidate_arrived = float(cand.get("arrived", _now_days()))
		candidate_record = {"name": str(cand.get("name", "Person")), "hue": float(cand.get("hue", 0.5)),
			"archetype": str(cand.get("archetype", "")), "arrived": candidate_arrived}
		candidate_node = _spawn(candidate_record["name"], candidate_record["hue"],
			terrarium.map.anchor(terrarium.map.entrance), Person.Role.CANDIDATE)
		candidate_node.archetype = candidate_record["archetype"]
		candidate_node.wait_at_door()
	terrarium.rebuild_claims()
	changed.emit()


# ------------------------------------------------------------------ debug

func debug_call_bus(with_candidate := false, evening := false) -> void:
	if phase != Phase.IDLE:
		return
	_force_candidate = with_candidate
	start_visit(Kind.EVENING if evening else Kind.MORNING)


func debug_clear_people() -> void:
	reset_scene()
	Residents.debug_clear()
	candidate_record = {}
	changed.emit()


func debug_skip_to_next_bus() -> void:
	TimeSystem.debug_set_hour(next_bus_hour())


# ------------------------------------------------------------------ which character sheet a visitor wears

## Visitors wear the same character sheets as the residents (but are not those characters: random visitor names, no job, no home, no
## hop). Which sheet is a RULE, not a coincidence: only characters with `visitor_allowed` (residents.json, default true) are used,
## and among them the sheet least used on the island wins, in the order of animations.json `visitor_sheet_priority`: first not worn
## by a resident, then not by the waiting candidate, then not by another visitor. Ties are broken by a generator seeded from the
## island seed, the bus count and how many visitors came before, so the same island gives the same crowd.
var _sheet_serial := 0
var last_visitor_sheet := ""  # debug: what the last visitor was given and why


## Character ids a visitor may wear.
func visitor_sheet_ids() -> Array:
	var ids: Array = []
	for src in [Residents.starting, Residents.pool]:
		for id in src:
			if bool((src[id] as Dictionary).get("visitor_allowed", true)) and Residents.has_sheet(str(id)):
				ids.append(str(id))
	ids.sort()
	return ids


## Who wears which sheet right now: group ("residents", "candidate", "visitors") -> {character id: true}.
func _sheet_usage(except: Person = null) -> Dictionary:
	var u := {"residents": {}, "candidate": {}, "visitors": {}}
	for p in Residents.people():
		u["residents"][p._char_id()] = true
	if candidate_node != null and is_instance_valid(candidate_node):
		u["candidate"][candidate_node._char_id()] = true
	for v in visitors:
		if v != except and is_instance_valid(v) and v.role == Person.Role.VISITOR and v.sheet_char != "":
			u["visitors"][v.sheet_char] = true
	return u


func _priority() -> Array:
	return CharacterSheets.data().get("visitor_sheet_priority", ["residents", "candidate", "visitors"])


## How many allowed sheets nobody wears at all.
func free_sheet_count() -> int:
	var u := _sheet_usage()
	var n := 0
	for id in visitor_sheet_ids():
		if _usage_flags(id, u).count(true) == 0:
			n += 1
	return n


func _usage_flags(id: String, u: Dictionary) -> Array:
	var flags: Array = []
	for g in _priority():
		flags.append((u.get(g, {}) as Dictionary).has(id))
	return flags


## The sheet for the next visitor: {"id", "why"}. `forced` (a character id) is used as it is (debug), with the reason noted.
func choose_visitor_sheet(forced := "", except: Person = null) -> Dictionary:
	var ids := visitor_sheet_ids()
	if ids.is_empty():
		return {"id": "", "why": "no sheet allowed for visitors"}
	var u := _sheet_usage(except)
	_sheet_serial += 1
	if forced != "":
		return {"id": forced, "why": "chosen by hand; " + _why(_usage_flags(forced, u))}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([terrarium.island_seed if terrarium != null else 0, bus_count, _sheet_serial])
	var best: Array = []
	var best_flags: Array = []
	for id in ids:
		var flags := _usage_flags(id, u)
		if best.is_empty() or _flags_less(flags, best_flags):
			best = [id]
			best_flags = flags
		elif flags == best_flags:
			best.append(id)
	return {"id": str(best[rng.randi() % best.size()]), "why": _why(best_flags)}


## Lexicographic: the first priority that differs decides, an unused sheet before a used one.
func _flags_less(a: Array, b: Array) -> bool:
	for i in a.size():
		if a[i] != b[i]:
			return not a[i]
	return false


func _why(flags: Array) -> String:
	var worn: Array = []
	var pr := _priority()
	for i in flags.size():
		if flags[i]:
			worn.append("a " + str(pr[i]).trim_suffix("s") if str(pr[i]) != "candidate" else "the candidate")
	return "free: nobody wears it" if worn.is_empty() else "reused (none free): also worn by " + " and ".join(worn)


func give_visitor_sheet(v: Person, forced := "") -> void:
	var pick := choose_visitor_sheet(forced, v)
	v.sheet_char = str(pick["id"])
	v.sheet_why = str(pick["why"])
	last_visitor_sheet = "%s wears %s (%s)" % [v.display_name, Residents.archetype(v.sheet_char).get("name", v.sheet_char), v.sheet_why]
	v.queue_redraw()


## Debug: a visitor at the door right now (`char_id` "" = by the rule).
func debug_spawn_visitor(char_id := "") -> void:
	if terrarium == null:
		return
	var v := _spawn(_new_name(), _rng.randf(), terrarium.map.anchor(door_cell()), Person.Role.VISITOR)
	give_visitor_sheet(v, char_id)
	_start_visitor(v)
	changed.emit()


## Debug text: free sheets, the last pick, and what every visitor on the island wears.
func debug_sheet_text() -> String:
	var lines := PackedStringArray()
	lines.append("Visitor sheets: %d of %d free (priority: %s)" % [free_sheet_count(), visitor_sheet_ids().size(), " > ".join(_priority())])
	lines.append("Last: " + (last_visitor_sheet if last_visitor_sheet != "" else "none yet"))
	for v in visitors:
		if is_instance_valid(v) and v.role == Person.Role.VISITOR:
			lines.append("  %s: %s (%s)" % [v.display_name, Residents.archetype(v.sheet_char).get("name", "?"), v.sheet_why])
	return "\n".join(lines)
