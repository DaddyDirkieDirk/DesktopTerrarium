extends Node
## Places, removes, grows and saves the worksite objects (farm plot, later beehive ...).
##
## Data: content/worksites/worksites.json; a job lists the ones it needs ('worksites' in jobs.json). Rules: every
## placement goes through IslandMap.can_place; a new object prefers tiles next to objects of the same kind
## (clustering), the first of its kind prefers a margin from the building, the dock and the cliff edge. The
## seeded generator breaks ties, so the same island and the same order of arrivals give the same layout.
## Lifecycle: placed when a resident with the job moves in (or a save loads without one); removed when they
## move out, and the spot is remembered so a replacement with the same job gets it back.
## Nothing here runs per frame: growth is advanced from the island tick (and in one closed-form call offline).

signal changed  # a plate or crop changed: the island repaints
signal placed(ws: Worksite)
signal removed(ws: Worksite)

const PATH := "res://content/worksites/worksites.json"

var defs := {}  # def id -> the JSON entry
var instances: Array[Worksite] = []
## Why the last placements failed (for the debug panel and the log), newest last.
var warnings: Array[String] = []

var terrarium: Terrarium
var _vacant := {}  # def id -> {"tile": Vector2i, "o": int}: where the last one stood
var _placements := 0  # counts placements, so the seeded choice differs every time


func _ready() -> void:
	var f := FileAccess.get_file_as_string(PATH) if FileAccess.file_exists(PATH) else ""
	var json := JSON.new()
	if f == "" or json.parse(f) != OK or not json.data is Dictionary:
		push_warning("Worksites: %s missing or not valid JSON." % PATH)
		return
	defs = (json.data as Dictionary).get("worksites", {})


func attach(t: Terrarium) -> void:
	terrarium = t


## The Occupancy def (for can_place) of a worksite def id.
func place_def(def_id: String) -> Dictionary:
	var d: Dictionary = defs[def_id]
	var fp: Array = d.get("footprint", [1, 1])
	var stand: Array[Vector2i] = []
	for s in d.get("stand", []):
		stand.append(Vector2i(int(s[0]), int(s[1])))
	var os: Array = []
	for o in d.get("orientations", [0]):
		os.append(int(o))
	return Occupancy.def(def_id, Occupancy.Occ.WORKSITE, Vector2i(int(fp[0]), int(fp[1])),
		{"orientations": os, "stand": stand, "blocks": bool(d.get("blocks", true))})


# ------------------------------------------------------------------ queries

func for_owner(owner: String) -> Worksite:
	for ws in instances:
		if ws.owner == owner:
			return ws
	return null


func count_of(def_id: String, owner := "") -> int:
	var n := 0
	for ws in instances:
		if ws.id == def_id and (owner == "" or ws.owner == owner):
			n += 1
	return n


func is_instance(ws: Worksite) -> bool:
	return instances.has(ws)


func is_live(ws: Worksite) -> bool:
	return instances.has(ws) and not ws.lifted


## What a resident's job needs: {def id: count}.
func needs_of(archetype: String) -> Dictionary:
	return Residents.job_for(archetype).get("worksites", {})


## "" if the island has room for everything this person's job needs, otherwise a sentence for the invite card.
func no_space_note(archetype: String) -> String:
	if terrarium == null:
		return ""
	for def_id in needs_of(archetype):
		if not defs.has(def_id):
			continue
		var missing := int(needs_of(archetype)[def_id]) - count_of(def_id, archetype) - count_of(def_id, "")
		if missing > 0 and _candidates(def_id).is_empty():
			return "There is no room on the island for their %s. They would do activities instead." % \
				str(defs[def_id].get("name", def_id)).to_lower()
	return ""


# ------------------------------------------------------------------ lifecycle

## When true, a resident who moves in gets their objects placed for them (the old behaviour; debug and the old checks). Normally false:
## objects are placed by the player (Residents page: Place / Auto place).
var auto_place_on_move_in := false


