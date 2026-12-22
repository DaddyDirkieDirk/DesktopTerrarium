extends Node
## The market stalls as a shop: visitors buy from the shelf of the stall that sells what they WANT (fish, produce or goods) for money. This is the only
## income in the game.
##
## A visitor from the bus is rolled once (`roll_visitor`): a type from content/visitors/visitors.json, a budget, a resource they want, and whether they feel
## like buying (Tuning.purchase_chance of the island's appeal). A buyer goes to the stall of that resource: one is served at a time at its serving tile, up to
## as many as it has waiting tiles wait in line, anyone else wanders for a moment and tries again (Tuning.SHOP_RETRIES times), then gives up.
## The keeper sells only while he stands at his post. While the stall is closed or restocking, customers in line wait up to Tuning.SHOP_PATIENCE and
## then wander off unhappy; sold out or asleep they do not queue at all. A pooled bubble tells them why (closed, sold out). Without a stall for
## what they want, a buying visitor just shows a purchase bubble (a couple of times per visit). Visitors never go inside a building.
##
## Each stall keeps its own queue (see Stall). Event driven: every step starts from a walk ending, a timer, or the Kiosk's `changed`. Nothing polls.

signal sale(units: int, money: int)

const PATH := "res://content/visitors/visitors.json"

var terrarium: Terrarium
## visitor type id -> Dictionary (the JSON entry)
var types := {}
## Debug: every visitor feels like buying.
var debug_always_buy := false
## Debug: every visitor wants this resource ("" = rolled as usual).
var debug_want := ""
## Totals since the game started (debug panel: income per bus and units sold).
var sold_units := 0
var earned := 0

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

## Gives a new visitor a type, a budget, the resource they want and the decision whether they buy.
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
	p.want = debug_want if debug_want != "" else roll_want(types[pick], rng)
	p.shopper = p.budget >= Content.resource_price(p.want) \
		and (debug_always_buy or rng.randf() < Tuning.purchase_chance(Residents.appeal()))


## The resource a visitor came for: the type's own `wants` weights if it has them, else each resource's `visit_weight` (content/world/resources.json).
func roll_want(type_entry: Dictionary, rng: RandomNumberGenerator) -> String:
	var own: Dictionary = type_entry.get("wants", {})
	var weights := {}
	var total := 0.0
	for res in Content.resource_order:
		var w := float(own[res]) if own.has(res) else float((Content.resources[res] as Dictionary).get("visit_weight", 1.0))
		weights[res] = maxf(w, 0.0)
		total += weights[res]
	if total <= 0.0:
		return Content.resource_order[0]
	var r := rng.randf() * total
	for res in Content.resource_order:
		r -= float(weights[res])
		if r <= 0.0:
			return res
	return Content.resource_order[Content.resource_order.size() - 1]


func type_name(id: String) -> String:
	return str(types.get(id, {}).get("name", "Visitor"))


# ------------------------------------------------------------------ the restaurant (meal seats)

## Does the visitor sit down for a meal? Needs a free meal seat, an open restaurant with food in its pantry, and money for the cheapest meal.
func can_dine(p: Person) -> bool:
	if terrarium == null or p.dined or not Restaurant.is_open() or not Seats.has_free(true):
		return false
	var cheapest := Restaurant.cheapest_meal()
	return cheapest > 0 and p.budget >= cheapest


## The visitor walks to a free meal seat and sits; the meal is served the moment they sit. Returns false if they cannot dine.
func dine(p: Person) -> bool:
	if not is_instance_valid(p) or not can_dine(p):
		return false
	var seat := Seats.free_seat(true, p.position)
	Seats.reserve(seat, p)
	p.shop_stall = null
	p.shopper = false
	p.dined = true
	p.sit_at(seat, Tuning.MEAL_SECONDS, p.finish_shopping, func() -> void: _serve_meal(p, seat))
	return true


