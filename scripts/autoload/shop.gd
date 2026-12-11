extends Node
## The market stall as a shop: visitors buy from the stall's shelf (the Kiosk) for money. This is the only income in the game.
##
## A visitor from the bus is rolled once (`roll_visitor`): a type from content/visitors/visitors.json, a budget, and whether they feel like
## buying (Tuning.purchase_chance of the island's appeal). A buyer goes to the stall: one is served at a time at its serving tile, up to as many
## as it has waiting tiles wait in line, anyone else wanders for a moment and tries again (Tuning.SHOP_RETRIES times), then gives up.
## The keeper sells only while he stands at his post. While the stall is closed or restocking, customers in line wait up to Tuning.SHOP_PATIENCE and
## then wander off unhappy; sold out or asleep they do not queue at all. A pooled bubble tells them why (closed, sold out). Without a stall at all a
## buying visitor just shows a purchase bubble (a couple of times per visit). Visitors never go inside the building.
##
## Event driven: every step starts from a walk ending, a timer, or the Kiosk's `changed`. Nothing polls.

signal sale(units: int, money: int)

const PATH := "res://content/visitors/visitors.json"

var terrarium: Terrarium
## visitor type id -> Dictionary (the JSON entry)
var types := {}
## Debug: every visitor feels like buying.
var debug_always_buy := false
## Totals since the game started (debug panel: income per bus and units sold).
var sold_units := 0
var earned := 0

var _serving: Person
var _queue: Array[Person] = []
var _ready_at_counter := false
var _buying := false
var _patience := {}  # Person -> true while a patience timer runs for them
var _nostall := {}  # Person -> how many no-stall bubbles they showed


func _ready() -> void:
	_load()
	Kiosk.changed.connect(_on_kiosk_changed)


func attach(t: Terrarium) -> void:
	terrarium = t


func _load() -> void:
	types.clear()
	if FileAccess.file_exists(PATH):
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(PATH)) == OK and json.data is Dictionary:
			var t: Dictionary = json.data.get("types", {})
			for id in t:
				types[str(id)] = t[id]
		else:
			push_warning("Shop: %s is not valid JSON (line %d: %s)." % [PATH, json.get_error_line(), json.get_error_message()])
	if types.is_empty():
		types["local"] = {"name": "Local", "weight": 1, "budget": [3, 8]}


# ------------------------------------------------------------------ rolling a visitor

## Gives a new visitor a type, a budget and the decision whether they buy.
func roll_visitor(p: Person, rng: RandomNumberGenerator) -> void:
	var ids: Array = types.keys()
	ids.sort()
	var total := 0.0
	for id in ids:
		total += float(types[id].get("weight", 1.0))
	var r := rng.randf() * total
	var pick := str(ids[ids.size() - 1])
	for id in ids:
		r -= float(types[id].get("weight", 1.0))
		if r <= 0.0:
			pick = str(id)
			break
	var b: Array = types[pick].get("budget", [3, 8])
	p.visitor_type = pick
	p.budget = rng.randi_range(int(b[0]), int(b[1]))
	p.shopper = p.budget >= Tuning.UNIT_PRICE \
		and (debug_always_buy or rng.randf() < Tuning.purchase_chance(Residents.appeal()))


func type_name(id: String) -> String:
	return str(types.get(id, {}).get("name", "Visitor"))


# ------------------------------------------------------------------ the queue

func _waiting_cells() -> Array[Vector2i]:
	return Kiosk.cells_tagged("waiting")


func _bubble(p: Person, kind: String) -> void:
	if terrarium != null and terrarium.bubbles != null:
		terrarium.bubbles.show_bubble(p, kind)


## A buying visitor heads for the stall.
func join(p: Person) -> void:
	if not is_instance_valid(p) or terrarium == null:
		return
	if Kiosk.stall == null or Kiosk.serving_cell() == IslandMap.NO_CELL:
		_no_stall(p)
		return
	var st := Kiosk.state()
	if st == "sold_out" or st == "asleep":
		_bubble(p, "sold_out" if st == "sold_out" else "closed")
		p.shrug(p.finish_shopping)
		return
	if _serving == null and _queue.is_empty():
		_send_to_counter(p)
	elif _queue.size() < _waiting_cells().size():
		_queue.append(p)
		_send_to_spot(p, _queue.size() - 1)
	else:
		_overflow(p)


## No stall on the island: the visitor would have bought something. A purchase bubble, a limited number of times.
func _no_stall(p: Person, n := 0) -> void:
	if not is_instance_valid(p):
		return
	if n == 0:
		_nostall[p] = 0
	elif not _nostall.has(p):
		return
	_bubble(p, "purchase")
	_nostall[p] = n + 1
	if n == 0:
		Hints.fire("no_stall", {"who": p})
	if n + 1 < Tuning.NOSTALL_BUBBLE_COUNT:
		var wr: WeakRef = weakref(p)
		get_tree().create_timer(Tuning.NOSTALL_BUBBLE_REPEAT / TimeSystem.speed()).timeout.connect(func() -> void:
			var who: Person = wr.get_ref()
			if who != null and Kiosk.stall == null:
				_no_stall(who, n + 1))
	if n == 0:
		p.finish_shopping()


## Every waiting spot is taken: wander a little and come back, a limited number of times.
func _overflow(p: Person) -> void:
	p.shop_tries += 1
	if p.shop_tries > Tuning.SHOP_RETRIES:
		p.finish_shopping()
		return
	p.wander_then(Tuning.SHOP_RETRY_WAIT, func() -> void: join(p))