## A resident moved in (or a save loaded): they take over unowned objects of the kinds their job needs (a spare plot a previous farmer left
## behind). What they still lack is OWED: the book lists it and the resident shows a bubble until it is placed.
func ensure_for(archetype: String) -> void:
	if terrarium == null:
		return
	var needs := needs_of(archetype)
	for def_id in needs:
		var missing := int(needs[def_id]) - count_of(def_id, archetype)
		for ws in instances:
			if missing <= 0:
				break
			if ws.id == def_id and ws.owner == "":
				ws.owner = archetype
				missing -= 1
				changed.emit()
	if auto_place_on_move_in:
		auto_place_for(archetype)


## What this resident's job still needs: one def id per missing object.
func owed(archetype: String) -> Array[String]:
	var out: Array[String] = []
	var needs := needs_of(archetype)
	for def_id in needs:
		if not defs.has(def_id):
			continue
		for i in int(needs[def_id]) - count_of(def_id, archetype) - Workshop.pending_for(archetype, str(def_id)):
			out.append(str(def_id))
	return out


## Everything owed on the island now: [{archetype, def_id}], residents in list order.
func owed_all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}  # owed is counted per archetype (a job needs N objects per person KIND), so two of the same archetype must not list it twice
	for p in Residents.people():
		if p.role != Person.Role.RESIDENT or seen.has(p.archetype):
			continue
		seen[p.archetype] = true
		for def_id in owed(p.archetype):
			out.append({"archetype": p.archetype, "def_id": def_id})
	return out


## Objects on the island that belong to nobody (their resident moved out): they stay until the player removes them.
func spares() -> Array[Worksite]:
	var out: Array[Worksite] = []
	for ws in instances:
		if ws.owner == "":
			out.append(ws)
	return out


## "Auto place": puts whatever this resident's job lacks where the clustering logic likes it. Returns how many could not be placed.
func auto_place_for(archetype: String) -> int:
	var failed := 0
	var needs := needs_of(archetype)
	for def_id in needs:
		if not defs.has(def_id):
			push_warning("Worksites: job needs unknown worksite '%s'." % def_id)
			continue
		for i in int(needs[def_id]) - count_of(def_id, archetype):
			if place(def_id, archetype) == null:
				_warn("No room for %s's %s: the island has no valid position. They will do activities instead."
					% [Residents.entry_name(archetype), str(defs[def_id].get("name", def_id)).to_lower()])
				failed += 1
	return failed


## Places one object for `owner`. Null (and nothing placed) if no valid position exists.
func place(def_id: String, owner: String) -> Worksite:
	var cands := _candidates(def_id)
	if cands.is_empty():
		return null
	var pick: Dictionary = _choose(def_id, cands)
	return _create(def_id, owner, pick["tile"], int(pick["o"]), pick["stand"], pick["cells"])


## Places one object at a spot the player chose (the ghost placement validated it; `r` is its can_place answer). The caller clears people off the tiles.
func place_at(def_id: String, owner: String, tile: Vector2i, o: int, r: Dictionary) -> Worksite:
	return _create(def_id, owner, tile, o, r["stand"], r["cells"])


## Where "Auto place" would put one: the tile and orientation the clustering logic picks, or {} if there is no room (the ghost starts there).
func suggest(def_id: String) -> Dictionary:
	var cands := _candidates(def_id)
	if cands.is_empty():
		return {}
	var pick := _choose(def_id, cands)
	return {"tile": pick["tile"], "o": pick["o"]}


var _debug_n := 0

## Debug: place one of `def_id` for a made-up owner (to test clustering and the no-room case). Null if there is no room.
func debug_place(def_id: String) -> Worksite:
	_debug_n += 1
	return place(def_id, "debug%d" % _debug_n)


## Every light the worksites give (see Worksite.light_source): [{"pos", "radius", "glow", "on"}]. For night lighting later.
func light_sources() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ws in instances:
		var l := ws.light_source()
		if not l.is_empty():
			out.append(l)
	return out


## Debug: every campfire is lit (COOKING) or put out (IDLE).
func debug_set_campfire(cooking: bool) -> void:
	for ws in instances:
		if ws.behaviour() == "campfire":
			ws.state["cooking"] = cooking
			ws.refresh_views()


## Debug: every mushroom log jumps to growth stage `stage` (the last stage = ready to pick).
func debug_set_mushroom_stage(stage: int) -> void:
	for ws in instances:
		if ws.behaviour() == "mushrooms":
			ws.debug_set_stage(stage)


