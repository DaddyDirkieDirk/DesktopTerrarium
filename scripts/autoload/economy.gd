extends Node
## The whole economy: ONE stock of ONE kind of unit, and ONE currency.
##
## - STOCK: what the residents' jobs produce (1 fish = 1 crop = 1 unit). It sits in the building's store,
##   which has a CAP (per building stage, `storage_cap` in content/building/home.json, never above
##   Tuning.STOCK_HARD_MAX). Visitors buy it at the counter window (Phase 4).
## - MONEY: the only number the player sees. Visitors buying is the only income. Upgrades are paid with it.
##
## Everything is event driven: signals fire when something changes, nothing polls. The names shown to the
## player are Tuning.UNIT_NAME and Tuning.CURRENCY_NAME.
##
## Hook for the world display (a pallet that swaps sprites by stock level, deferred): connect to
## `stock_fill_changed(fraction, level)`; `level` is 0 when empty, else the number of Tuning.STOCK_LEVELS
## thresholds the fill has reached. No economy code needs to change for that.

## Anything the HUD shows changed (stock or money).
signal changed
signal money_changed(money: int)
signal stock_changed(stock: int)
## The fill level (a Tuning.STOCK_LEVELS threshold was crossed, or the cap changed): fraction 0..1.
signal stock_fill_changed(fraction: float, level: int)
## The store just reached its cap: resource jobs stop.
signal store_full
## The store, having been full, fell below Tuning.STORE_RESUME_FRACTION of its cap: resource jobs may resume.
signal space_available

var stock := 0
var money := 0
## Units sold over the whole game (persisted); drives the "busy_shop" flag.
var units_sold := 0
## Debug: added to the stage's cap (still limited by Tuning.STOCK_HARD_MAX).
var debug_cap_bonus := 0

## Debug (not saved): units that went into / came out of the store since the game started, for the debug panel's flow line.
var flow_in := 0
var flow_out := 0
var _flow_since := Time.get_ticks_msec()

var _full := false  # resource jobs are paused: set at the cap, cleared below the resume threshold
var _level := 0
var _last_cap := 0


func _ready() -> void:
	# The building's stage decides the cap: a new stage (or a loaded save) re-checks the store.
	Home.changed.connect(_cap_may_have_changed)


# ------------------------------------------------------------------ stock

## How many units the store holds at most (this stage's cap, never above the hard maximum).
func capacity() -> int:
	var c := int(Home.current().get("storage_cap", Tuning.STORAGE_CAP_DEFAULT)) + debug_cap_bonus
	return clampi(c, 1, Tuning.STOCK_HARD_MAX)


func space() -> int:
	return maxi(0, capacity() - stock)


## 0..1.
func fill() -> float:
	return clampf(float(stock) / float(capacity()), 0.0, 1.0)


## True from the moment the store fills up until it falls below the resume threshold: resource jobs wait.
func jobs_paused() -> bool:
	return _full


## Puts up to `units` into the store; returns how many fitted (the rest stay with the caller).
func add_stock(units: int) -> int:
	var put := mini(maxi(units, 0), space())
	if put > 0:
		stock += put
		flow_in += put
		_stock_updated()
	if stock >= capacity() and not _full:
		_full = true
		store_full.emit()
	return put


## Takes up to `units` out of the store (a sale); returns how many were taken.
func take_stock(units: int) -> int:
	var took := mini(maxi(units, 0), stock)
	if took > 0:
		stock -= took
		flow_out += took
		_stock_updated()
	return took


## Debug text: how much came in and went out since the game started, per real minute.
func flow_text() -> String:
	var minutes := maxf((Time.get_ticks_msec() - _flow_since) / 60000.0, 0.01)
	return "Flow since start: +%d in (%.1f/min), -%d sold (%.1f/min)" % [flow_in, flow_in / minutes, flow_out, flow_out / minutes]


func _stock_updated() -> void:
	stock_changed.emit(stock)
	changed.emit()
	var level := 0
	var f := fill()
	for t in Tuning.STOCK_LEVELS:
		if f >= t - 0.0001:
			level += 1
	if level != _level:
		_level = level
		stock_fill_changed.emit(f, level)
	_check_resume()


func _check_resume() -> void:
	if _full and float(stock) < float(capacity()) * Tuning.STORE_RESUME_FRACTION:
		_full = false
		space_available.emit()


func _cap_may_have_changed() -> void:
	if capacity() == _last_cap:
		return
	_last_cap = capacity()
	stock = mini(stock, capacity())
	_stock_updated()
	if stock >= capacity() and not _full:
		_full = true
		store_full.emit()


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
	stock = 0
	money = 0
	units_sold = 0
	debug_cap_bonus = 0
	_full = false
	_level = 0
	stock_changed.emit(stock)
	money_changed.emit(money)
	changed.emit()


func get_state() -> Dictionary:
	return {"stock": stock, "money": money, "units_sold": units_sold}


func set_state(d: Dictionary) -> void:
	debug_cap_bonus = 0
	stock = clampi(int(d.get("stock", 0)), 0, capacity())
	money = maxi(0, int(d.get("money", 0)))
	units_sold = maxi(0, int(d.get("units_sold", 0)))
	_full = stock >= capacity()  # a store that was full when saved is still waiting to drop below the threshold
	_level = 0
	_stock_updated()
	money_changed.emit(money)


# ------------------------------------------------------------------ debug

func debug_add_stock(units: int) -> void:
	if units >= 0:
		add_stock(units)
	else:
		take_stock(-units)


func debug_set_cap_bonus(bonus: int) -> void:
	debug_cap_bonus = bonus
	_cap_may_have_changed()
