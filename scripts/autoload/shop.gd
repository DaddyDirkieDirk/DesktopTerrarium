extends Node
## The counter window: visitors buy stock for money. This is the only income in the game.
##
## A visitor from the bus is rolled once (`roll_visitor`): a type from content/visitors/visitors.json, a
## budget, and whether they feel like buying (Tuning.purchase_chance of the island's appeal). A buyer goes
## to the shop window: one is served at a time at the SERVING spot, up to as many as there are WAITING
## spots wait in line (spots from the building layout), anyone else wanders for a moment and tries again
## (Tuning.SHOP_RETRIES times), then gives up. At the counter the visitor plays a short buy animation, takes
## 1 to Tuning.BUY_UNITS_MAX units (limited by their budget and the stock) at Tuning.UNIT_PRICE, a coin
## indicator shows, and they leave with a bag. No stock: they shrug and carry on without buying.
## Visitors never go inside the building.
##
## Event driven: every step starts from a walk ending or a timer. Nothing polls.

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


func _ready() -> void:
	_load()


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

func _layout_ready() -> bool:
	return terrarium != null and terrarium.map.serving_cell != IslandMap.NO_CELL


## A buying visitor heads for the shop window.
func join(p: Person) -> void:
	if not is_instance_valid(p) or not _layout_ready():
		p.finish_shopping()
		return
	if Economy.stock <= 0:
		p.shrug(p.finish_shopping)  # nothing on the shelf: a shrug, then they just wander
		return
	if _serving == null and _queue.is_empty():
		_send_to_counter(p)
	elif _queue.size() < terrarium.map.waiting_cells.size():
		_queue.append(p)
		_send_to_spot(p, _queue.size() - 1)
	else:
		_overflow(p)


## Every waiting spot is taken: wander a little and come back, a limited number of times.
func _overflow(p: Person) -> void:
	p.shop_tries += 1
	if p.shop_tries > Tuning.SHOP_RETRIES:
		p.finish_shopping()
		return
	p.wander_then(Tuning.SHOP_RETRY_WAIT, func() -> void: join(p))


func _send_to_counter(p: Person) -> void:
	_serving = p
	p.walk_to(terrarium.map.anchor(terrarium.map.serving_cell), func() -> void: _at_counter(p))


func _send_to_spot(p: Person, index: int) -> void:
	p.walk_to(terrarium.map.anchor(terrarium.map.waiting_cells[index]), p.queue_redraw)


func _at_counter(p: Person) -> void:
	if _serving != p:
		return
	if Economy.stock <= 0:
		_release(p)
		p.shrug(p.finish_shopping)
		return
	p.begin_buying(Tuning.BUY_SECONDS, func() -> void: _complete(p))


## The sale: units out of the store, money in, a coin indicator, and the visitor leaves the counter with a bag.
func _complete(p: Person) -> void:
	var want := randi_range(Tuning.BUY_UNITS_MIN, Tuning.BUY_UNITS_MAX)
	var n := mini(mini(want, p.budget / Tuning.UNIT_PRICE), Economy.stock)
	_release(p)
	if n <= 0:
		p.shrug(p.finish_shopping)
		return
	var took := Economy.take_stock(n)
	var paid := took * Tuning.UNIT_PRICE
	Economy.add_money(paid)
	p.budget -= paid
	p.has_bag = true
	p.queue_redraw()
	sold_units += took
	earned += paid
	terrarium.spawn_fx("coin", p.position + Vector2(0, -14), {"text": "+%d" % paid})
	Economy.units_sold += took
	Home.set_flag("first_sale")
	if Economy.units_sold >= Tuning.BUSY_SHOP_UNITS:
		Home.set_flag("busy_shop")
	sale.emit(took, paid)
	p.finish_shopping()


## The counter is free again: the first in line steps up, the rest move forward one spot.
func _release(p: Person) -> void:
	if _serving == p:
		_serving = null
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
	_queue.erase(p)
	if _serving == p:
		_serving = null
		_advance()


## The island is being cleared or replaced.
func reset_scene() -> void:
	_serving = null
	_queue.clear()


# ------------------------------------------------------------------ debug

## Debug: the shop's queue as text.
func debug_text() -> String:
	return "Shop: serving %s, %d waiting. Sold %d %s for %s so far." % [
		_serving.display_name if _serving != null else "nobody", _queue.size(), sold_units, Tuning.UNIT_NAME,
		Economy.money_text(earned)]