## Debug: one of every worksite def that has none yet (for a made-up owner), to see them all and test clustering.
func debug_place_all() -> void:
	for id in defs:
		if count_of(str(id)) == 0:
			debug_place(str(id))


## Debug: whatever can be collected is ready now (logs at the last stage, hives full, crops grown, coops lay eggs, fires lit).
func debug_force_ready() -> void:
	for ws in instances:
		match ws.behaviour():
			"mushrooms":
				ws.debug_set_stage(3)
			"collect":
				ws.state["fill"] = float(ws.def.get("collect", {}).get("fill_seconds", 180.0))
			"coop":
				ws.lay_eggs(Animals.count_at(ws))
			"campfire":
				ws.state["cooking"] = true
			_:
				ws.advance(100000.0)
		ws.refresh_views()
	changed.emit()


func debug_remove_all() -> void:
	for ws in instances.duplicate():
		if ws.owner.begins_with("debug"):
			_remove(ws)


## A resident moved out: their objects STAY, unowned (spares), until the player removes them; the next resident with that job takes them over.
func release_owner(owner: String) -> void:
	var any := false
	for ws in instances:
		if ws.owner == owner:
			ws.owner = ""
			any = true
	if any:
		changed.emit()


func remove_all_of(def_id: String) -> void:
	for ws in instances.duplicate():
		if ws.id == def_id:
			_remove(ws)


## Objects whose owner no longer lives here (after debug_clear, for instance) become spares; they are not deleted.
func prune_orphans() -> void:
	for ws in instances:
		if ws.owner == "":
			continue
		var alive := false
		for p in Residents.people():
			if p.archetype == ws.owner:
				alive = true
				break
		if not alive:
			ws.owner = ""


func reset_scene() -> void:
	Animals.clear_all()
	for ws in instances:
		_free_views(ws)
		if terrarium != null:
			for c in ws.cells:
				terrarium.map.occ.clear_occupant(c)
				if bool(ws.def.get("blocks", true)):
					terrarium.map.set_blocked(c, false)
			terrarium.map.occ.remove_tag(ws.stand, Occupancy.Tag.STAND)
	instances.clear()
	_vacant.clear()
	_placements = 0


## Takes one object away for good (Markus, from the Island page). Its tiles are free again.
func remove(ws: Worksite) -> void:
	_remove(ws)
	terrarium.hull_changed()
	SaveSystem.save_game()


func _remove(ws: Worksite) -> void:
	instances.erase(ws)
	for c in ws.cells:
		terrarium.map.occ.clear_occupant(c)
		if bool(ws.def.get("blocks", true)):
			terrarium.map.set_blocked(c, false)
	terrarium.map.occ.remove_tag(ws.stand, Occupancy.Tag.STAND)
	_free_views(ws)
	_vacant[ws.id] = {"tile": ws.tile, "o": ws.orientation}
	removed.emit(ws)
	changed.emit()


## MOVING (Phase 3). `lift` takes the object up: its tiles, blocking and stand tag are free and it is hidden, but it stays in `instances` with its owner and its
## state (crops, eggs, chickens' home). `drop` puts it down at a spot the placement validated (`r` is that can_place answer) or, after Esc, at the old one.
func lift(ws: Worksite) -> void:
	for c in ws.cells:
		terrarium.map.occ.clear_occupant(c)
		if bool(ws.def.get("blocks", true)):
			terrarium.map.set_blocked(c, false)
	if ws.stand != Vector2i(-1, -1):
		terrarium.map.occ.remove_tag(ws.stand, Occupancy.Tag.STAND)
	ws.lifted = true
	_free_views(ws)
	terrarium.hull_changed()
	changed.emit()


func drop(ws: Worksite, tile: Vector2i, o: int, r: Dictionary) -> void:
	var map := terrarium.map
	ws.tile = tile
	ws.orientation = o
	ws.cells = r["cells"]
	ws.stand = r["stand"]
	ws.lifted = false
	for c in ws.cells:
		var w: Weed = terrarium.weeds.get(c)
		if w != null:
			terrarium.remove_weed(w)
		map.occ.set_occupant(c, Occupancy.Occ.WORKSITE, null)
		if bool(ws.def.get("blocks", true)):
			map.set_blocked(c, true)
	if ws.stand != Vector2i(-1, -1):
		var sw: Weed = terrarium.weeds.get(ws.stand)
		if sw != null:
			terrarium.remove_weed(sw)
		map.occ.add_tag(ws.stand, Occupancy.Tag.STAND)
	_spawn_views(ws)
	ws.refresh_views()
	Animals.refresh_layout()
	terrarium.hull_changed()
	changed.emit()


