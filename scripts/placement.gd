class_name Placement
extends Node2D
## PLACEMENT MODE: one framework for placing buildings, decorations and residents' work objects. A transparent ghost follows the mouse,
## snapped to the grid, green when the spot is valid and red (with a short reason) when not; the footprint and the access tiles are drawn
## as faint outlines. Left click confirms (only when valid), right click or Esc cancels, R rotates. While it is active the whole window
## takes the mouse (the click-through shape covers everything) and the book is hidden; time keeps running; cancelling costs nothing.
##
## Rules live in IslandMap.can_place_plus (land, dock, interaction tags, occupants, access tiles, "nothing may block a path to an entrance
## or a working spot", room for characters standing there). Cost: nothing while inactive; while active the validity is recomputed only when
## the hovered tile or the orientation changes (cached per tile and orientation, on grid cells only, never on sprites) and re-checked at the click.

signal changed(active: bool)
signal placed(obj: PlacedObject)

const NO := Vector2i(-1000, -1000)
const GHOST_ALPHA := Tuning.GHOST_ALPHA
const FLIP_SEEN := "flip_icon"  ## entry in Settings.hints_seen: the player has flipped a building once
const FLIP_ICON := "res://art/ui/icon_flip.png"

var terrarium: Terrarium
var active := false
var def_id := ""
var entry := {}
var def := {}
var orientation := 0
var tile := NO
var free := false  ## debug: costs nothing
var is_worksite := false  ## placing a resident's work object (farm plot ...), not a placeable
var worksite_owner := ""  ## the resident (archetype id) who will own it
var move_target: PlacedObject = null  ## moving this decoration or building (taken up with Terrarium.lift_placed; Esc puts it back)
var move_ws: Worksite = null  ## moving this work object (taken up with Worksites.lift)
var use_inventory := false  ## placing a decoration from the workshop inventory: free, and one item is used up
var move_deferred := false  ## the move is carried out by Markus (the object stays where it is until he picks it up); false: it is lifted now and dropped on confirm (buildings)
var _from_tile := NO
var _from_o := 0
var _cache := {}  ## Vector3i(x, y, orientation) -> can_place_plus answer
var _result := {}
var _message := ""  ## shown instead of the reason for a moment after a refused click
var _hover_calls := 0  ## debug counter: how many validity computations happened (the test checks the cache)


func _ready() -> void:
	visible = false
	z_index = 150
	z_as_relative = false
	set_process(false)


## Starts placing `id`. `opts`: free (bool, no cost), tile (the starting tile; else the suggestion or the mouse).
func start(id: String, opts := {}) -> bool:
	if not Content.placeables.has(id):
		return false
	cancel()
	is_worksite = false
	worksite_owner = ""
	move_ws = null
	move_target = opts.get("move", null)
	move_deferred = bool(opts.get("deferred", false))
	def_id = id
	entry = Content.placeables[id]
	def = Content.placeable_def(id)
	orientation = int(opts.get("orientation", 0))
	use_inventory = bool(opts.get("inventory", false))
	free = bool(opts.get("free", false)) or use_inventory
	if move_target != null:
		_from_tile = move_target.tile
		_from_o = move_target.orientation
	_cache.clear()
	_message = ""
	active = true
	visible = true
	var start_tile: Vector2i = opts.get("tile", suggested_tile())
	tile = start_tile if start_tile != NO else terrarium.pos_to_cell(terrarium.get_local_mouse_position())
	_recompute()
	changed.emit(true)
	queue_redraw()
	return true


