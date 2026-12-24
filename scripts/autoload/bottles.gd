extends Node
## Message in a bottle: now and then one washes up on the coast and waits until it is clicked (no penalty for leaving it). It holds a note or
## a piece of a map; the whole map gives a rare decoration. Numbers and texts: content/world/bottles.json.
## Advanced by the island's slow tick (real play time) and by the time away; nothing runs per frame.
## Saved under `bottles` in the save (an optional key: an older save simply starts with no bottle and no pieces).

const PATH := "res://content/world/bottles.json"

var cfg := {}
var terrarium: Terrarium
var node: Bottle  ## the bottle on the island (null when none)
var waiting := false
var cell := Vector2i.ZERO
var next_in := 0.0  ## seconds until the next one washes up (only counts while none is waiting)
var pieces := 0
var notes_in_a_row := 0
var rewarded := false


func _ready() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	cfg = parsed if parsed is Dictionary else {}
	next_in = _first_wait()


func attach(t: Terrarium) -> void:
	terrarium = t


func _first_wait() -> float:
	return float(cfg.get("first_minutes", 3)) * 60.0


## A new island: no bottle, no pieces.
func reset() -> void:
	reset_scene()
	waiting = false
	next_in = _first_wait()
	pieces = 0
	notes_in_a_row = 0
	rewarded = false


## The island is being cleared: drop the node, keep the state.
func reset_scene() -> void:
	if node != null and is_instance_valid(node):
		node.queue_free()
	node = null


func map_pieces() -> int:
	return int(cfg.get("map_pieces", 4))


func is_at(c: Vector2i) -> bool:
	return waiting and cell == c


func advance(real: float) -> void:
	if terrarium == null:
		return
	if waiting:
		if node == null or not _tile_ok(cell):  # something was built or put where it lay
			_show()
		return
	next_in -= real
	if next_in <= 0.0:
		wash_up()


## Puts a bottle on the coast now. False if one is already there or no tile is free (it is tried again on the next tick).
func wash_up() -> bool:
	if waiting or terrarium == null:
		return false
	var c := _pick_cell()
	if c == IslandMap.NO_CELL:
		return false
	waiting = true
	cell = c
	_show()
	return true


func _tile_ok(c: Vector2i) -> bool:
	return terrarium.map.is_land(c) and terrarium.map.can_place(Terrarium.TRASH_DEF, c)["ok"]


## A free tile on the island's edge; the two edges facing the player come first, where buildings hide it least.
func _pick_cell() -> Vector2i:
	var front: Array[Vector2i] = []
	var rest: Array[Vector2i] = []
	for c in terrarium.map.land_cells:
		if not _tile_ok(c) or terrarium.weeds.has(c):
			continue
		if not terrarium.map.is_land(c + Vector2i(1, 0)) or not terrarium.map.is_land(c + Vector2i(0, 1)):
			front.append(c)
		elif not terrarium.map.is_land(c + Vector2i(-1, 0)) or not terrarium.map.is_land(c + Vector2i(0, -1)):
			rest.append(c)
	var pool := front if not front.is_empty() else rest
	return pool[randi() % pool.size()] if not pool.is_empty() else IslandMap.NO_CELL


## (Re)creates the node on `cell`, moving to another tile if that one is taken now. With no free tile the bottle stays hidden until one is.
func _show() -> void:
	reset_scene()
	if not _tile_ok(cell):
		var c := _pick_cell()
		if c == IslandMap.NO_CELL:
			return
		cell = c
	node = Bottle.new()
	node.cell = cell
	node.position = terrarium.map.anchor(cell)
	terrarium.add_sorted(node)


func hit(p: Vector2) -> bool:
	return node != null and is_instance_valid(node) and node.hit_test(p)


## The player clicked it. `force` ("note" or "map") is for tests and the debug panel; otherwise it is rolled.
func open(force := "") -> void:
	if not waiting:
		return
	var at: Vector2 = terrarium.map.anchor(cell)
	waiting = false
	reset_scene()
	next_in = randf_range(float(cfg.get("min_minutes", 20)), float(cfg.get("max_minutes", 40))) * 60.0
	var is_map := not rewarded and (force == "map" or (force == "" \
		and (notes_in_a_row >= int(cfg.get("map_pity", 3)) or randf() < float(cfg.get("map_chance", 0.35)))))
	terrarium.spawn_fx("sparkle", at)
	if is_map:
		_found_piece()
	else:
		_read_note()
	SaveSystem.save_game()


func _read_note() -> void:
	notes_in_a_row += 1
	var notes: Array = cfg.get("notes", [])
	if notes.is_empty():
		return
	var text := str(notes[randi() % notes.size()])
	Chronicle.note("bottle", 1, {"kind": "note", "note": text})
	terrarium.toast.emit("A note: \"%s\"" % text)


func _found_piece() -> void:
	notes_in_a_row = 0
	pieces += 1
	if pieces < map_pieces():
		Chronicle.note("bottle", 1, {"kind": "map", "n": pieces, "of": map_pieces()})
		terrarium.toast.emit("A map piece! %d of %d." % [pieces, map_pieces()])
		return
	rewarded = true
	var id := str(cfg.get("reward", ""))
	var reward_name := str(Content.placeable_def(id).get("name", id)).to_lower()
	if id != "":
		Workshop.inv_add(id)
	Chronicle.note("bottle", 1, {"kind": "map_done", "reward": reward_name})
	terrarium.toast.emit("The map is complete! You found a %s (in the workshop)." % reward_name)


func get_state() -> Dictionary:
	return {"waiting": waiting, "cell": [cell.x, cell.y], "next_in": next_in, "pieces": pieces, "notes_in_a_row": notes_in_a_row, "rewarded": rewarded}


## Call after the island and what stands on it are loaded.
func set_state(d: Dictionary) -> void:
	reset()
	if d.is_empty():
		return
	next_in = float(d.get("next_in", next_in))
	pieces = int(d.get("pieces", 0))
	notes_in_a_row = int(d.get("notes_in_a_row", 0))
	rewarded = bool(d.get("rewarded", false))
	waiting = bool(d.get("waiting", false))
	var c: Array = d.get("cell", [])
	if c.size() == 2:
		cell = Vector2i(int(c[0]), int(c[1]))
	if waiting and terrarium != null:
		_show()
