class_name EditMode
extends Node2D
## REMOVE and MOVE modes (Phase 3). Started from the workshop chapter of the book (two icon buttons); the book closes, the island is dimmed and only the
## objects the mode applies to stay bright, with a thin outline and a soft highlight under the mouse. The whole window takes the mouse while it is active.
## Time keeps running. Esc, a right-click or the mode's icon in the corner of the window ends it; clicking empty ground does not.
##
## Remove: decorations and work objects. A decoration goes back to the workshop inventory, a work object back to its owner's owed list. An "Undo" bubble
## shows next to the tile for Tuning.UNDO_SECONDS and puts it back. Move: decorations, work objects, the market stall and the workshop (never the main
## building): a click starts normal placement from where it stands (mirror state included). Decorations and work objects: confirming sends Markus, who walks over, picks
## the thing up and puts it down at the new spot himself (it stays put until he has it). Buildings: lifted at once, dropped on confirm, Esc puts it back.
##
## HOW THE DIM IS DONE (cheapest approach): ONE full-window draw item (`_Dim`, drawn once) sits at z 144. Entering the mode raises the node of each applicable object
## to z 145 (a one-off pass over the objects, undone on exit); the flat soil plates, which are drawn by the island itself, are drawn again by this node
## at z 146 together with the outlines. Hit testing is by TILE through a cell -> object table built on entering and after each change. Nothing runs per frame:
## the highlight redraws only when the hovered tile changes, and the undo bubble expires with one one-shot timer.

signal changed(active: bool)

class _Dim extends Node2D:
	func _draw() -> void:
		draw_rect(Rect2(-1200, -1200, 3200, 3200), Color(0.04, 0.03, 0.08, 0.6))


class _Undo extends Node2D:
	var font: Font
	var size := Vector2(30, 13)

	func _draw() -> void:
		var r := Rect2(-size.x * 0.5, 0, size.x, size.y)
		draw_rect(r, Color(0.96, 0.9, 0.76))
		draw_rect(r, Color(0.24, 0.17, 0.1), false, 1.0)
		if font != null:
			draw_string(font, Vector2(r.position.x, r.position.y + 10), "Undo", HORIZONTAL_ALIGNMENT_CENTER, size.x, 10, Color(0.24, 0.17, 0.1))

	func hit(local_point: Vector2) -> bool:
		return visible and Rect2(position + Vector2(-size.x * 0.5, 0), size).has_point(local_point)


const FONT_PATH := "res://art/ui/fonts/PixelifySans.ttf"

var terrarium: Terrarium
var debug_hit := false  ## debug: the info line also names the tile and what the mode would do there
var mode := ""  ## "", "remove" or "move"
var _suspended := false  ## placing a lifted object: the dim steps aside, the ghost is shown
var _cells := {}  ## Vector2i -> {"kind": "place" | "worksite", "obj": Object}
var _raised: Array[Dictionary] = []  ## {"node", "z", "rel"}
var _hover := {}
var _dim: _Dim
var _undo: _Undo
var _undo_data := {}
var _undo_token := 0


func active() -> bool:
	return mode != ""


func _ready() -> void:
	z_index = Tuning.EDIT_HIGHLIGHT_Z
	z_as_relative = false
	visible = false
	_dim = _Dim.new()
	_dim.z_index = Tuning.EDIT_DIM_Z
	_dim.z_as_relative = false
	_dim.visible = false
	add_child(_dim)
	_undo = _Undo.new()
	_undo.z_index = 160
	_undo.z_as_relative = false
	_undo.visible = false
	if ResourceLoader.exists(FONT_PATH):
		_undo.font = load(FONT_PATH) as Font
	terrarium.add_child(_undo)
	terrarium.placement.changed.connect(_on_placement_changed)
	Workshop.changed.connect(func() -> void:  # Markus picked something up or put it down: the table of clickable things is out of date
		if mode != "" and not _suspended:
			_refresh())


## Starts `new_mode` ("remove" or "move"); the same mode again ends it.
func start(new_mode: String) -> void:
	if new_mode == mode:
		stop()
		return
	if mode != "":
		stop()
	if terrarium.placement.active:
		terrarium.placement.cancel()
	mode = new_mode
	_suspended = false
	_enter()
	changed.emit(true)


func stop() -> void:
	if mode == "":
		return
	if terrarium.placement.active:  # something is lifted: Esc puts it back
		terrarium.placement.cancel()
	_leave()
	mode = ""
	_suspended = false
	_hide_undo()  # the Undo bubble belongs to the mode: it goes with it
	changed.emit(false)