func _send_to_counter(p: Person) -> void:
	_serving = p
	_ready_at_counter = false
	p.walk_to(terrarium.map.anchor(Kiosk.serving_cell()), func() -> void: _at_counter(p))


func _send_to_spot(p: Person, index: int) -> void:
	var cells := _waiting_cells()
	if index >= cells.size():
		return
	p.walk_to(terrarium.map.anchor(cells[index]), func() -> void:
		p.queue_redraw()
		_arm_patience(p))


func _at_counter(p: Person) -> void:
	if _serving != p:
		return
	_ready_at_counter = true
	_try_serve()
	if _serving == p and not _buying:
		_arm_patience(p)


## The customer at the counter is served as soon as the stall is open.
func _try_serve() -> void:
	if _serving == null or not _ready_at_counter or _buying:
		return
	var p := _serving
	if Kiosk.state() == "sold_out":
		_give_up(p, "sold_out")
		return
	if not Kiosk.is_open():
		return
	_buying = true
	p.begin_buying(Tuning.BUY_SECONDS, func() -> void: _complete(p))


## The sale: units off the shelf, money in, a coin indicator over the stall, and the visitor leaves with a bag.
func _complete(p: Person) -> void:
	_buying = false
	var want := randi_range(Tuning.BUY_UNITS_MIN, Tuning.BUY_UNITS_MAX)
	var n := mini(mini(want, p.budget / Tuning.UNIT_PRICE), Kiosk.stock)
	_release(p)
	if n <= 0:
		_bubble(p, "sold_out")
		p.shrug(p.finish_shopping)
		Kiosk.check_restock()
		return
	var took := Kiosk.take(n)
	var paid := took * Tuning.UNIT_PRICE
	Economy.add_money(paid)
	Kiosk.record_sale(paid)
	p.budget -= paid
	p.has_bag = true
	p.queue_redraw()
	sold_units += took
	earned += paid
	terrarium.spawn_fx("coin", Kiosk.coin_pos(), {"text": "+%d" % paid})
	Economy.units_sold += took
	if not Home.flag_set("first_sale"):
		Hints.fire("first_sale")
		Hints.fire("workshop")
	Home.set_flag("first_sale")
	if Economy.units_sold >= Tuning.BUSY_SHOP_UNITS:
		Home.set_flag("busy_shop")
	sale.emit(took, paid)
	p.finish_shopping()
	Kiosk.check_restock()


## True while a customer is at the counter being served (the keeper finishes the sale before a restock trip).
func sale_in_progress() -> bool:
	return _buying


## Patience: a customer who has to wait for a closed or restocking stall gives up after Tuning.SHOP_PATIENCE. One timer per waiting person,
## only while the stall is not open.
func _arm_patience(p: Person) -> void:
	if not is_instance_valid(p) or Kiosk.is_open() or _patience.has(p):
		return
	_patience[p] = true
	var wr: WeakRef = weakref(p)
	get_tree().create_timer(Tuning.SHOP_PATIENCE / TimeSystem.speed()).timeout.connect(func() -> void:
		var who: Person = wr.get_ref()
		if who == null:
			return
		_patience.erase(who)
		if not (who == _serving or _queue.has(who)) or Kiosk.is_open():
			return
		_give_up(who, "closed"))


## Out of the line (or the counter) unhappy: a bubble says why, a shrug, then they wander.
func _give_up(p: Person, why: String) -> void:
	forget(p)
	_bubble(p, why if why != "closed" or Kiosk.state() != "restocking" else "back_soon")
	p.shrug(p.finish_shopping)


## The stall changed (keeper arrived or left, shelf filled or emptied, stall built or removed).
func _on_kiosk_changed() -> void:
	if Kiosk.stall == null:
		return
	_try_serve()
	if Kiosk.state() == "sold_out":
		for p in _queue.duplicate():
			_give_up(p, "sold_out")
		if _serving != null and not _buying:
			_give_up(_serving, "sold_out")
		return
	if not Kiosk.is_open():
		if _serving != null and _ready_at_counter and not _buying:
			_arm_patience(_serving)
		for p in _queue:
			_arm_patience(p)


## The stall was removed: everyone in line gives up and wanders.
func stall_gone() -> void:
	var all: Array[Person] = _queue.duplicate()
	if _serving != null:
		all.append(_serving)
	reset_scene()
	for p in all:
		if is_instance_valid(p):
			p.finish_shopping()


## The counter is free again: the first in line steps up, the rest move forward one spot.
func _release(p: Person) -> void:
	if _serving == p:
		_serving = null
		_ready_at_counter = false
	_advance()


func _advance() -> void:
	if _serving != null or _queue.is_empty():
		return
	var next: Person = _queue.pop_front()
	_send_to_counter(next)
	for i in _queue.size():
		_send_to_spot(_queue[i], i)


## A visitor is leaving or gone: out of the line (and the counter) without a sale.
func forget(p: Person) -> void:
	_patience.erase(p)
	_nostall.erase(p)
	_queue.erase(p)
	if _serving == p:
		_serving = null
		_ready_at_counter = false
		_buying = false
		_advance()


## The island is being cleared or replaced.
func reset_scene() -> void:
	_serving = null
	_ready_at_counter = false
	_buying = false
	_queue.clear()
	_patience.clear()
	_nostall.clear()


# ------------------------------------------------------------------ debug

## Debug: the shop's queue as text.
func debug_text() -> String:
	return "Shop: serving %s, %d waiting. Sold %d %s for %s so far. %s" % [
		_serving.display_name if _serving != null else "nobody", _queue.size(), sold_units, Tuning.UNIT_NAME,
		Economy.money_text(earned), Kiosk.debug_text()]
