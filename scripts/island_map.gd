class_name IslandMap
extends RefCounted
## Everything derived from the land mask: which cells are land, which tiles are cliff
## edges (and which kind), the shared obstacle layer, grid pathfinding, the fishing spots,
## the home and dock plots, and the click-through/visible hull.
## Pure data and maths: no nodes, so it can be tested headless.
##
## All positions are island-local pixels (unscaled). A "walkable" cell is land and not blocked.

const G := Tuning.GRID
const TILE := Tuning.TILE
const NO_CELL := Vector2i(-1, -1)
const INTERIOR_MARGIN := 2  ## a placement "interior" building keeps this many tiles between itself and the open sky
const DIRS4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
## Offsets (island px) around a walker that must also be walkable when smoothing a path.
## ---- Diagonal (45-degree) pieces: derived from the mask, never stored.
## A diagonal piece is a cell cut across its own diagonal; the land is the half-diamond left.
## On an isometric grid such a cut shows up as a flat horizontal cliff (diag_s, diag_n) or a
## straight vertical edge seen edge-on (diag_e, diag_w).
## Lookup table: a convex corner piece (two neighbouring sides open) becomes a diagonal when the
## boundary steps along a diagonal, i.e. a cell offset by one of `along` has the same corner
## piece. A lone corner stays square. To add a variant, add a row here and a name in DIAG_CUT.
const DIAGONALS := {
	"corner_s": {"piece": "diag_s", "along": [Vector2i(-1, 1), Vector2i(1, -1)]},
	"corner_n": {"piece": "diag_n", "along": [Vector2i(-1, 1), Vector2i(1, -1)]},
	"corner_e": {"piece": "diag_e", "along": [Vector2i(1, 1), Vector2i(-1, -1)]},
	"corner_w": {"piece": "diag_w", "along": [Vector2i(1, 1), Vector2i(-1, -1)]},
}
## Screen direction of the removed (open sky) half of each diagonal piece.
const DIAG_CUT := {
	"diag_s": Vector2(0, 1), "diag_n": Vector2(0, -1),
	"diag_e": Vector2(1, 0), "diag_w": Vector2(-1, 0),
}
## How far in from the cut line a fishing cat sits (px).
const DIAG_INSET := 12.0 * Tuning.TILE_SCALE

const WALK_MARGIN: Array[Vector2] = [Vector2.ZERO, Vector2(10, 0) * Tuning.FIXED_SCALE, Vector2(-10, 0) * Tuning.FIXED_SCALE, Vector2(0, 5) * Tuning.FIXED_SCALE, Vector2(0, -5) * Tuning.FIXED_SCALE]

var mask := PackedByteArray()
var land_cells: Array[Vector2i] = []
var centroid_cell := Vector2.ZERO
## Cell -> edge piece name ("interior", "edge_se", "corner_s", "inner_n", ...). See piece_for().
var pieces := {}
## Obstacle layer: Vector2i -> true. Walking characters treat these (and sky) as solid, and
## nothing spawns on them. Rocks use it now; the home building, pots and decorations too.
var blocked := {}
## What is on each tile for PLACEMENT: ground flags (building, dock, reserved plots), interaction tags
## (fishing, serving, waiting, door, delivery, bus stop, dock approach, activity, stand) and at most one
## occupant (weed, decoration, crop, worksite object, lantern). See Occupancy.
var occ := Occupancy.new()
## GROUND layer: Vector2i -> ground type id (content/world/ground.json). A cell that is not in here is plain grass.
## It is not an occupant: anything can still be placed on a paved tile; only what the type forbids (weeds) and
## how fast walkers cross it (the type's `walk` cost) change. Set with set_ground().
var ground := {}
## Structure cells that are also blocked (the home building's footprint).
var structure_cells := {}
## Land cells in a one-cell ring around the plots: never get obstacles (rocks), so there is always
## room to walk around the home and to reach the dock.
var keep_clear := {}
## HOME PLOT (see IslandPlots): origin cell (smallest x and y) of the building footprint, the walkable
## entrance strip (an L along its south-west and south-east faces) and the cell in front of the door. NO_CELL if the island has none.
var home_cell := NO_CELL
var entrance_strip: Array[Vector2i] = []
var entrance := NO_CELL
## The building's working tiles for the CURRENT stage (set_layout): the door and the counter (footprint
## cells on the south-east and south-west walls), the serving spot in front of the counter, the waiting
## spots (in queue order) and the delivery point in front of the door. `entrance` is the delivery point.
var door_cell := NO_CELL
## DOCK ("pier"): the middle land cell of its approach, the approach cells, and the platform cells.
## The platform is open sky in the mask but walkable (nothing can walk off its outer edge).
var pier_cell := NO_CELL
var pier_approach: Array[Vector2i] = []
var pier_platform := {}
## [{cell, facing, offset, pos}] cliff-edge fishing spots; `pos` is where the cat sits.
var fish_spots: Array[Dictionary] = []
## Every land cell that qualifies as a cliff-edge fishing spot (all are tagged FISHING_SPOT; `fish_spots` is the spread-out few).
var fish_candidates: Array[Vector2i] = []
## EVERY fishing spot, cliff and dock: [{cell, facing, offset, pos, kind: "cliff"|"dock"}], one per tagged tile and side.
## Anyone with the fishing job picks from these (and claims the cell while fishing; see Terrarium.claim_fishing_spot).
var fishing_spots: Array[Dictionary] = []
## Visible/clickable outline (convex hull, island-local) and the lowest point of the rock.
var hull := PackedVector2Array()
var bounds := Rect2()
## Extra outline points for a visiting bus's lane (see Visits); they widen `hull` but never `bounds`,
## so the island does not shift when the bus comes and goes.
var visit_points := PackedVector2Array()
var _base_pts := PackedVector2Array()
var underside_apex := Vector2.ZERO
var centroid_pos := Vector2.ZERO