## Seated: a meal of 1 to 3 food components (random, from what the pantry has, fewer if the visitor cannot pay). The components leave the pantry and
## the restaurant is paid (Restaurant.meal_price).
func _serve_meal(p: Person, seat: Dictionary) -> void:
	var picks := Restaurant.choose_meal(randi_range(1, 3), p.budget)
	if picks.is_empty():
		_bubble(p, "sold_out")
		return
	var paid := Restaurant.serve(picks)
	p.budget -= paid
	sold_units += picks.size()
	earned += paid
	Economy.units_sold += picks.size()
	terrarium.spawn_fx("coin", terrarium.map.anchor(seat["cell"]) + Vector2(0, -18), {"text": "+%d" % paid})
	Home.set_flag("first_sale")
	Chronicle.note("meal")
	sale.emit(picks.size(), paid)


# ------------------------------------------------------------------ the queue (one per stall)

## `kind` is a bubble kind (see Bubbles); the bubble also shows the icon of the resource the visitor wants (p.want).
func _bubble(p: Person, kind: String) -> void:
	if terrarium != null and terrarium.bubbles != null:
		terrarium.bubbles.show_bubble(p, kind, Tuning.BUBBLE_SECONDS, p.want)


## A buying visitor heads for the stall that sells what they want.
func join(p: Person) -> void:
	if not is_instance_valid(p) or terrarium == null:
		return
	if randf() < Tuning.DINE_CHANCE and dine(p):  # some would rather sit down for a meal
		return
	var s := Kiosk.for_resource(p.want)
	if s == null or s.serving_cell() == IslandMap.NO_CELL:
		if dine(p):
			return
		_no_stall(p)
		return
	p.shop_stall = s
	var st := s.state()
	if st == "sold_out" or st == "asleep":
		if dine(p):
			return
		_bubble(p, "sold_out" if st == "sold_out" else "closed")
		p.shrug(p.finish_shopping)
		return
	if s.serving == null and s.queue.is_empty():
		_send_to_counter(s, p)
	elif s.queue.size() < s.cells_tagged("waiting").size():
		s.queue.append(p)
		_send_to_spot(s, p, s.queue.size() - 1)
	else:
		_overflow(p)


## No stall for what they want: the visitor would have bought something. A purchase bubble, a limited number of times.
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
			if who != null and Kiosk.for_resource(who.want) == null:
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


func _send_to_counter(s: Stall, p: Person) -> void:
	s.serving = p
	s.ready_at_counter = false
	p.walk_to(terrarium.map.anchor(s.serving_cell()), func() -> void: _at_counter(s, p))


func _send_to_spot(s: Stall, p: Person, index: int) -> void:
	var cells := s.cells_tagged("waiting")
	if index >= cells.size():
		return
	p.walk_to(terrarium.map.anchor(cells[index]), func() -> void:
		p.queue_redraw()
		_arm_patience(s, p))


func _at_counter(s: Stall, p: Person) -> void:
	if s.serving != p:
		return
	s.ready_at_counter = true
	_try_serve(s)
	if s.serving == p and not s.buying:
		_arm_patience(s, p)


## The customer at the counter is served as soon as the stall is open.
func _try_serve(s: Stall) -> void:
	if s.serving == null or not s.ready_at_counter or s.buying:
		return
	var p := s.serving
	if s.state() == "sold_out":
		_give_up(s, p, "sold_out")
		return
	if not s.is_open():
		return
	s.buying = true
	p.begin_buying(s.po.work_seconds(Tuning.BUY_SECONDS), func() -> void: _complete(s, p))  # the keeper serves faster at a higher level


## The sale: units off the shelf, money in, a coin indicator over the stall, and the visitor leaves with a bag.
func _complete(s: Stall, p: Person) -> void:
	s.buying = false
	var price := Content.resource_price(s.resource())
	var want := randi_range(Tuning.BUY_UNITS_MIN, Tuning.BUY_UNITS_MAX)
	var n := mini(mini(want, p.budget / price), s.stock)
	_release(s, p)
	if n <= 0:
		_bubble(p, "sold_out")
		p.shrug(p.finish_shopping)
		s.check_restock()
		return
	var took := s.take(n)
	var paid := took * price
	Economy.add_money(paid)
	s.record_sale(paid)
	p.budget -= paid
	p.has_bag = true
	p.queue_redraw()
	sold_units += took
	earned += paid
	terrarium.spawn_fx("coin", s.coin_pos(), {"text": "+%d" % paid})
	Economy.units_sold += took
	if not Home.flag_set("first_sale"):
		Hints.fire("first_sale")
		Hints.fire("workshop")
	Home.set_flag("first_sale")
	if Economy.units_sold >= Tuning.BUSY_SHOP_UNITS:
		Home.set_flag("busy_shop")
	sale.emit(took, paid)
	p.finish_shopping()
	s.check_restock()


