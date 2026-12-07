class_name IslandMap
extends RefCounted
## Everything derived from the land mask: which cells are land, which tiles are cliff
## edges (and which kind), the shared obstacle layer, grid pathfinding, the fishing spots,
## the structure site for the windmill, and the click-through/visible hull.
## Pure data and maths: no nodes, so it can be tested headless.
##
## All positions are island-local pixels (unscaled). A "walkable" cell is land and not blocked.

const G := Tuning.GRID
const TILE := Tuning.TILE
const NO_CELL := Vector2i(-1, -1)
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

const WALK_MARGIN: Array[Vector2] = [Vector2.ZERO, Vector2(10, 0) * Tuning.TILE_SCALE, Vector2(-10, 0) * Tuning.TILE_SCALE, Vector2(0, 5) * Tuning.TILE_SCALE, Vector2(0, -5) * Tuning.TILE_SCALE]

var mask := PackedByteArray()
var land_cells: Array[Vector2i] = []
var centroid_cell := Vector2.ZERO
## Cell -> edge piece name ("interior", "edge_se", "corner_s", "inner_n", ...). See piece_for().
var pieces := {}
## Obstacle layer: Vector2i -> true. Walking characters treat these (and sky) as solid, and
## nothing spawns on them. Rocks use it now; the windmill, pots and decorations later.
var blocked := {}
## Cells kept free of plants and spawns without blocking walking (fishing spots, the windmill ring).
var reserved := {}
## Centre cell of the windmill site (NO_CELL if the island has none): the 3x3 footprint around it
## is reserved and blocked, and `keep_clear` (the ring around it) never gets obstacles.
var site := NO_CELL
var structure_cells := {}
var keep_clear := {}
## [{cell, facing, offset, pos}] cliff-edge fishing spots; `pos` is where the cat sits.
var fish_spots: Array[Dictionary] = []
## Visible/clickable outline (convex hull, island-local) and the lowest point of the rock.
var hull := PackedVector2Array()
var bounds := Rect2()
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
	blocked.clear()
	reserved.clear()
	land_cells.clear()
	for y in G:
		for x in G:
			if mask[y * G + x] == 1:
				land_cells.append(Vector2i(x, y))
	centroid_cell = IslandShape.centroid(mask)
	centroid_pos = corner(centroid_cell.x, centroid_cell.y)
	_compute_pieces()
	_compute_outline()
	_build_nav()
	_place_structures()
	_find_fish_spots(seed_value)
	_compute_hull()


func is_land(c: Vector2i) -> bool:
	return IslandShape.at(mask, c)


func is_blocked(c: Vector2i) -> bool:
	return blocked.has(c)


func is_walkable(c: Vector2i) -> bool:
	return is_land(c) and not blocked.has(c)


func is_reserved(c: Vector2i) -> bool:
	return reserved.has(c)


## Marks a cell as an obstacle (or clears it). Keeps pathfinding in step.
func set_blocked(c: Vector2i, on: bool) -> void:
	if on:
		blocked[c] = true
	else:
		blocked.erase(c)
	if _nav != null and is_land(c):
		_nav.set_point_solid(c, on)
	_walkable_dirty = true


func clear_blocked() -> void:
	var cells := blocked.keys()
	for c in cells:
		if not structure_cells.has(c):  # the windmill stays; it is part of the island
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
	var se := not is_land(c + Vector2i(1, 0))
	var sw := not is_land(c + Vector2i(0, 1))
	var nw := not is_land(c + Vector2i(-1, 0))
	var ne := not is_land(c + Vector2i(0, -1))
	var open := int(se) + int(sw) + int(nw) + int(ne)
	match open:
		0:
			if not is_land(c + Vector2i(1, 1)):
				return "inner_s"
			if not is_land(c + Vector2i(1, -1)):
				return "inner_e"
			if not is_land(c + Vector2i(-1, 1)):
				return "inner_w"
			if not is_land(c + Vector2i(-1, -1)):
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
	return land_at(p) and not blocked.has(pos_to_cell(p))


## Where things stand in a cell: its centre, or for a diagonal the middle of its land half,
## so plants, creatures and path waypoints never sit over the cut-away sky.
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
	_walkable_dirty = true


## True if a straight walk from a to b stays on walkable cells, with a small margin on each side
## (so cutting a corner between two land cells never squeezes a walker out over the sky).
func segment_clear(a: Vector2, b: Vector2) -> bool:
	var n := maxi(1, ceili(a.distance_to(b) / 8.0))
	for i in range(n + 1):
		var p := a.lerp(b, float(i) / n)
		for off in WALK_MARGIN:
			if not walkable_at(p + off):
				return false
	return true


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
		var j := pts.size() - 1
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