## The island's outline edges that face the viewer (or edge-on), derived from the true cell
## shapes, diagonals included: [{a, b, n}]. The hanging rock is drawn from these.
var front_edges: Array[Dictionary] = []

var _nav: AStarGrid2D
var _walkable_cache: Array[Vector2i] = []
var _walkable_dirty := true


# ------------------------------------------------------------------ geometry

static func corner(x: float, y: float) -> Vector2:
	return Vector2((x - y) * TILE.x * 0.5, (x + y) * TILE.y * 0.5)


static func cell_to_pos(c: Vector2i) -> Vector2:
	return corner(c.x, c.y)


static func pos_to_cell(p: Vector2) -> Vector2i:
	var a := p.x / (TILE.x * 0.5)
	var b := p.y / (TILE.y * 0.5)
	return Vector2i(roundi((a + b) * 0.5), roundi((b - a) * 0.5))


# --------------------------------------------------------------------- setup

func setup(new_mask: PackedByteArray, seed_value: int) -> void:
	mask = new_mask
	_nav = null  # rebuilt below, after the structures are known (the dock platform is walkable)
	blocked.clear()
	ground.clear()
	occ.clear_ground()
	occ.clear_all_tags()
	land_cells.clear()
	for y in G:
		for x in G:
			if mask[y * G + x] == 1:
				land_cells.append(Vector2i(x, y))
	centroid_cell = IslandShape.centroid(mask)
	centroid_pos = corner(centroid_cell.x, centroid_cell.y)
	_compute_pieces()
	_compute_outline()
	_place_structures()
	_build_nav()
	_find_fish_spots(seed_value)
	_compute_hull()


func is_land(c: Vector2i) -> bool:
	return IslandShape.at(mask, c)


func is_blocked(c: Vector2i) -> bool:
	return blocked.has(c)


## Land or the dock platform: a cell something can stand on.
func is_floor(c: Vector2i) -> bool:
	return is_land(c) or pier_platform.has(c)


func is_walkable(c: Vector2i) -> bool:
	return is_floor(c) and not blocked.has(c)


## Kept free of weeds, decor and objects: the home plot, its entrance strip, the dock and ANY interaction tag.
func is_reserved(c: Vector2i) -> bool:
	return occ.is_excluded(c)


## Marks a cell as an obstacle (or clears it). Keeps pathfinding in step.
func set_blocked(c: Vector2i, on: bool) -> void:
	if on:
		blocked[c] = true
	else:
		blocked.erase(c)
	if _nav != null and is_floor(c):
		_nav.set_point_solid(c, on)
	_walkable_dirty = true


## The ground type of a cell ("" = plain grass).
func ground_id(c: Vector2i) -> String:
	return str(ground.get(c, ""))


## Sets the ground type of a land cell ("" = back to grass). Walkers prefer cheap ground (the type's `walk` cost, 1.0 = grass).
func set_ground(c: Vector2i, id: String) -> void:
	if id == "" or not Content.ground_types.has(id):
		ground.erase(c)
	else:
		ground[c] = id
	if _nav != null and is_floor(c):
		_nav.set_point_weight_scale(c, Content.ground_walk_cost(ground_id(c)))


func clear_ground() -> void:
	for c in ground.keys():
		set_ground(c, "")
	ground.clear()


## True if the ground of this cell forbids weeds (paving).
func ground_blocks_weeds(c: Vector2i) -> bool:
	var id := ground_id(c)
	return id != "" and not bool((Content.ground_types.get(id, {}) as Dictionary).get("weeds", true))


## The `placement` rule of a definition: "land" (any land, the default), "edge" (a footprint tile touches the open sky) or
## "interior" (every footprint tile is at least INTERIOR_MARGIN tiles from it). "" if satisfied.
func _placement_problem(cells: Array[Vector2i], def: Dictionary) -> String:
	var rule := str(def.get("placement", "land"))
	if rule == "land":
		return ""
	if rule == "edge":
		for c in cells:
			for d in DIRS4:
				if not is_land(c + d) and not pier_platform.has(c + d):
					return ""
		return "needs_edge"
	if rule == "interior":
		var m := INTERIOR_MARGIN
		for c in cells:
			for dx in range(-m, m + 1):
				for dy in range(-m, m + 1):
					if not is_land(c + Vector2i(dx, dy)):
						return "too_near_edge"
	return ""


func clear_blocked() -> void:
	var cells := blocked.keys()
	for c in cells:
		if not structure_cells.has(c):  # the home building stays; it is part of the island
			set_blocked(c, false)


