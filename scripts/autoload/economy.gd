extends Node
## The whole economy: a store that holds fish, produce and goods, EACH WITH ITS OWN CAP, and ONE currency.
##
## - STOCK: what the residents' jobs produce, kept per resource (content/world/resources.json). Every resource has the same cap
##   (`storage_cap` of the building's stage in content/building/home.json, never above Tuning.STOCK_HARD_MAX), but they are counted
##   apart: a full pile of fish never stops the farmer or the beekeeper. Visitors buy from the stalls' shelves (Kiosk).
## - MONEY: the only number the player sees. Visitors buying is the only income. Upgrades are paid with it.
##
## Everything is event driven: signals fire when something changes, nothing polls. The names shown to the
## player come from content/world/resources.json (resources) and Tuning.CURRENCY_NAME.
##
## Hook for the world display (a pallet that swaps sprites by stock level, deferred): connect to
## `stock_fill_changed(res, fraction, level)`; `level` is 0 when empty, else the number of Tuning.STOCK_LEVELS
## thresholds the fill has reached. No economy code needs to change for that.

## Anything the HUD shows changed (stock or money).
signal changed
signal money_changed(money: int)
## Any resource's count changed; `stock` is the total of all of them.
signal stock_changed(stock: int)
## The fill level of one resource (a Tuning.STOCK_LEVELS threshold was crossed, or the cap changed): fraction 0..1.
signal stock_fill_changed(res: String, fraction: float, level: int)
## One resource reached its cap: the jobs that make it stop.
signal store_full(res: String)
## One resource, having been full, fell below Tuning.STORE_RESUME_FRACTION of its cap: its jobs may resume.
signal space_available(res: String)

## What the store holds, per resource. `stock` is the total of all of them.
var _stock := {}
var stock: int:
	get:
		return total()
var money := 0
## Units sold over the whole game (persisted); drives the "busy_shop" flag.
var units_sold := 0
## Debug: added to the stage's cap (still limited by Tuning.STOCK_HARD_MAX).
var debug_cap_bonus := 0

## Debug (not saved): units that went into / came out of the store since the game started, for the debug panel's flow line.
var flow_in := 0
var flow_out := 0
var _flow_since := Time.get_ticks_msec()

var _full := {}  # resource -> true while its jobs are paused: set at its cap, cleared below the resume threshold
var _level := {}  # resource -> the last reported fill level
var _last_cap := 0


func _ready() -> void:
	# The building's stage decides the cap: a new stage (or a loaded save) re-checks the store.
	Home.changed.connect(_cap_may_have_changed)


# ------------------------------------------------------------------ stock

## Units of everything in the store.
func total() -> int:
	var n := 0
	for r in _stock:
		n += int(_stock[r])
	return n


## Units of one resource in the store.
func stock_of(res: String) -> int:
	return int(_stock.get(res, 0))


## How many units of EACH resource the store holds at most (this stage's cap, never above the hard maximum).
func capacity() -> int:
	var c := int(Home.current().get("storage_cap", Tuning.STORAGE_CAP_DEFAULT)) + debug_cap_bonus
	return clampi(c, 1, Tuning.STOCK_HARD_MAX)


## Room left for one resource.
func space(res: String) -> int:
	return maxi(0, capacity() - stock_of(res))


## 0..1, for one resource.
func fill(res: String) -> float:
	return clampf(float(stock_of(res)) / float(capacity()), 0.0, 1.0)


## True from the moment a resource's pile fills up until it falls below the resume threshold: the jobs that make it wait.
func jobs_paused(res: String) -> bool:
	return bool(_full.get(res, false))


## Puts up to `units` of `res` into the store; returns how many fitted (the rest stay with the caller).
func add_stock(units: int, res := "fish") -> int:
	var put := mini(maxi(units, 0), space(res))
	if put > 0:
		_stock[res] = stock_of(res) + put
		flow_in += put
		_stock_updated(res)
	_check_full(res)
	return put


