class_name SoftClaims
extends RefCounted
## SOFT tile claims: residents and visitors prefer tiles that no other character stands on or walks to.
## This is separate from Occupancy (static: what is ON a tile) and from its hard single-owner claims (work spots,
## stand tiles, the counter): those stay exclusive and are not handled here.
##
## One map for the island: tile -> the people who stand on it or are walking to it. Rules:
## - Residents have priority over visitors (and candidates). A resident ignores visitors when choosing; the visitor then
##   yields after a small random delay and picks another free tile nearby.
## - Between the same role it is first come, first served: someone already standing is never shuffled.
## - If there is no free tile in range, the tile is shared (counted in `shares`); nothing is ever refused.
## - Paths may cross occupied tiles. Chickens do not count. People indoors hold nothing.
## Everything is event driven (a claim is made when someone picks where to stand, released when they walk elsewhere, go in,
## leave or are removed) and a pick looks at no more than (2r+1)^2 tiles. Claims are NOT saved: `rebuild` recreates them
## from where people stand. See DESIGN.md.

var terrarium: Terrarium
var _holders := {}  # Vector2i -> Array[Person]
var _cell_of := {}  # Person -> Vector2i
var _rng := RandomNumberGenerator.new()
## Debug counters: tiles shared because nothing free was in range, and visitors who stepped aside for a resident.
var shares := 0
var yields := 0


func _init() -> void:
	_rng.randomize()


func clear() -> void:
	for p in _cell_of.keys():
		if is_instance_valid(p):
			(p as Person)._set_share_offset(0)
	_holders.clear()
	_cell_of.clear()


func holders_at(c: Vector2i) -> Array:
	return _holders.get(c, [])


func cell_of(p: Person) -> Vector2i:
	return _cell_of.get(p, IslandMap.NO_CELL)


func claim_count() -> int:
	return _cell_of.size()


func _rank(p: Person) -> int:
	return 1 if p.role == Person.Role.RESIDENT else 0


## `p` now stands on, or is walking to, `c` (their earlier claim is dropped). A resident arriving on tiles held by visitors
## asks each of them to step aside.
func claim(p: Person, c: Vector2i) -> void:
	if _cell_of.get(p, IslandMap.NO_CELL) == c:
		return
	release(p)
	var list: Array = _holders.get(c, [])
	var others := list.size()
	list.append(p)
	_holders[c] = list
	_cell_of[p] = c
	if others > 0 and _rank(p) == 1:
		for q in list:
			if q != p and _rank(q) == 0:
				(q as Person)._soft_yield_later()
	_refresh_offsets(c)


## Drops `p`'s claim (they walk elsewhere, go inside, board the bus or are removed).
func release(p: Person) -> void:
	if not _cell_of.has(p):
		return
	var c: Vector2i = _cell_of[p]
	_cell_of.erase(p)
	var list: Array = _holders.get(c, [])
	list.erase(p)
	if list.is_empty():
		_holders.erase(c)
	if is_instance_valid(p):
		p._set_share_offset(0)
	_refresh_offsets(c)


## Does somebody of at least `p`'s own rank (other than `p`) hold `c`? A visitor sees everyone; a resident ignores visitors.
func _blocked_for(p: Person, c: Vector2i) -> bool:
	for q in _holders.get(c, []):
		if q != p and (_rank(q) >= _rank(p)):
			return true
	return false


## Is a visitor holding `c` and nobody else a resident? (Used to see whether a visitor must give way.)
func contested_by_higher(p: Person) -> bool:
	var c: Vector2i = cell_of(p)
	for q in _holders.get(c, []):
		if q != p and _rank(q) > _rank(p):
			return true
	return false


## Where `p` should stand when they "stand around near `target`": `target` if nobody of at least their own rank holds it (a resident
## ignores visitors, who will give way; a visitor avoids everyone), else the nearest such tile within CLAIM_RADIUS, else `target`
## shared. Tiles with an interaction tag (door, serving, waiting, dock approach, fishing spots...), objects and blocked tiles
## are never chosen. Only looks at the tiles around `target`.
func pick(p: Person, target: Vector2i) -> Vector2i:
	var map := terrarium.map
	var r := Tuning.CLAIM_RADIUS
	var best := IslandMap.NO_CELL
	var best_d := 1000000
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			var c := target + Vector2i(dx, dy)
			if not standable(map, c) or _blocked_for(p, c):
				continue
			var d := (dx * dx + dy * dy) * 4 + _rng.randi_range(0, 3)  # a random tie-break: no tile is favoured by scan order
			if d < best_d:
				best_d = d
				best = c
	if best != IslandMap.NO_CELL:
		return best
	if _blocked_for(p, target):
		shares += 1
	return target


func standable(map: IslandMap, c: Vector2i) -> bool:
	if not map.is_walkable(c) or map.occ.has_any_ground(c) or map.occ.has_any_tag(c):
		return false
	if map.occ.occupant_type(c) != Occupancy.Occ.NONE and map.occ.occupant_type(c) != Occupancy.Occ.WEED:
		return false
	return map.occ.claimed_by(c) == null


## Tiles one at a time, e.g. "a cliff edge spot only one may use": free of any other soft holder?
func is_free_for(p: Person, c: Vector2i) -> bool:
	for q in _holders.get(c, []):
		if q != p:
			return false
	return true


func _refresh_offsets(c: Vector2i) -> void:
	var list: Array = _holders.get(c, [])
	var n := list.size()
	if n <= 1:
		for q in list:
			(q as Person)._set_share_offset(0)
		return
	for i in n:
		(list[i] as Person)._set_share_offset(int(round((i - (n - 1) * 0.5) * Tuning.CLAIM_SHARE_OFFSET)))


## Rebuild from where people stand (after loading a save). Nobody is asked to move.
func rebuild(people: Array) -> void:
	clear()
	for p in people:
		if is_instance_valid(p) and p.is_inside_tree() and p.holds_claim():
			var c: Vector2i = p.cell
			var list: Array = _holders.get(c, [])
			list.append(p)
			_holders[c] = list
			_cell_of[p] = c
	for c in _holders:
		_refresh_offsets(c)


## Debug check: every claim belongs to a live person who should hold one, and sits in both maps. Repairs and reports.
func sanity() -> int:
	var bad := 0
	for p in _cell_of.keys():
		if not is_instance_valid(p) or not (p as Person).is_inside_tree() or not (p as Person).holds_claim():
			bad += 1
			var c: Vector2i = _cell_of[p]
			_cell_of.erase(p)
			var list: Array = _holders.get(c, [])
			list.erase(p)
			if list.is_empty():
				_holders.erase(c)
	for c in _holders.keys():
		for p in _holders[c]:
			if _cell_of.get(p, IslandMap.NO_CELL) != c:
				bad += 1
	if bad > 0:
		push_warning("SoftClaims: %d stale claims repaired." % bad)
	return bad


func debug_text() -> String:
	return "claims %d on %d tiles, shares %d, yields %d" % [_cell_of.size(), _holders.size(), shares, yields]


## Debug overlay: tile -> [residents holding it, visitors holding it].
func debug_cells() -> Dictionary:
	var out := {}
	for c in _holders:
		var r := 0
		var v := 0
		for q in _holders[c]:
			if _rank(q) == 1:
				r += 1
			else:
				v += 1
		out[c] = [r, v]
	return out