func walkable_cells() -> Array[Vector2i]:
	if _walkable_dirty:
		_walkable_cache.clear()
		for c in land_cells:
			if not blocked.has(c):
				_walkable_cache.append(c)
		_walkable_dirty = false
	return _walkable_cache


## The walkable cell nearest to `c` (ring search), or NO_CELL if the island has none.
func nearest_walkable(c: Vector2i) -> Vector2i:
	if is_walkable(c):
		return c
	for r in range(1, G):
		var best := NO_CELL
		var best_d := INF
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var n := c + Vector2i(dx, dy)
				if is_walkable(n):
					var d := Vector2(dx, dy).length_squared()
					if d < best_d:
						best_d = d
						best = n
		if best != NO_CELL:
			return best
	return NO_CELL


# ---------------------------------------------------------------- edge pieces

## Names the tile by which neighbours are sky. SE/SW are the two front (visible cliff) sides,
## NW/NE the back sides. Art slots are named after these: see art/island/README.md.
##   interior, edge_se|sw|nw|ne, corner_s|e|w|n (two adjacent sides open),
##   strip_a|b (two opposite sides open), peninsula_se|sw|nw|ne (only that side closed),
##   islet, inner_s|e|w|n (all sides closed but the diagonal beyond that corner is sky).
func piece_for(c: Vector2i) -> String:
	return piece_of(mask, c)


## The same lookup for any mask (used before an IslandMap exists, e.g. to place the plots).
static func piece_of(m: PackedByteArray, c: Vector2i) -> String:
	var se := not IslandShape.at(m, c + Vector2i(1, 0))
	var sw := not IslandShape.at(m, c + Vector2i(0, 1))
	var nw := not IslandShape.at(m, c + Vector2i(-1, 0))
	var ne := not IslandShape.at(m, c + Vector2i(0, -1))
	var open := int(se) + int(sw) + int(nw) + int(ne)
	match open:
		0:
			if not IslandShape.at(m, c + Vector2i(1, 1)):
				return "inner_s"
			if not IslandShape.at(m, c + Vector2i(1, -1)):
				return "inner_e"
			if not IslandShape.at(m, c + Vector2i(-1, 1)):
				return "inner_w"
			if not IslandShape.at(m, c + Vector2i(-1, -1)):
				return "inner_n"
			return "interior"
		1:
			return "edge_se" if se else ("edge_sw" if sw else ("edge_nw" if nw else "edge_ne"))
		2:
			if se and sw:
				return "corner_s"
			if se and ne:
				return "corner_e"
			if sw and nw:
				return "corner_w"
			if nw and ne:
				return "corner_n"
			return "strip_a" if se else "strip_b"
		3:
			return "peninsula_ne" if not ne else ("peninsula_nw" if not nw else ("peninsula_sw" if not sw else "peninsula_se"))
	return "islet"


## Cells of `m` that become 45-degree diagonal pieces (the same rule as _compute_pieces, for any
## mask). The plots must never sit on these.
static func diagonal_set(m: PackedByteArray) -> Dictionary:
	var base := {}
	for y in G:
		for x in G:
			if m[y * G + x] == 1:
				base[Vector2i(x, y)] = piece_of(m, Vector2i(x, y))
	var out := {}
	for c in base:
		var b: String = base[c]
		if DIAGONALS.has(b):
			for d in DIAGONALS[b]["along"]:
				if base.get(c + d, "") == b:
					out[c] = true
					break
	return out


func _compute_pieces() -> void:
	pieces.clear()
	var base := {}
	for c in land_cells:
		base[c] = piece_for(c)
	for c in land_cells:
		var b: String = base[c]
		pieces[c] = b
		if DIAGONALS.has(b):
			for d in DIAGONALS[b]["along"]:
				if base.get(c + d, "") == b:
					pieces[c] = DIAGONALS[b]["piece"]
					break


# ------------------------------------------------------------ diagonal geometry

## Screen direction of the cut-away half for a diagonal cell, or ZERO for an ordinary cell.
func diag_cut(c: Vector2i) -> Vector2:
	return DIAG_CUT.get(pieces.get(c, ""), Vector2.ZERO)


func is_diagonal(c: Vector2i) -> bool:
	return diag_cut(c) != Vector2.ZERO


## The cell's land outline: the full diamond, or the half-diamond for a diagonal piece.
func cell_polygon(c: Vector2i) -> PackedVector2Array:
	return piece_polygon(pieces.get(c, ""), cell_to_pos(c))


## Land outline of a tile piece whose centre is `p` (a half-diamond for the diagonal pieces).
static func piece_polygon(piece: String, p: Vector2) -> PackedVector2Array:
	var hx := TILE.x * 0.5
	var hy := TILE.y * 0.5
	var top := p + Vector2(0, -hy)
	var right := p + Vector2(hx, 0)
	var bottom := p + Vector2(0, hy)
	var left := p + Vector2(-hx, 0)
	match piece:
		"diag_s":
			return PackedVector2Array([top, right, left])
		"diag_n":
			return PackedVector2Array([right, bottom, left])
		"diag_e":
			return PackedVector2Array([top, bottom, left])
		"diag_w":
			return PackedVector2Array([top, right, bottom])
	return PackedVector2Array([top, right, bottom, left])