func _enter() -> void:
	_build_table()
	_raise()
	_dim.visible = true
	visible = true
	_hover = {}
	terrarium.hull_changed()  # the click-through shape: the whole window
	queue_redraw()


func _leave() -> void:
	_unraise()
	_dim.visible = false
	visible = false
	_cells.clear()
	_hover = {}
	terrarium.hull_changed()


## What the mode applies to, by tile.
func _build_table() -> void:
	_cells.clear()
	for po in terrarium.placed:
		if po.lifted:
			continue
		var cat := str(Content.placeables.get(po.def_id, {}).get("category", ""))
		if cat == "decoration" or (cat == "building" and mode == "move"):
			for c in po.cells:
				_cells[c] = {"kind": "place", "obj": po}
	for ws in Worksites.instances:
		if ws.lifted:
			continue
		for c in ws.cells:
			_cells[c] = {"kind": "worksite", "obj": ws}


func _nodes_of(entry: Dictionary) -> Array:
	if entry["kind"] == "place":
		return [entry["obj"]]
	return (entry["obj"] as Worksite).views


func _raise() -> void:
	_unraise()
	var seen := {}
	for e in _cells.values():
		if seen.has(e["obj"]):
			continue
		seen[e["obj"]] = true
		for n in _nodes_of(e):
			if is_instance_valid(n) and n is Node2D:
				_raised.append({"node": n, "z": (n as Node2D).z_index, "rel": (n as Node2D).z_as_relative})
				(n as Node2D).z_index = Tuning.EDIT_RAISE_Z
				(n as Node2D).z_as_relative = false


func _unraise() -> void:
	for r in _raised:
		if is_instance_valid(r["node"]):
			(r["node"] as Node2D).z_index = int(r["z"])
			(r["node"] as Node2D).z_as_relative = bool(r["rel"])
	_raised.clear()


func _refresh() -> void:
	_build_table()
	_raise()
	queue_redraw()


func _on_placement_changed(on: bool) -> void:
	if mode == "":
		return
	if on:  # a lifted object is being placed: show the island as it is
		_suspended = true
		_unraise()
		_dim.visible = false
		visible = false
	elif _suspended:  # confirmed or put back: back to picking
		_suspended = false
		_enter()


# ------------------------------------------------------------------ input

## Mouse and keys while the mode is active (Terrarium forwards them; mouse buttons and keys are swallowed). Returns nothing.
func handle_input(event: InputEvent) -> void:
	if _suspended:
		return
	var mm := event as InputEventMouseMotion
	if mm != null:
		_set_hover(_entry_at(terrarium.pos_to_cell(terrarium.get_local_mouse_position())))
		if debug_hit:
			terrarium.hover_info.emit(debug_hit_text())
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			stop()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if undo_hit():
				undo()
				return
			var e := _entry_at(terrarium.pos_to_cell(terrarium.get_local_mouse_position()))
			if not e.is_empty():
				_act(e)
		return
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		stop()


func _entry_at(c: Vector2i) -> Dictionary:
	var e: Dictionary = _cells.get(c, {})
	if not e.is_empty() and (e["obj"] as Object) != null and bool(e["obj"].lifted):  # Markus has just picked it up
		return {}
	return e


func _set_hover(e: Dictionary) -> void:
	var same: bool = (e.get("obj") == _hover.get("obj"))
	if same:
		return
	_hover = e
	queue_redraw()


## The tile under the mouse and what the mode would do there (debug).
func debug_hit_text() -> String:
	var c := terrarium.pos_to_cell(terrarium.get_local_mouse_position())
	var e := _entry_at(c)
	if e.is_empty():
		return "tile %s: nothing" % [c]
	var o: Object = e["obj"]
	return "tile %s: %s" % [c, (o as PlacedObject).def_id if e["kind"] == "place" else (o as Worksite).id]


func _act(e: Dictionary) -> void:
	if mode == "remove":
		_remove(e)
	elif mode == "move":
		_move(e)


# ------------------------------------------------------------------ remove

func _remove(e: Dictionary) -> void:
	_hover = {}
	if e["kind"] == "place":
		var po: PlacedObject = e["obj"]
		var data := {"kind": "place", "id": po.def_id, "tile": po.tile, "o": po.orientation}
		var at := terrarium.map.anchor(po.cells[0])
		terrarium.remove_placed(po)
		Workshop.inv_add(data["id"])
		terrarium.spawn_fx("dust", at)
		SaveSystem.save_game()
		_show_undo(data, at)
	else:
		var ws: Worksite = e["obj"]
		var data := {"kind": "worksite", "id": ws.id, "owner": ws.owner, "tile": ws.tile, "o": ws.orientation, "state": ws.get_state()}
		var at := terrarium.map.anchor(ws.cells[0])
		Worksites.remove(ws)  # its owner finishes what they hold and delivers it (the usual rule); the object is owed again
		terrarium.spawn_fx("dust", at)
		_show_undo(data, at)
	_refresh()