## Starts placing a work object (a worksite def of content/worksites/worksites.json) for the resident `owner_arch`. The ghost starts at the
## spot "Auto place" would choose. Same rules, same cache, same confirm and cancel as any placeable; free of charge.
func start_worksite(wid: String, owner_arch: String, opts := {}) -> bool:
	if not Worksites.defs.has(wid):
		return false
	cancel()
	is_worksite = true
	move_target = null
	use_inventory = false
	move_ws = opts.get("move", null)
	move_deferred = bool(opts.get("deferred", false))
	worksite_owner = owner_arch
	def_id = wid
	var wd: Dictionary = Worksites.defs[wid]
	entry = {"name": wd.get("name", wid), "cost": 0, "canvas": wd.get("canvas", [16, 16])}
	def = Worksites.place_def(wid)
	orientation = 0
	free = true
	_cache.clear()
	_message = ""
	active = true
	visible = true
	var s := Worksites.suggest(wid) if move_ws == null else {}
	if move_ws != null:
		_from_tile = move_ws.tile
		_from_o = move_ws.orientation
		tile = move_ws.tile
		orientation = move_ws.orientation
	elif not s.is_empty():
		tile = s["tile"]
		orientation = int(s["o"])
	else:
		tile = terrarium.pos_to_cell(terrarium.get_local_mouse_position())
	_recompute()
	changed.emit(true)
	queue_redraw()
	return true


## Where to start: the spot the existing clustering logic suggests, when there is one (work objects: Phase 6), else NO (the mouse).
func suggested_tile() -> Vector2i:
	return NO


## Esc or a right-click while moving something puts it back exactly where it was.
func _put_back() -> void:
	if move_deferred:  # nothing was lifted
		move_target = null
		move_ws = null
		move_deferred = false
		return
	if move_target != null and is_instance_valid(move_target):
		terrarium.drop_placed(move_target, _from_tile, _from_o)
	elif move_ws != null and Worksites.is_instance(move_ws):
		var r := terrarium.map.can_place(Worksites.place_def(move_ws.id), _from_tile, _from_o)
		if r["ok"]:
			Worksites.drop(move_ws, _from_tile, _from_o, r)
	move_target = null
	move_ws = null


func cancel() -> void:
	if not active:
		return
	_put_back()
	active = false
	visible = false
	_cache.clear()
	changed.emit(false)


func rotate_ghost() -> void:
	var allowed: Array = def.get("orientations", [0])
	if allowed.size() <= 1:
		return
	var i := allowed.find(orientation)
	orientation = int(allowed[(i + 1) % allowed.size()])
	if bool(def.get("mirror", false)):
		Settings.mark_hint_seen(FLIP_SEEN)  # the flip icon beside the ghost stays away once the player has flipped
	_recompute()
	queue_redraw()


## Mouse, R and Esc while placing (Terrarium forwards every input event here and swallows it).
func handle_input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm != null:
		var t := terrarium.pos_to_cell(terrarium.get_local_mouse_position())
		if t != tile:
			tile = t
			_message = ""
			_recompute()
			queue_redraw()
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			tile = terrarium.pos_to_cell(terrarium.get_local_mouse_position())
			confirm()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			cancel()
		return
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo:
		if k.keycode == KEY_ESCAPE:
			cancel()
		elif k.keycode == KEY_R:
			rotate_ghost()


## The answer for the current tile and orientation (from the cache unless `fresh`).
func validity(t := tile, o := orientation, fresh := false) -> Dictionary:
	var key := Vector3i(t.x, t.y, o)
	if not fresh and _cache.has(key):
		return _cache[key]
	_hover_calls += 1
	var r := terrarium.map.can_place_plus(def, t, o, terrarium.people_cells())
	if r["ok"] and not is_worksite and bool(entry.get("unique", false)) and terrarium.is_placed(def_id, move_target):
		r = {"ok": false, "reason": "already_built", "cells": r["cells"], "stand": r["stand"]}  # a unique building (one of each house) exists already
	if r["ok"] and not free and int(entry.get("cost", 0)) > 0 and not Economy.can_afford(int(entry.get("cost", 0))):
		r = {"ok": false, "reason": "not_enough_money", "cells": r["cells"], "stand": r["stand"]}
	_cache[key] = r
	return r


func _recompute() -> void:
	_result = validity()