func _free_views(ws: Worksite) -> void:
	for v in ws.views:
		if is_instance_valid(v):
			v.queue_free()
	ws.views.clear()


func _warn(text: String) -> void:
	push_warning("Worksites: " + text)
	warnings.append(text)
	if warnings.size() > 20:
		warnings.pop_front()


# ------------------------------------------------------------------ placement

## Every valid {tile, o, stand, cells} for a def on the current island.
func _candidates(def_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if terrarium == null or not defs.has(def_id):
		return out
	var pd := place_def(def_id)
	for c in terrarium.map.land_cells:
		for o in pd["orientations"]:
			var r := terrarium.map.can_place(pd, c, int(o))
			if r["ok"]:
				out.append({"tile": c, "o": int(o), "stand": r["stand"], "cells": r["cells"]})
	return out


## Scores candidates (lower is better) and picks the best, breaking ties with the seeded generator.
## 1. the remembered spot of a previous owner, if it is still valid;
## 2. next to objects of the same kind: sharing an edge is best, then the nearest within PLACE_CLUSTER_RADIUS;
## 3. the first of its kind: as far as PLACE_MARGIN from the building, the dock and the cliff edge if possible.
func _choose(def_id: String, cands: Array[Dictionary]) -> Dictionary:
	if _vacant.has(def_id):
		var v: Dictionary = _vacant[def_id]
		for c in cands:
			if c["tile"] == v["tile"] and c["o"] == v["o"]:
				return c
	var same: Array[Worksite] = []
	for ws in instances:
		if ws.id == def_id:
			same.append(ws)
	var best := 1000000
	var tied: Array[Dictionary] = []
	for c in cands:
		var s := _cluster_score(c["cells"], same) if not same.is_empty() else _margin_score(c["cells"])
		if s < best:
			best = s
			tied = [c]
		elif s == best:
			tied.append(c)
	var rng := RandomNumberGenerator.new()
	rng.seed = terrarium.island_seed * 7919 + _placements
	return tied[rng.randi_range(0, tied.size() - 1)]


func _cluster_score(cells: Array[Vector2i], same: Array[Worksite]) -> int:
	var nearest := 1000
	for ws in same:
		for a in cells:
			for b in ws.cells:
				var d := (a - b).abs()
				if d.x + d.y == 1:
					return 0  # shares an edge
				nearest = mini(nearest, maxi(d.x, d.y))
	return nearest if nearest <= Tuning.PLACE_CLUSTER_RADIUS + 1 else 100 + nearest


## 0 if every tile is at least PLACE_MARGIN from the building, the dock and open sky, more the closer it is.
func _margin_score(cells: Array[Vector2i]) -> int:
	var m := Tuning.PLACE_MARGIN
	var worst := m
	var map := terrarium.map
	for c in cells:
		for dx in range(-m, m + 1):
			for dy in range(-m, m + 1):
				var n := c + Vector2i(dx, dy)
				if not map.is_land(n) or map.occ.has_ground(n, Occupancy.F_FOOTPRINT) or map.occ.has_ground(n, Occupancy.F_DOCK) \
						or map.occ.has_ground(n, Occupancy.F_PLOT):
					worst = mini(worst, maxi(absi(dx), absi(dy)) - 1)
	return m - maxi(worst, 0)


func _create(def_id: String, owner: String, tile: Vector2i, o: int, stand: Vector2i, cells: Array[Vector2i]) -> Worksite:
	var map := terrarium.map
	var ws := Worksite.new()
	ws.id = def_id
	ws.def = defs[def_id]
	ws.owner = owner
	ws.tile = tile
	ws.orientation = o
	ws.cells = cells
	ws.stand = stand
	ws.blank_crops()
	for c in cells:
		var w: Weed = terrarium.weeds.get(c)
		if w != null:
			terrarium.remove_weed(w)  # weeds under the object are cleared
		map.occ.set_occupant(c, Occupancy.Occ.WORKSITE, null)
	if stand != Vector2i(-1, -1):
		var sw: Weed = terrarium.weeds.get(stand)
		if sw != null:
			terrarium.remove_weed(sw)
		map.occ.add_tag(stand, Occupancy.Tag.STAND)
	if bool(ws.def.get("blocks", true)):  # a blocking object (the campfire): walkers go round it
		for c in cells:
			map.set_blocked(c, true)
	instances.append(ws)
	_placements += 1
	_vacant.erase(def_id)
	_spawn_views(ws)
	placed.emit(ws)
	changed.emit()
	return ws


## The canvases of the upright objects (island-local rects, padded by Tuning.MASK_PAD) for the click-through window shape: art that
## sticks out past the island's hull (a tall coop at the edge, flames above a fire) must stay clickable and visible.
## A def may list a bigger drawing than its body in `mask_extra: {"size": [w, h], "pivot": [x, y]}` (the campfire's flames).
func mask_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for ws in instances:
		if ws.layer() != "object" or ws.views.is_empty():
			continue
		var pos: Vector2 = (ws.views[0] as Node2D).position
		var rects: Array = [[ws.def.get("canvas", [16, 16]), ws.def.get("pivot", [8, 12])]]
		var extra: Dictionary = ws.def.get("mask_extra", {})
		if not extra.is_empty():
			rects.append([extra.get("size", [16, 32]), extra.get("pivot", [8, 28])])
		for e in rects:
			var size := Vector2(float(e[0][0]), float(e[0][1]))
			var pivot := Vector2(float(e[1][0]), float(e[1][1]))
			out.append(Rect2(pos - pivot, size).grow(Tuning.MASK_PAD))
	return out


func _spawn_views(ws: Worksite) -> void:
	if ws.layer() == "object":
		var b := WorksiteBody.new()
		b.ws = ws
		var mid := Vector2.ZERO  # the middle of the footprint (a 1x1 object: its own tile)
		for c in ws.cells:
			mid += terrarium.map.anchor(c)
		b.position = mid / float(ws.cells.size())
		terrarium._entities.add_child(b)
		ws.views.append(b)
		return
	for i in ws.cells.size():
		var v := CropView.new()
		v.ws = ws
		v.index = i
		v.cell = ws.cells[i]
		v.position = terrarium.map.anchor(ws.cells[i])
		terrarium._entities.add_child(v)
		ws.views.append(v)


# ------------------------------------------------------------------ growth and drawing

## Island tick (and one bulk call after time away).
func advance(dt: float) -> void:
	for ws in instances:
		ws.advance(dt)


func draw_plates(ci: CanvasItem) -> void:
	for ws in instances:
		if ws.lifted:
			continue
		ws.draw_plate(ci, terrarium.map)


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	var list := []
	for ws in instances:
		list.append(ws.get_state())
	var vac := {}
	for k in _vacant:
		vac[k] = {"tile": [_vacant[k]["tile"].x, _vacant[k]["tile"].y], "o": _vacant[k]["o"]}
	return {"list": list, "vacant": vac, "placements": _placements}


## Restores the objects (after the island and its land are set). An object that no longer fits is dropped; its
## owner gets a new one when they register.
func set_state(d: Dictionary) -> void:
	reset_scene()
	_placements = int(d.get("placements", 0))
	var vac: Dictionary = d.get("vacant", {})
	for k in vac:
		var t: Array = vac[k].get("tile", [0, 0])
		_vacant[str(k)] = {"tile": Vector2i(int(t[0]), int(t[1])), "o": int(vac[k].get("o", 0))}
	for e in d.get("list", []):
		var def_id := str(e.get("id", ""))
		if not defs.has(def_id):
			continue
		var t: Array = e.get("tile", [0, 0])
		var tile := Vector2i(int(t[0]), int(t[1]))
		var o := int(e.get("o", 0))
		var r := terrarium.map.can_place(place_def(def_id), tile, o)
		if not r["ok"]:
			_warn("A saved %s no longer fits (%s); it will be placed again." % [def_id, r["reason"]])
			continue
		var ws := _create(def_id, str(e.get("owner", "")), tile, o, r["stand"], r["cells"])
		ws.restore(e)
		ws.refresh_views()