## Patience: a customer who has to wait for a closed or restocking stall gives up after Tuning.SHOP_PATIENCE. One timer per waiting person,
## only while the stall is not open.
func _arm_patience(s: Stall, p: Person) -> void:
	if not is_instance_valid(p) or s.is_open() or _patience.has(p):
		return
	_patience[p] = true
	var wr: WeakRef = weakref(p)
	get_tree().create_timer(Tuning.SHOP_PATIENCE / TimeSystem.speed()).timeout.connect(func() -> void:
		var who: Person = wr.get_ref()
		if who == null:
			return
		_patience.erase(who)
		if not (who == s.serving or s.queue.has(who)) or s.is_open():
			return
		_give_up(s, who, "closed"))


## Out of the line (or the counter) unhappy: a bubble says why, a shrug, then they wander.
func _give_up(s: Stall, p: Person, why: String) -> void:
	forget(p)
	_bubble(p, why if why != "closed" or s.state() != "restocking" else "back_soon")
	p.shrug(p.finish_shopping)


## A stall changed (keeper arrived or left, shelf filled or emptied, stall built or removed).
func _on_kiosk_changed() -> void:
	for s in Kiosk.stalls.duplicate():
		_stall_changed(s)


func _stall_changed(s: Stall) -> void:
	_try_serve(s)
	if s.state() == "sold_out":
		for p in s.queue.duplicate():
			_give_up(s, p, "sold_out")
		if s.serving != null and not s.buying:
			_give_up(s, s.serving, "sold_out")
		return
	if not s.is_open():
		if s.serving != null and s.ready_at_counter and not s.buying:
			_arm_patience(s, s.serving)
		for p in s.queue:
			_arm_patience(s, p)


## A stall was removed: everyone in its line gives up and wanders.
func stall_gone(s: Stall) -> void:
	var all: Array[Person] = s.queue.duplicate()
	if s.serving != null:
		all.append(s.serving)
	s.queue.clear()
	s.serving = null
	s.ready_at_counter = false
	s.buying = false
	for p in all:
		if is_instance_valid(p):
			p.shop_stall = null
			_patience.erase(p)
			p.finish_shopping()


## The counter is free again: the first in line steps up, the rest move forward one spot.
func _release(s: Stall, p: Person) -> void:
	if s.serving == p:
		s.serving = null
		s.ready_at_counter = false
	_advance(s)


func _advance(s: Stall) -> void:
	if s.serving != null or s.queue.is_empty():
		return
	var next: Person = s.queue.pop_front()
	_send_to_counter(s, next)
	for i in s.queue.size():
		_send_to_spot(s, s.queue[i], i)


## A visitor is leaving or gone: out of the line (and the counter) without a sale.
func forget(p: Person) -> void:
	_patience.erase(p)
	_nostall.erase(p)
	var s: Stall = p.shop_stall
	if s == null:
		return
	s.queue.erase(p)
	if s.serving == p:
		s.serving = null
		s.ready_at_counter = false
		s.buying = false
		_advance(s)


## The island is being cleared or replaced.
func reset_scene() -> void:
	_patience.clear()
	_nostall.clear()


# ------------------------------------------------------------------ debug

## Debug: the shops' queues as text.
func debug_text() -> String:
	var lines := PackedStringArray()
	for s in Kiosk.stalls:
		lines.append("%s: serving %s, %d waiting" % [s.display_name(), s.serving.display_name if s.serving != null else "nobody", s.queue.size()])
	return "Shop: %s. Sold %d units for %s so far. %s" % [
		"; ".join(lines) if not lines.is_empty() else "no stalls", sold_units, Economy.money_text(earned), Kiosk.debug_text()] + " " + Restaurant.debug_text() + " " + Seats.debug_text()