## Left click: re-validate NOW (the island may have changed since the last hover), then place or refuse.
func confirm() -> bool:
	var r := validity(tile, orientation, true)
	_result = r
	if not r["ok"]:
		_message = reason_text(str(r["reason"]))
		queue_redraw()
		return false
	if move_deferred and (move_ws != null or move_target != null):
		Workshop.queue_move(move_ws if move_ws != null else move_target, tile, orientation)
		move_ws = null
		move_target = null
		move_deferred = false
		SaveSystem.save_game()
		_finish()
		placed.emit(null)
		return true
	if is_worksite and move_ws != null:
		Worksites.drop(move_ws, tile, orientation, r)
		terrarium._make_room(r["cells"])
		terrarium.spawn_fx("dust", terrarium.map.anchor((r["cells"] as Array)[0]))
		move_ws = null
		SaveSystem.save_game()
		_finish()
		placed.emit(null)
		return true
	if is_worksite:
		if Workshop.exists():
			Workshop.queue_worksite(def_id, worksite_owner, tile, orientation)  # Markus builds it
			SaveSystem.save_game()
		else:
			terrarium.place_worksite(def_id, worksite_owner, tile, orientation, r)
		active = false
		visible = false
		_cache.clear()
		changed.emit(false)
		placed.emit(null)
		return true
	if move_target != null:
		terrarium.drop_placed(move_target, tile, orientation)
		move_target = null
		_finish()
		placed.emit(null)
		return true
	var cost := 0 if free else int(entry.get("cost", 0))
	if use_inventory and not Workshop.inv_take(def_id):
		_message = "None left"
		queue_redraw()
		return false
	if cost > 0 and not Economy.spend(cost):
		_message = reason_text("not_enough_money")
		queue_redraw()
		return false
	var obj: PlacedObject = null
	if Workshop.handles(def_id):
		Workshop.queue_place(def_id, tile, orientation, cost, use_inventory)  # Markus builds it; cancelling the order refunds (or returns the inventory item)
		SaveSystem.save_game()
	else:
		obj = terrarium.place_object(def_id, tile, orientation)
	active = false
	visible = false
	_cache.clear()
	changed.emit(false)
	placed.emit(obj)
	return true


## Ends placement after a confirmed move (nothing to put back).
func _finish() -> void:
	active = false
	visible = false
	_cache.clear()
	changed.emit(false)


## Plain words for a can_place reason.
static func reason_text(reason: String) -> String:
	if reason.begins_with("blocks_path:"):
		return "Blocks the way to " + reason.substr(12)
	if reason.begins_with("interaction_tag"):
		return "On an interaction tile"
	if reason.begins_with("occupied"):
		return "Something is already there"
	match reason:
		"sky":
			return "Not on land"
		"dock":
			return "Not on the dock"
		"building":
			return "On the building"
		"reserved_plot":
			return "Keep this area free"
		"diagonal_cliff":
			return "Too close to the cliff edge"
		"claimed":
			return "Someone is using it"
		"blocked":
			return "Blocked"
		"orientation":
			return "Cannot face that way"
		"no_stand_tile":
			return "No room to stand beside it"
		"splits_island":
			return "Can't block the path"
		"access_blocked":
			return "Its access tile is blocked"
		"no_room_to_step":
			return "Nobody could step aside"
		"already_built":
			return "Only one of these can be built"
		"needs_edge":
			return "Must stand at the cliff edge"
		"too_near_edge":
			return "Too close to the cliff edge"
		"paved":
			return "Nothing grows on paving"
		"not_enough_money":
			return "Not enough money"
	return reason


# ------------------------------------------------------------------ drawing the ghost