## True if the screen point `p` (island-local) is on land, counting the cut-away half of a
## diagonal cell as open sky. The one rule movement, spawning and fishing all follow.
func land_at(p: Vector2) -> bool:
	var c := pos_to_cell(p)
	if not is_land(c):
		return false
	var cut: Vector2 = diag_cut(c)
	return cut == Vector2.ZERO or (p - cell_to_pos(c)).dot(cut) <= 0.001


## Walkable at this exact point (on land, on the land half of a diagonal, not an obstacle).
func walkable_at(p: Vector2) -> bool:
	var c := pos_to_cell(p)
	return (land_at(p) or pier_platform.has(c)) and not blocked.has(c)


## Where things stand in a cell: its centre, or for a diagonal the middle of its land half,
## so weeds, creatures and path waypoints never sit over the cut-away sky.
func anchor(c: Vector2i) -> Vector2:
	var cut := diag_cut(c)
	var p := cell_to_pos(c)
	if cut == Vector2.ZERO:
		return p
	var reach := TILE.y * 0.25 if cut.y != 0.0 else TILE.x * 0.25
	return p - cut * reach


## Builds `front_edges` from the union of every cell's true shape (so diagonals, steps and
## straight cliffs all join up with no gaps). Cells are merged breadth-first so each one touches
## what is already merged.
func _compute_outline() -> void:
	front_edges.clear()
	if land_cells.is_empty():
		return
	var first: Vector2i = land_cells[0]
	var seen := {first: true}
	var queue: Array[Vector2i] = [first]
	var acc := cell_polygon(first)
	var qi := 0
	while qi < queue.size():
		var c := queue[qi]
		qi += 1
		if c != first:
			acc = _merge_outer(acc, cell_polygon(c))
		for d in DIRS4:
			var n: Vector2i = c + d
			if not seen.has(n) and is_land(n):
				seen[n] = true
				queue.append(n)
	var orient := 1.0 if _signed_area(acc) > 0.0 else -1.0
	for i in acc.size():
		var a := acc[i]
		var b := acc[(i + 1) % acc.size()]
		var d := b - a
		if d.length() < 0.5:
			continue
		var nrm := Vector2(d.y, -d.x).normalized() * orient
		if nrm.y > -0.01:  # facing down or edge-on; edges that face up are never seen
			front_edges.append({"a": a, "b": b, "n": nrm})


static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


