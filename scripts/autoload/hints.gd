extends Node
## Onboarding hints (Phase 8, content/ui/hints.json): small ONE-TIME speech bubbles from a relevant character with a soft pulse on the thing to
## click. One at a time, with a cooldown between hints; never blocks input. Event driven: nothing runs while no hint is showing. The game calls
## `fire(trigger, ctx)` when something happens; a hint shows only if it has not been seen, hints are on, and its `requires` holds. The seen list
## lives in the save (`hints_seen`, held by Settings while the game runs), so a new game shows them again; "Replay hints" clears it.

var terrarium: Terrarium
var book: BookPanel
var current := ""  ## id of the hint on screen ("" = none)

var _hints := {}  ## id -> data
var _queue: Array = []  ## [{"h": data, "ctx": Dictionary}], at most 3
var _cooling := false
var _gen := 0
var _bubble: HintBubble
var _tween: Tween
var _target: Object
var _target_kind := ""


func _ready() -> void:
	var f := FileAccess.open("res://content/ui/hints.json", FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		for h in d.get("hints", []):
			_hints[str(h["id"])] = h
	Economy.money_changed.connect(func(_m: int) -> void: _check_upgrade())
	Home.changed.connect(_check_upgrade)


func attach(t: Terrarium, b: BookPanel) -> void:
	terrarium = t
	book = b
	t.home_clicked.connect(func() -> void: target_clicked("home"))
	t.building_clicked.connect(func(id: String) -> void: target_clicked("stall" if id == "market_stall" else id))


## The first upgrade the player can afford and start: a hint to open the house. (Runs on money and building changes only.)
func _check_upgrade() -> void:
	if Settings.hint_seen("upgrade") or not Settings.hints_enabled or terrarium == null:
		return
	for id in Home.options():
		if Home.can_start(id):
			fire("upgrade")
			return


func ids() -> Array:
	return _hints.keys()


## An event happened. Shows the matching hints now, or queues them behind the one on screen / the cooldown.
func fire(trigger: String, ctx := {}) -> void:
	if not Settings.hints_enabled or terrarium == null:
		return
	for id in _hints:
		var h: Dictionary = _hints[id]
		if str(h["trigger"]) != trigger or Settings.hint_seen(str(id)) or not _allowed(h) or current == id:
			continue
		var queued := false
		for q in _queue:
			if q["h"] == h:
				queued = true
		if queued:
			continue
		if current != "" or (_cooling and not bool(h.get("immediate", false))):
			if _queue.size() < 3:
				_queue.append({"h": h, "ctx": ctx})
		else:
			_show(h, ctx)


func _allowed(h: Dictionary) -> bool:
	match str(h.get("requires", "")):
		"no_stall":
			return not Kiosk.any()
		"no_workshop":
			return not Workshop.exists()
		"stall":
			return Kiosk.any()
	return true


func _who(h: Dictionary, ctx: Dictionary) -> Node2D:
	match str(h["who"]):
		"ctx":
			var w = ctx.get("who", null)
			return w if w != null and is_instance_valid(w) else null
		"miso":
			for p in Residents.people():
				if p.archetype == Residents.STARTER:
					return p
			return null
		"stall_keeper":
			var fs := Kiosk.first()
			return fs.keeper if fs != null and fs.keeper != null and is_instance_valid(fs.keeper) else null
	return terrarium.home_building


func _target_node(kind: String) -> Object:
	match kind:
		"home":
			return terrarium.home_building
		"stall":
			return Kiosk.first().po if Kiosk.any() else null
		"workshop":
			return Workshop.building if Workshop.exists() else null
	return null


func _show(h: Dictionary, ctx: Dictionary) -> void:
	var who := _who(h, ctx)
	if who == null or not who.is_inside_tree():
		_next()  # nobody to speak: skip it (it stays unseen and can fire again)
		return
	var id := str(h["id"])
	Settings.mark_hint_seen(id)
	current = id
	var icon := str(ctx.get("icon", "")) if str(h.get("icon", "")) == "ctx" else str(h.get("icon", ""))
	_bubble = HintBubble.new()
	who.add_child(_bubble)
	_bubble.setup(str(h["text"]), Bubbles.frame_of(icon))
	_target_kind = str(h.get("target", ""))
	if _target_kind == "book_build":
		if book != null:
			book.set_pulse(true)
	else:
		_target = _target_node(_target_kind)
		_pulse(_target)
	_gen += 1
	var g := _gen
	get_tree().create_timer(Tuning.HINT_SECONDS).timeout.connect(func() -> void:
		if g == _gen:
			_finish())


## Soft pulse on a node's self_modulate (not `modulate`, which the hover highlight uses). Reduce motion: a steady tint instead of a tween.
func _pulse(n: Object) -> void:
	var c := n as CanvasItem
	if c == null:
		return
	if Settings.motion == Tuning.MOTION_LEVELS.size() - 1:
		c.self_modulate = Color(1.25, 1.2, 1.1)
		return
	_tween = c.create_tween().set_loops()
	_tween.tween_property(c, "self_modulate", Color(1.3, 1.25, 1.1), 0.7)
	_tween.tween_property(c, "self_modulate", Color.WHITE, 0.7)


func _stop_highlight() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	var c := _target as CanvasItem
	if c != null and is_instance_valid(c):
		c.self_modulate = Color.WHITE
	_target = null
	if _target_kind == "book_build" and book != null:
		book.set_pulse(false)
	_target_kind = ""


## The player clicked what the hint points at: the highlight and the bubble go.
func target_clicked(kind: String) -> void:
	if current != "" and kind == _target_kind:
		_finish()


func _finish() -> void:
	if current == "":
		return
	_stop_highlight()
	if _bubble != null and is_instance_valid(_bubble):
		_bubble.queue_free()
	_bubble = null
	current = ""
	_gen += 1
	var g := _gen
	if not _queue.is_empty() and bool(_queue[0]["h"].get("immediate", false)):
		_next()  # an answer to what the player just did does not wait for the cooldown
		if current != "":
			return
	_cooling = true
	get_tree().create_timer(Tuning.HINT_COOLDOWN).timeout.connect(func() -> void:
		if g == _gen:
			_cooling = false
			_next())


func _next() -> void:
	if current != "" or _queue.is_empty() or (_cooling and not bool(_queue[0]["h"].get("immediate", false))):
		return
	var q: Dictionary = _queue.pop_front()
	if _allowed(q["h"]) and not Settings.hint_seen(str(q["h"]["id"])):
		_show(q["h"], q["ctx"])
	else:
		_next()


## Debug: shows one hint now, even if it was seen or hints are off.
func debug_show(id: String) -> void:
	if terrarium == null or not _hints.has(id):
		return
	if current != "":
		_finish()
	_show(_hints[id], {"icon": "farm_plot", "who": terrarium.home_building})


## Clears the seen list and starts again (Settings: Replay hints).
func replay() -> void:
	Settings.clear_hints_seen()
	_queue.clear()
	if current != "":
		_finish()
	_cooling = false
	_gen += 1
	fire("start")


## The island was rebuilt: nothing on screen any more.
func reset_scene() -> void:
	_stop_highlight()
	_bubble = null
	current = ""
	_queue.clear()
	_gen += 1
	_cooling = false