func _draw() -> void:
	if not active or _result.is_empty():
		return
	var map := terrarium.map
	var ok: bool = _result["ok"]
	var tint := Color(0.45, 1.0, 0.5) if ok else Color(1.0, 0.4, 0.4)
	var cells: Array[Vector2i] = _result["cells"]
	for c in cells:
		if map.is_floor(c) or map.is_land(c):
			draw_polyline(_closed(map.cell_polygon(c)), Color(tint, 0.6), 1.0)
	for a in Occupancy.access_cells(def, tile, orientation):
		draw_polyline(_closed(map.cell_polygon(a["cell"])), Color(0.5, 0.8, 1.0, 0.7), 1.0)
	if is_worksite:
		for s in Occupancy.stand_cells(def, tile, orientation):
			draw_polyline(_closed(map.cell_polygon(s)), Color(0.5, 0.8, 1.0, 0.7), 1.0)
	var tex := PlacedObject.atlas_texture(entry.get("art", {}))
	var pos := PlacedObject.world_pos(map, cells)
	if tex != null:
		var r: Array = (entry.get("art", {}) as Dictionary).get("rect", [0, 0, 16, 16])
		var an: Array = entry.get("anchor", [r[2] / 2, r[3]])
		var rect := Rect2(pos - Vector2(float(an[0]), float(an[1])), Vector2(float(r[2]), float(r[3])))
		if orientation == 1 and bool(def.get("mirror", false)):  # mirrored building: flip around the anchor, as PlacedObject does
			draw_set_transform(Vector2(pos.x * 2.0, 0.0), 0.0, Vector2(-1.0, 1.0))
		draw_texture_rect_region(tex, rect, Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])), Color(tint, GHOST_ALPHA))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if bool(def.get("mirror", false)) and not Settings.hint_seen(FLIP_SEEN):
			var fi := _flip_icon()
			if fi != null:
				_draw_flip_hint(fi, tex, rect, pos)
	else:
		draw_rect(Rect2(pos - Vector2(6, 12), Vector2(12, 12)), Color(tint, GHOST_ALPHA))
	var text := _message if _message != "" else ("" if ok else reason_text(str(_result["reason"])))
	if text != "":
		var font := ThemeDB.fallback_font
		var at := pos + Vector2(-100, -(float((entry.get("canvas", [16, 16]) as Array)[1]) + 6.0))
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 200, 10, 3, Color(0, 0, 0, 0.85))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 200, 10, Color(1.0, 0.8, 0.8))


## The flip icon and its key, just off the top right of the drawn building (not of its canvas, which is mostly empty).
func _draw_flip_hint(icon: Texture2D, tex: Texture2D, canvas: Rect2, pos: Vector2) -> void:
	var drawn := _drawn_rect(tex)
	var right := canvas.position.x + float(drawn.end.x)
	if orientation == 1:  # the ghost is mirrored around pos, so the picture's left edge is now on the right
		right = 2.0 * pos.x - (canvas.position.x + float(drawn.position.x))
	var at := Vector2(right + 2.0, canvas.position.y + float(drawn.position.y)).round()
	draw_texture(icon, at)
	var font := ThemeDB.fallback_font
	var text_at := at + Vector2(icon.get_width() + 2.0, icon.get_height() * 0.5 + 3.0)
	draw_string_outline(font, text_at, "R", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 3, Color(0, 0, 0, 0.85))
	draw_string(font, text_at, "R", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color.WHITE)


## The visible pixels of the placeable's frame, relative to its canvas (read once per placeable).
func _drawn_rect(tex: Texture2D) -> Rect2i:
	if not _drawn.has(def_id):
		var r: Array = (entry.get("art", {}) as Dictionary).get("rect", [0, 0, 16, 16])
		var frame := Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
		var img := tex.get_image()
		var used := img.get_region(frame).get_used_rect() if img != null and not img.is_empty() else Rect2i()
		_drawn[def_id] = used if used.has_area() else Rect2i(Vector2i.ZERO, frame.size)
	return _drawn[def_id]


var _drawn := {}  ## placeable id -> Rect2i
var _flip_tex: Texture2D


func _flip_icon() -> Texture2D:
	if _flip_tex == null and ResourceLoader.exists(FLIP_ICON):
		_flip_tex = load(FLIP_ICON) as Texture2D
	return _flip_tex


func _closed(poly: PackedVector2Array) -> PackedVector2Array:
	var out := poly.duplicate()
	out.append(poly[0])
	return out