## Takes up to `units` of `res` out of the store (a sale); returns how many were taken.
func take_stock(units: int, res := "fish") -> int:
	var took := mini(maxi(units, 0), stock_of(res))
	if took > 0:
		_stock[res] = stock_of(res) - took
		flow_out += took
		_stock_updated(res)
	return took


## Debug text: how much came in and went out since the game started, per real minute.
func flow_text() -> String:
	var minutes := maxf((Time.get_ticks_msec() - _flow_since) / 60000.0, 0.01)
	return "Flow since start: +%d in (%.1f/min), -%d sold (%.1f/min)" % [flow_in, flow_in / minutes, flow_out, flow_out / minutes]


func _check_full(res: String) -> void:
	if stock_of(res) >= capacity() and not jobs_paused(res):
		_full[res] = true
		store_full.emit(res)


func _stock_updated(res: String) -> void:
	stock_changed.emit(total())
	changed.emit()
	var level := 0
	var f := fill(res)
	for t in Tuning.STOCK_LEVELS:
		if f >= t - 0.0001:
			level += 1
	if level != int(_level.get(res, 0)):
		_level[res] = level
		stock_fill_changed.emit(res, f, level)
	_check_resume(res)


func _check_resume(res: String) -> void:
	if jobs_paused(res) and float(stock_of(res)) < float(capacity()) * Tuning.STORE_RESUME_FRACTION:
		_full[res] = false
		space_available.emit(res)


func _cap_may_have_changed() -> void:
	if capacity() == _last_cap:
		return
	_last_cap = capacity()
	_trim_to_capacity()
	for res in Content.resource_order:
		_stock_updated(res)
		_check_full(res)


# ------------------------------------------------------------------ money

func add_money(amount: int) -> void:
	if amount == 0:
		return
	money = maxi(0, money + amount)
	money_changed.emit(money)
	changed.emit()


func can_afford(cost: int) -> bool:
	return money >= cost


## Pays `cost` if there is enough money. Returns whether it did.
func spend(cost: int) -> bool:
	if not can_afford(cost):
		return false
	add_money(-cost)
	return true


## "12 coins" (the currency name lives in Tuning).
func money_text(amount: int) -> String:
	return "%d %s" % [amount, Tuning.CURRENCY_NAME]


# ------------------------------------------------------------------ new game, saving

func reset() -> void:
	_stock.clear()
	money = 0
	units_sold = 0
	debug_cap_bonus = 0
	_full.clear()
	_level.clear()
	stock_changed.emit(0)
	money_changed.emit(money)
	changed.emit()


func get_state() -> Dictionary:
	return {"stock": _stock.duplicate(), "money": money, "units_sold": units_sold}


func set_state(d: Dictionary) -> void:
	debug_cap_bonus = 0
	_stock.clear()
	var saved = d.get("stock", {})
	if saved is Dictionary:
		for r in saved:
			if Content.resources.has(str(r)):
				_stock[str(r)] = clampi(int(saved[r]), 0, capacity())
	money = maxi(0, int(d.get("money", 0)))
	units_sold = maxi(0, int(d.get("units_sold", 0)))
	_full.clear()
	_level.clear()
	for res in Content.resource_order:
		_full[res] = stock_of(res) >= capacity()  # a pile that was full when saved is still waiting to drop below the threshold
		_stock_updated(res)
	money_changed.emit(money)


## Over the cap (a smaller store, an old save): each pile is cut back to the cap.
func _trim_to_capacity() -> void:
	for r in _stock:
		_stock[r] = mini(int(_stock[r]), capacity())


# ------------------------------------------------------------------ debug

func debug_add_stock(units: int, res := "fish") -> void:
	if units >= 0:
		add_stock(units, res)
	else:
		take_stock(-units, res)


## Debug: empties the whole store.
func debug_clear_stock() -> void:
	for r in _stock.keys():
		take_stock(stock_of(str(r)), str(r))


func debug_set_cap_bonus(bonus: int) -> void:
	debug_cap_bonus = bonus
	_cap_may_have_changed()