## The windmill's 3x3 footprint is reserved and blocked (the obstacle layer), and the ring of
## land around it is kept clear of obstacles so she can always walk around it.
## Deterministic from the mask.
func _place_structures() -> void:
	site = IslandShape.find_site(mask)
	structure_cells.clear()
	keep_clear.clear()
	if site == NO_CELL:
		site = nearest_land(Vector2i(roundi(centroid_cell.x), roundi(centroid_cell.y)))
	if site == NO_CELL:
		return
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			var c := site + Vector2i(dx, dy)
			if maxi(absi(dx), absi(dy)) <= 1:
				reserved[c] = true
				if is_land(c):
					structure_cells[c] = true
					set_blocked(c, true)
			elif is_land(c):
				keep_clear[c] = true


## The land cells ringing the windmill footprint (where she naps, walks around it).
func ring_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in keep_clear:
		if is_walkable(c):
			out.append(c)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	return out


## True if an obstacle (rock, flower patch, later a pot) may go on `c`: free land, not in the
## windmill's clear ring, and not so that it would cut the walkable island in two.
func can_block(c: Vector2i) -> bool:
	if not is_walkable(c) or reserved.has(c) or keep_clear.has(c) or is_diagonal(c):
		return false
	set_blocked(c, true)
	var ok := _walkable_connected()
	set_blocked(c, false)
	return ok


## True if every walkable cell can reach every other.
func _walkable_connected() -> bool:
	var cells := walkable_cells()
	if cells.size() < 2:
		return true
	var seen := {cells[0]: true}
	var stack: Array[Vector2i] = [cells[0]]
	while not stack.is_empty():
		var c: Vector2i = stack.pop_back()
		for d in DIRS4:
			var n: Vector2i = c + d
			if not seen.has(n) and is_walkable(n):
				seen[n] = true
				stack.append(n)
	return seen.size() == cells.size()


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

## Cat sits this far to the side of the cell centre, facing the cliff.
const SPOT_SIDE := 30.0


## Cliff-edge land cells with open sky on the side she faces, where the whole fishing line
## (rod tip down to the hook) hangs over empty cells.
func _find_fish_spots(seed_value: int) -> void:
	fish_spots.clear()
	var cands: Array[Dictionary] = []
	var from := nearest_walkable(Vector2i(roundi(centroid_cell.x), roundi(centroid_cell.y)))
	for c in land_cells:
		if reserved.has(c) or blocked.has(c):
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
				offset = -cut * DIAG_INSET
			else:
				# A flat diagonal cliff: sit on the land half near the cut, to one side.
				offset = Vector2(f * 16.0 * Tuning.TILE_SCALE, -cut.y * DIAG_INSET * 0.8)
			var pos := cell_to_pos(c) + offset
			if pos_to_cell(pos) != c or (cut != Vector2.ZERO and not walkable_at(pos)):
				continue
			var clear := true
			for d in [-16.0, 0.0, 16.0, 32.0, 48.0]:
				if land_at(pos + Vector2(f * Tuning.CAT_ROD_TIP.x, d)):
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
	for s in fish_spots:
		reserved[s["cell"]] = true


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
	if site != NO_CELL:
		var sp := cell_to_pos(site)
		pts.append(sp + Vector2(-Tuning.WINDMILL_REACH, -Tuning.WINDMILL_HEIGHT))
		pts.append(sp + Vector2(Tuning.WINDMILL_REACH, -Tuning.WINDMILL_HEIGHT))
		pts.append(sp + Vector2(-Tuning.WINDMILL_REACH, -Tuning.WINDMILL_HEIGHT * 0.3))
		pts.append(sp + Vector2(Tuning.WINDMILL_REACH, -Tuning.WINDMILL_HEIGHT * 0.3))
	underside_apex = Vector2(centroid_pos.x,
		front_y + Tuning.THICKNESS + Tuning.UNDERSIDE_DEPTH)
	pts.append(underside_apex)
	for s in fish_spots:
		var pos: Vector2 = s["pos"]
		var f: float = s["facing"]
		var out := f * (Tuning.CAT_ROD_TIP.x + Tuning.MASK_SIDE_PAD)
		pts.append(pos + Vector2(out, Tuning.CAT_ROD_TIP.y - 30.0))
		pts.append(pos + Vector2(out, Tuning.MASK_LINE_DEPTH))
		pts.append(pos + Vector2(f * Tuning.CAT_ROD_TIP.x * 0.3, Tuning.MASK_LINE_DEPTH))
	hull = Geometry2D.convex_hull(pts)
	if hull.size() > 1 and hull[0] == hull[hull.size() - 1]:
		hull.remove_at(hull.size() - 1)
	var r := Rect2(hull[0], Vector2.ZERO)
	for p in hull:
		r = r.expand(p)
	bounds = r


## Cloud centre under a fishing spot (where the line ends).
static func cloud_pos(spot: Dictionary) -> Vector2:
	return (spot["pos"] as Vector2) + Vector2(float(spot["facing"]) * (Tuning.CAT_ROD_TIP.x + 4.0), 50.0)