func _show_undo(data: Dictionary, at: Vector2) -> void:
	_undo_data = data
	_undo.position = at + Vector2(0, -30)
	_undo.visible = true
	_undo.queue_redraw()
	_undo_token += 1
	var token := _undo_token
	terrarium.get_tree().create_timer(Tuning.UNDO_SECONDS).timeout.connect(func() -> void:
		if token == _undo_token:
			_hide_undo())


func _hide_undo() -> void:
	_undo_data = {}
	_undo.visible = false


func undo_hit() -> bool:
	return not _undo_data.is_empty() and _undo.hit(terrarium.get_local_mouse_position())


## The undo bubble was clicked: the removed thing goes back where it was (if the spot is still free).
func undo() -> bool:
	var d := _undo_data
	_hide_undo()
	if d.is_empty():
		return false
	var ok := false
	var tile: Vector2i = d["tile"]
	var o := int(d["o"])
	if d["kind"] == "place":
		var r := terrarium.map.can_place_plus(Content.placeable_def(str(d["id"])), tile, o, terrarium.people_cells())
		if bool(r["ok"]) and Workshop.inv_take(str(d["id"])):
			terrarium.place_object(str(d["id"]), tile, o)
			ok = true
	else:
		var r := terrarium.map.can_place_plus(Worksites.place_def(str(d["id"])), tile, o, terrarium.people_cells())
		if bool(r["ok"]):
			var owner := str(d["owner"])
			var here := false
			for p in Residents.people():
				if p.archetype == owner:
					here = true
			if here and not Worksites.owed(owner).has(str(d["id"])):  # already replaced (placed again or ordered): a second one would be a free copy, and its chickens
				terrarium.toast.emit("They already have a replacement.")
				if active() and not _suspended:
					_refresh()
				return false
			var ws := terrarium.place_worksite(str(d["id"]), owner if here else "", tile, o, r)
			ws.restore(d["state"])
			ws.refresh_views()
			ok = true
	if not ok:
		terrarium.toast.emit("The spot is taken.")
	if active() and not _suspended:
		_refresh()
	return ok


# ------------------------------------------------------------------ move

func _move(e: Dictionary) -> void:
	_hover = {}
	var obj: Object = e["obj"]
	if e["kind"] == "place":
		var po: PlacedObject = obj
		if str(Content.placeables.get(po.def_id, {}).get("category", "")) == "building":
			# Buildings move at once (Markus lives in one of them): lifted now, put down on confirm, Esc puts it back.
			terrarium.lift_placed(po)
			terrarium.placement.start(po.def_id, {"free": true, "move": po, "tile": po.tile, "orientation": po.orientation})
			return
	if Workshop.exists() and Workshop.targeted(obj):
		terrarium.toast.emit("Markus is already on it.")
		return
	if not Workshop.exists():
		terrarium.toast.emit("There is no workshop to do the work.")
		return
	# Decorations and work objects: Markus picks them up and carries them. Until he does they stay where they are.
	if e["kind"] == "place":
		var d := obj as PlacedObject
		terrarium.placement.start(d.def_id, {"free": true, "move": d, "deferred": true, "tile": d.tile, "orientation": d.orientation})
	else:
		var ws := obj as Worksite
		terrarium.placement.start_worksite(ws.id, ws.owner, {"move": ws, "deferred": true})


# ------------------------------------------------------------------ drawing the highlight

func _draw() -> void:
	if not active() or _suspended:
		return
	var map := terrarium.map
	for ws in Worksites.instances:  # the flat soil plates belong to the island's own drawing: draw them again above the dim
		if not ws.lifted and _cells.has(ws.cells[0]):
			ws.draw_plate(self, map)
	var seen := {}
	for e in _cells.values():
		if seen.has(e["obj"]):
			continue
		seen[e["obj"]] = true
		var hot: bool = e["obj"] == _hover.get("obj")
		for c in _cells_of(e):
			var poly := map.cell_polygon(c)
			if hot:
				draw_colored_polygon(poly, Color(1, 1, 1, 0.22))
			var closed := poly.duplicate()
			closed.append(poly[0])
			draw_polyline(closed, Color(1, 0.95, 0.75, 0.95 if hot else 0.45), 1.0)


func _cells_of(e: Dictionary) -> Array:
	return (e["obj"] as PlacedObject).cells if e["kind"] == "place" else (e["obj"] as Worksite).cells