## Union of two polygons, keeping the biggest piece (holes come back as separate polygons).
static func _merge_outer(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var best := a
	var best_area := 0.0
	for poly in Geometry2D.merge_polygons(a, b):
		var area := absf(_signed_area(poly))
		if area > best_area:
			best_area = area
			best = poly
	return best


# ----------------------------------------------------------------- pathfinding

func _build_nav() -> void:
	_nav = AStarGrid2D.new()
	_nav.region = Rect2i(0, 0, G, G)
	_nav.cell_size = Vector2.ONE
	_nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_nav.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_nav.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_nav.update()
	for y in G:
		for x in G:
			_nav.set_point_solid(Vector2i(x, y), not is_walkable(Vector2i(x, y)))
	for c in ground:
		if is_floor(c):
			_nav.set_point_weight_scale(c, Content.ground_walk_cost(ground_id(c)))
	_walkable_dirty = true


## True if a straight walk from a to b stays on walkable cells, with a small margin on each side
## (so cutting a corner between two land cells never squeezes a walker out over the sky).
func segment_clear(a: Vector2, b: Vector2) -> bool:
	var n := maxi(1, ceili(a.distance_to(b) / 6.0))
	for i in range(n + 1):
		var p := a.lerp(b, float(i) / n)
		for off in WALK_MARGIN:
			if not walkable_at(p + off):
				return false
	return true


## How many waypoints ahead the path smoothing tries to jump to (more cells now, so it must not try all of them).
const SMOOTH_LOOKAHEAD := 14

## Waypoints (excluding the start) for walking from `from` to `to`, around cliffs and
## obstacles. Empty if `to` cannot be reached. The last point is `to` itself when its
## cell is walkable, otherwise the centre of the nearest walkable cell.
func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var fc := nearest_walkable(pos_to_cell(from))
	var tcell := pos_to_cell(to)
	var tc := nearest_walkable(tcell)
	if fc == NO_CELL or tc == NO_CELL:
		return PackedVector2Array()
	var ids := _nav.get_id_path(fc, tc)
	if ids.is_empty():
		return PackedVector2Array()
	var pts := PackedVector2Array([from])
	for i in range(1, ids.size()):
		pts.append(anchor(ids[i]))
	var end := to if tcell == tc else anchor(tc)
	if ids.size() == 1:
		pts.append(end)
	else:
		pts[pts.size() - 1] = end
	# Pull the path straight wherever the way is clear.
	var out := PackedVector2Array()
	var i := 0
	while i < pts.size() - 1:
		var j := mini(pts.size() - 1, i + SMOOTH_LOOKAHEAD)
		while j > i + 1 and not segment_clear(pts[i], pts[j]):
			j -= 1
		out.append(pts[j])
		i = j
	return out


func is_reachable(from: Vector2i, to: Vector2i) -> bool:
	var f := nearest_walkable(from)
	var t := nearest_walkable(to)
	if f == NO_CELL or t == NO_CELL:
		return false
	return not _nav.get_id_path(f, t).is_empty()


# ----------------------------------------------------------------- structures

## Positions the door, counter, serving spot, waiting spots and delivery point for a stage's layout
## ({"door": [dx, dy], ...}, offsets from the plot origin; see Home.layout and Tuning.HOME_LAYOUT_DEFAULT).
## Every position of every stage must lie in the reserved footprint / strip.
func set_layout(layout: Dictionary) -> void:
	if home_cell == NO_CELL:
		return
	door_cell = IslandPlots.layout_cell(home_cell, layout["door"])
	entrance = IslandPlots.layout_cell(home_cell, layout["delivery"])
	# Working tiles move with the stage, so their tags are rewritten.
	for t in [Occupancy.Tag.DOOR, Occupancy.Tag.DELIVERY]:  # (serving and waiting tiles belong to the market stall now)
		occ.clear_tag(t)
	occ.add_tag(door_cell, Occupancy.Tag.DOOR)
	occ.add_tag(entrance, Occupancy.Tag.DELIVERY)


## Places the two plots (IslandPlots finds them on the mask; the island generator made sure they
## exist). The home building's footprint is reserved AND blocked (the obstacle layer); its entrance
## row, the dock's approach and platform are reserved but walkable; a one-cell ring of land around
## them is kept clear of obstacles. Deterministic from the mask. An island without valid plots (only
## possible from a hand-made mask) just has none, with a warning.
func _place_structures() -> void:
	structure_cells.clear()
	keep_clear.clear()
	entrance_strip.clear()
	pier_approach.clear()
	pier_platform.clear()
	home_cell = NO_CELL
	entrance = NO_CELL
	door_cell = NO_CELL
	pier_cell = NO_CELL
	var found := IslandPlots.find_both(mask)
	if found.is_empty():
		push_warning("IslandMap: this island has no valid home plot / dock.")
		return
	home_cell = found["home"]
	pier_cell = found["pier"]
	for c in IslandPlots.home_cells(home_cell):
		occ.add_ground(c, Occupancy.F_FOOTPRINT | Occupancy.F_PLOT)
		structure_cells[c] = true
		set_blocked(c, true)
	entrance_strip = IslandPlots.entrance_strip(home_cell)
	for c in entrance_strip:
		occ.add_ground(c, Occupancy.F_PLOT)
	set_layout(Tuning.HOME_LAYOUT_DEFAULT)
	pier_approach = IslandPlots.pier_approach(pier_cell)
	for c in pier_approach:
		occ.add_ground(c, Occupancy.F_PLOT)
		occ.add_tag(c, Occupancy.Tag.DOCK_APPROACH)
	for c in IslandPlots.pier_cells(pier_cell):
		pier_platform[c] = true
		occ.add_ground(c, Occupancy.F_DOCK)
	# The bus door (where passengers step on and off) is the dock end.
	occ.add_tag(pier_cell + Vector2i(0, IslandPlots.PIER_D), Occupancy.Tag.BUS_STOP)
	for c in occ.ground_cells(-1):
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var n: Vector2i = c + Vector2i(dx, dy)
				if is_land(n) and not occ.has_any_ground(n):
					keep_clear[n] = true


## The walkable land cells ringing the plots (where she naps beside the home, walks around it).
func ring_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in keep_clear:
		if is_walkable(c):
			out.append(c)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	return out


## True if an obstacle (rock, flower patch, later a pot) may go on `c`: free land, not in the
## plots' clear ring, and not so that it would cut the walkable island in two.
func can_block(c: Vector2i) -> bool:
	if not is_walkable(c) or occ.is_excluded(c) or occ.is_occupied(c) or keep_clear.has(c) or is_diagonal(c):
		return false
	set_blocked(c, true)
	var ok := _walkable_connected()
	set_blocked(c, false)
	return ok


## THE placement rule for everything that goes on the island (weeds, decor, lanterns, worksite objects).
## `def` is an Occupancy.def(); `tile` is the footprint origin (smallest x and y); `orientation` 0 or 1.
## Returns {"ok": bool, "reason": String, "cells": footprint, "stand": chosen stand tile or NO_CELL}.
## Reasons: "orientation", "sky", "diagonal_cliff", "building", "dock", "reserved_plot", "interaction_tag:<name>",
## "occupied:<type>", "claimed", "blocked", "no_stand_tile", "splits_island".
## A tile is valid only if every footprint tile is land, off the dock, building and reserved plots,
## without an interaction tag, free of occupants (weeds excepted when `displaces_weeds`), and not claimed by
## a character. If `stand` offsets are given, at least one stand tile must be free, walkable and legal.
## If `blocks` is true the placement must also keep the island connected (flood fill).
func can_place(def: Dictionary, tile: Vector2i, orientation := 0) -> Dictionary:
	var cells := Occupancy.footprint_cells(def, tile, orientation)
	if not (def.get("orientations", [0]) as Array).has(orientation):
		return _no("orientation", cells)
	for c in cells:
		var why := _tile_problem(c, def)
		if why != "":
			return _no(why, cells)
	var rule := _placement_problem(cells, def)
	if rule != "":
		return _no(rule, cells)
	var stand := NO_CELL
	var stands := Occupancy.stand_cells(def, tile, orientation)
	if not stands.is_empty():
		for s in stands:
			if not cells.has(s) and is_walkable(s) and _tile_problem(s, def) == "":
				stand = s
				break
		if stand == NO_CELL:
			return _no("no_stand_tile", cells)
	if def.get("blocks", true) and def.get("occ", Occupancy.Occ.OTHER) != Occupancy.Occ.WEED:
		var solid := Occupancy.solid_cells(def, tile, orientation)
		for c in solid:
			set_blocked(c, true)
		var ok := _walkable_connected()
		for c in solid:
			set_blocked(c, false)
		if not ok:
			return _no("splits_island", cells)
	return {"ok": true, "reason": "", "cells": cells, "stand": stand}


## can_place plus the rules of PLACEMENT MODE (ghost, edit mode):
##  - every ACCESS tile of the object is land, free, walkable and not part of its footprint;
##  - CONNECTIVITY: with the footprint blocked, a flood fill from the home entrance must still reach every must-reach target it could
##    reach before (the stand tile of every work object, every fishing spot, the dock approach, the bus stop, the delivery point and
##    the serving and waiting tiles of any building), and the object's own access tiles. Leisure and activity spots are soft and
##    never block a placement;
##  - characters standing in the footprint are allowed (they step aside afterwards), but each needs a free walkable tile next to it
##    (`people_cells`: the cells of everyone standing there).
## Returns the can_place answer; `reason` may also be access_blocked, blocks_path:<what> or no_room_to_step.
func can_place_plus(def: Dictionary, tile: Vector2i, orientation := 0, people_cells: Array = []) -> Dictionary:
	var r := can_place(def, tile, orientation)
	if not r["ok"]:
		return r
	var cells: Array[Vector2i] = r["cells"]
	var access := Occupancy.access_cells(def, tile, orientation)
	for a in access:
		var c: Vector2i = a["cell"]
		if (cells.has(c) and Occupancy.solid_cells(def, tile, orientation).has(c)) or not is_walkable(c) or _tile_problem(c, def) != "":
			return _no("access_blocked", cells)
	if entrance != NO_CELL and def.get("blocks", true):
		var solid_cells := Occupancy.solid_cells(def, tile, orientation)
		var before := _reach(entrance, [])
		var after := _reach(entrance, solid_cells)
		for t in _must_reach():
			var tc: Vector2i = t["cell"]
			if before.has(tc) and not after.has(tc) and not solid_cells.has(tc):
				return _no("blocks_path:" + str(t["name"]), cells)
		for a in access:
			if not after.has(a["cell"]):
				return _no("blocks_path:its own entrance", cells)
	for pc in people_cells:
		if not cells.has(pc):
			continue
		var found := false
		for dx in range(-2, 3):
			for dy in range(-2, 3):
				var n: Vector2i = pc + Vector2i(dx, dy)
				if not cells.has(n) and is_walkable(n):
					found = true
		if not found:
			return _no("no_room_to_step", cells)
	return r


## Everything that must stay reachable from the home entrance: [{cell, name}].
func _must_reach() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var kinds := [[Occupancy.Tag.STAND, "a work spot"], [Occupancy.Tag.FISHING_SPOT, "a fishing spot"], [Occupancy.Tag.DOCK_APPROACH, "the dock"],
		[Occupancy.Tag.BUS_STOP, "the bus stop"], [Occupancy.Tag.DELIVERY, "the delivery point"], [Occupancy.Tag.SERVING, "the market stall"],
		[Occupancy.Tag.WAITING, "the market stall"]]
	for k in kinds:
		for c in occ.cells_with_tag(int(k[0])):
			out.append({"cell": c, "name": k[1]})
	return out


## Walkable cells reachable from `start` (4-neighbour flood fill) when `extra_blocked` cells are treated as blocked.
func _reach(start: Vector2i, extra_blocked: Array) -> Dictionary:
	var seen := {}
	if not is_walkable(start) or extra_blocked.has(start):
		return seen
	seen[start] = true
	var stack: Array[Vector2i] = [start]
	while not stack.is_empty():
		var c: Vector2i = stack.pop_back()
		for d in DIRS4:
			var n: Vector2i = c + d
			if not seen.has(n) and is_walkable(n) and not extra_blocked.has(n):
				seen[n] = true
				stack.append(n)
	return seen


func _no(reason: String, cells: Array[Vector2i]) -> Dictionary:
	return {"ok": false, "reason": reason, "cells": cells, "stand": NO_CELL}


## Why `c` is not allowed for `def` ("" if it is).
func _tile_problem(c: Vector2i, def: Dictionary) -> String:
	if occ.has_ground(c, Occupancy.F_DOCK) or pier_platform.has(c):
		return "dock"
	if not is_land(c):
		return "sky"
	if occ.has_ground(c, Occupancy.F_FOOTPRINT):
		return "building"
	if occ.has_ground(c, Occupancy.F_PLOT):
		return "reserved_plot"
	if occ.has_any_tag(c):
		return "interaction_tag:" + ", ".join(occ.tag_names(c))
	if is_diagonal(c):
		return "diagonal_cliff"
	if occ.is_occupied(c):
		var t := occ.occupant_type(c)
		if not (t == Occupancy.Occ.WEED and def.get("displaces_weeds", true)):
			return "occupied:" + Occupancy.OCC_NAMES[t]
	if occ.claimed_by(c) != null:
		return "claimed"
	if blocked.has(c):
		return "blocked"
	if def.get("occ", -1) == Occupancy.Occ.WEED and ground_blocks_weeds(c):
		return "paved"
	return ""


## True if every walkable cell can reach every other.
func _walkable_connected() -> bool:
	var cells := walkable_cells()
	if cells.size() < 2:
		return true
	var seen := {cells[0]: true}
	var land_seen := 1  # the dock platform is walkable too but is not counted
	var stack: Array[Vector2i] = [cells[0]]
	while not stack.is_empty():
		var c: Vector2i = stack.pop_back()
		for d in DIRS4:
			var n: Vector2i = c + d
			if not seen.has(n) and is_walkable(n):
				seen[n] = true
				if is_land(n):
					land_seen += 1
				stack.append(n)
	return land_seen == cells.size()


func nearest_land(c: Vector2i) -> Vector2i:
	var best := NO_CELL
	var best_d := INF
	for l in land_cells:
		var d := Vector2(l - c).length_squared()
		if d < best_d:
			best_d = d
			best = l
	return best


# ---------------------------------------------------------------- fishing spots

## The fisher sits this far to the side of the cell centre, facing the cliff.
const SPOT_SIDE := 30.0 * Tuning.TILE_SIZE / 32.0  # tuned at 32 px tiles; stays a fixed fraction of a tile


## Cliff-edge land cells with open sky on the side she faces, where the whole fishing line
## (rod tip down to the hook) hangs over empty cells.
func _find_fish_spots(seed_value: int) -> void:
	fish_spots.clear()
	var cands: Array[Dictionary] = []
	var from := nearest_walkable(Vector2i(roundi(centroid_cell.x), roundi(centroid_cell.y)))
	for c in land_cells:
		if occ.is_excluded(c) or blocked.has(c) or _near_pier(c, Tuning.GRID >> 3):
			continue
		var cut := diag_cut(c)
		for f in [1.0, -1.0]:
			var offset: Vector2
			if cut == Vector2.ZERO:
				# Facing right = the south-east side must be sky; facing left = the south-west side.
				var open_side := c + (Vector2i(1, 0) if f > 0.0 else Vector2i(0, 1))
				if is_land(open_side):
					continue
				offset = Vector2(f * SPOT_SIDE, 0)
			elif cut.x != 0.0:
				# A vertical diagonal cliff: sit just inside the edge, facing out over it.
				if f != signf(cut.x):
					continue
				offset = -cut * (DIAG_INSET + Tuning.FISH_BODY_INSET)
			else:
				# A flat diagonal cliff: sit on the land half near the cut, to one side.
				offset = Vector2(f * 16.0 * Tuning.TILE_SCALE, -cut.y * DIAG_INSET * 0.8)
			var pos := cell_to_pos(c) + offset
			if pos_to_cell(pos) != c or (cut != Vector2.ZERO and not walkable_at(pos)):
				continue
			var clear := land_at(pos + Vector2(f * 4.0, 0)) and land_at(pos - Vector2(f * 4.0, 0))  # the body stays on land
			for d in [-16.0, 0.0, 16.0, 32.0, 48.0]:
				if solid_at(pos + Vector2(f * Tuning.ROD_TIP.x, d)):
					clear = false
					break
			if clear and (from == NO_CELL or is_reachable(from, c)):
				cands.append({"cell": c, "facing": f, "offset": offset, "pos": pos})
	# Seeded shuffle, then pick spots that are spread out around the coast.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 17
	for i in range(cands.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := cands[i]
		cands[i] = cands[j]
		cands[j] = tmp
	for gap in range(Tuning.FISH_SPOT_MIN_GAP, 0, -1):
		for cand in cands:
			if fish_spots.size() >= Tuning.FISH_SPOT_COUNT:
				break
			var far := true
			for s in fish_spots:
				var d: Vector2i = (s["cell"] - cand["cell"]).abs()
				if maxi(d.x, d.y) < gap:
					far = false
					break
			if far and not fish_spots.has(cand):
				fish_spots.append(cand)
		if fish_spots.size() >= 2:
			break
	# EVERY cliff tile that qualifies is a fishing spot for good (whether or not anyone uses it); the few
	# spread-out ones picked above are also where edge activities (cloud watching, stargazing) happen.
	fishing_spots.clear()
	fish_candidates.clear()
	for cand in cands:
		fish_candidates.append(cand["cell"])
		var spot: Dictionary = cand.duplicate()
		spot["kind"] = "cliff"
		fishing_spots.append(spot)
		occ.add_tag(cand["cell"], Occupancy.Tag.FISHING_SPOT)
	for s in fish_spots:
		occ.add_tag(s["cell"], Occupancy.Tag.ACTIVITY)
	# The dock: every platform tile on an open side (not the approach side) except the bus door.
	for c in pier_platform:
		if c == pier_cell + Vector2i(0, IslandPlots.PIER_D):
			continue
		if not pier_platform.has(c + Vector2i(1, 0)) or not pier_platform.has(c + Vector2i(-1, 0)) or not pier_platform.has(c + Vector2i(0, 1)):
			occ.add_tag(c, Occupancy.Tag.FISHING_SPOT)
			# Faces the open side: south-east (+x) if that is open, else south-west (-x), else out over the end.
			var face := -1.0 if pier_platform.has(c + Vector2i(1, 0)) and not pier_platform.has(c + Vector2i(-1, 0)) else 1.0
			fishing_spots.append({"cell": c, "facing": face, "offset": anchor(c) - cell_to_pos(c), "pos": anchor(c), "kind": "dock"})


func is_fish_pos(p: Vector2) -> bool:
	for s in fish_spots:
		if (s["pos"] as Vector2).distance_to(p) < 3.0:
			return true
	return false


# ------------------------------------------------------------------------ hull

## The visible/clickable outline: convex hull of every land cell, its headroom, the cliff
## band and rock, and the rod, line and cloud at each fishing spot.
func _compute_hull() -> void:
	var hx := TILE.x * 0.5
	var hy := TILE.y * 0.5
	var band := Vector2(0, Tuning.THICKNESS)
	var front_y := -INF
	var pts := PackedVector2Array()
	for c in land_cells:
		var p := cell_to_pos(c)
		pts.append(p + Vector2(0, -hy - Tuning.OBJECT_PAD))
		pts.append(p + Vector2(-hx, -Tuning.OBJECT_PAD * 0.5))
		pts.append(p + Vector2(hx, -Tuning.OBJECT_PAD * 0.5))
		pts.append(p + Vector2(-hx, 0) + band)
		pts.append(p + Vector2(hx, 0) + band)
		pts.append(p + Vector2(0, hy) + band)
		front_y = maxf(front_y, p.y + hy)
	if home_cell != NO_CELL:
		# The building: where its art actually is (see Home.art_rect), relative to the middle of its footprint.
		var hc := corner(IslandPlots.home_centre(home_cell).x, IslandPlots.home_centre(home_cell).y)
		var ar := Home.art_rect()
		pts.append(hc + ar.position)
		pts.append(hc + Vector2(ar.end.x, ar.position.y))
		pts.append(hc + Vector2(ar.position.x, ar.end.y))
		pts.append(hc + ar.end)
	for c in pier_platform:
		# The platform, its plank edge, and the posts and railing above it.
		var p := cell_to_pos(c)
		pts.append(p + Vector2(0, -hy - Tuning.PIER_HEADROOM))
		pts.append(p + Vector2(-hx, -Tuning.PIER_HEADROOM))
		pts.append(p + Vector2(hx, -Tuning.PIER_HEADROOM))
		pts.append(p + Vector2(-hx, 0) + Vector2(0, Tuning.PIER_THICKNESS))
		pts.append(p + Vector2(hx, 0) + Vector2(0, Tuning.PIER_THICKNESS))
		pts.append(p + Vector2(0, hy + Tuning.PIER_THICKNESS))
	underside_apex = Vector2(centroid_pos.x,
		front_y + Tuning.THICKNESS + Tuning.UNDERSIDE_DEPTH)
	pts.append(underside_apex)
	for s in fish_spots:
		var pos: Vector2 = s["pos"]
		var f: float = s["facing"]
		var out := f * (Tuning.ROD_TIP.x + Tuning.MASK_SIDE_PAD)
		pts.append(pos + Vector2(out, Tuning.ROD_TIP.y - 30.0))
		pts.append(pos + Vector2(out, Tuning.MASK_LINE_DEPTH))
		pts.append(pos + Vector2(f * Tuning.ROD_TIP.x * 0.3, Tuning.MASK_LINE_DEPTH))
	hull = Geometry2D.convex_hull(pts)
	if hull.size() > 1 and hull[0] == hull[hull.size() - 1]:
		hull.remove_at(hull.size() - 1)
	var r := Rect2(hull[0], Vector2.ZERO)
	for p in hull:
		r = r.expand(p)
	bounds = r
	_base_pts = pts
	_apply_visit_hull()


## Cloud centre under a fishing spot (where the line ends).
static func cloud_pos(spot: Dictionary) -> Vector2:
	return (spot["pos"] as Vector2) + Vector2(float(spot["facing"]) * (Tuning.ROD_TIP.x + 4.0), 50.0)


## True if the point is over land or the dock platform (something the fishing line cannot hang through).
func solid_at(p: Vector2) -> bool:
	return land_at(p) or pier_platform.has(pos_to_cell(p))


## True if cell `c` is within `r` cells of the dock's approach or platform.
func _near_pier(c: Vector2i, r: int) -> bool:
	if pier_cell == NO_CELL:
		return false
	for a in pier_approach:
		if maxi(absi(a.x - c.x), absi(a.y - c.y)) <= r:
			return true
	for p in pier_platform:
		if maxi(absi(p.x - c.x), absi(p.y - c.y)) <= r:
			return true
	return false


## Widens (or restores) the clickable/visible outline for the visiting bus. `bounds` stays as it is.
func set_visit_points(pts: PackedVector2Array) -> void:
	visit_points = pts
	_apply_visit_hull()


func _apply_visit_hull() -> void:
	if _base_pts.is_empty():
		return
	var all := _base_pts
	if not visit_points.is_empty():
		all = _base_pts + visit_points
	var h := Geometry2D.convex_hull(all)
	if h.size() > 1 and h[0] == h[h.size() - 1]:
		h.remove_at(h.size() - 1)
	hull = h
