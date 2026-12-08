class_name IslandPlots
extends RefCounted
## The two plots every island must have, and the rules that make them valid.
##
##   HOME PLOT  A flat block of land on the back (north-east) rim of the island for the home
##              building: HOME_PLOT_W x HOME_PLOT_D cells for the building at its largest stage, plus the
##              entrance strip: a row along the +y (south-west) face for the shop window and its queue and a
##              column along the +x (south-east) face for the door (an L, 5x5 cells in all). The cells
##              directly behind the building (the -y side) are open sky, so the building stands
##              flush on the rim.
##   DOCK       Called "pier" in code (the HUD already has a "dock"). Its approach is a straight
##              stretch of south-west cliff (a row of land with open sky on its +y side); the
##              platform of PIER_W x PIER_D cells is built over that sky.
##
## Neither plot may touch a diagonal (45-degree) edge piece, and the island must stay one walkable
## piece with the home building in place. A mask that cannot satisfy this is adjusted
## deterministically (see ensure); nothing here uses random numbers, so the same mask always gives
## the same plots. Everything works on a bare mask, so it can run before an IslandMap exists.

const G := Tuning.GRID
const NONE := Vector2i(-1, -1)
const HOME_W := Tuning.HOME_PLOT_W
const HOME_D := Tuning.HOME_PLOT_D
const HOME_ROWS := Tuning.HOME_PLOT_D + Tuning.HOME_ENTRANCE_ROWS
const HOME_COLS := Tuning.HOME_PLOT_W + Tuning.HOME_ENTRANCE_COLS
const PIER_W := Tuning.PIER_W
const PIER_D := Tuning.PIER_D
const PIER_HALF := Tuning.PIER_W >> 1  # the platform is centred on the approach cell


# ------------------------------------------------------------------ cell lists

## The building's footprint cells (plot origin `p` = its smallest x and y).
static func home_cells(p: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in HOME_D:
		for dx in HOME_W:
			out.append(p + Vector2i(dx, dy))
	return out


## The walkable L around the building's front: the row(s) along the south-west (+y) face (shop window
## and queue) and the column(s) along the south-east (+x) face (door and delivery point), corner included.
static func entrance_strip(p: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in range(HOME_D, HOME_ROWS):
		for dx in HOME_COLS:
			out.append(p + Vector2i(dx, dy))
	for dx in range(HOME_W, HOME_COLS):
		for dy in HOME_D:
			out.append(p + Vector2i(dx, dy))
	return out


## The cell in front of the door (the delivery point) in the default layout; stages may move it (Home.layout).
static func entrance_cell(p: Vector2i) -> Vector2i:
	return layout_cell(p, Tuning.HOME_LAYOUT_DEFAULT["delivery"])


## A layout offset ([dx, dy] from the plot's origin corner) as a cell.
static func layout_cell(p: Vector2i, offset: Array) -> Vector2i:
	return p + Vector2i(int(offset[0]), int(offset[1]))


## Centre of the building footprint in cell units (for IslandMap.corner).
static func home_centre(p: Vector2i) -> Vector2:
	return Vector2(p) + Vector2(HOME_W - 1, HOME_D - 1) * 0.5


## The land cells the platform is attached to; `e` is the middle one.
static func pier_approach(e: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dx in range(-PIER_HALF, PIER_HALF + 1):
		out.append(e + Vector2i(dx, 0))
	return out


## The platform's cells (open sky in the mask: they are not land).
static func pier_cells(e: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in range(1, PIER_D + 1):
		for dx in range(-PIER_HALF, PIER_HALF + 1):
			out.append(e + Vector2i(dx, dy))
	return out


# ------------------------------------------------------------------ validation

## True if the home plot with origin `p` is valid on this mask.
static func home_ok(mask: PackedByteArray, diag: Dictionary, p: Vector2i) -> bool:
	for dy in HOME_ROWS:
		for dx in HOME_COLS:
			var c := p + Vector2i(dx, dy)
			if not IslandShape.at(mask, c) or diag.has(c):
				return false
	for dx in HOME_W:
		if IslandShape.at(mask, p + Vector2i(dx, -1)):
			return false  # land behind the building: it would not be on the rim
	var solid := {}
	for c in home_cells(p):
		solid[c] = true
	return _connected(mask, solid)


## True if the dock whose middle approach cell is `e` is valid. `home` is the home plot origin
## (NONE to skip the distance rule).
static func pier_ok(mask: PackedByteArray, diag: Dictionary, e: Vector2i, home: Vector2i) -> bool:
	for a in pier_approach(e):
		if not IslandShape.at(mask, a) or diag.has(a):
			return false
	for dy in range(1, PIER_D + 1):
		for dx in range(-PIER_HALF - 1, PIER_HALF + 2):
			var c := e + Vector2i(dx, dy)
			if absi(dx) <= PIER_HALF and not IslandShape.in_grid(c):
				return false  # the platform itself must be inside the grid
			if IslandShape.at(mask, c):
				return false  # sky under and one cell beside the platform: it sticks out clearly
	return home == NONE or plot_distance(home, e) >= Tuning.PLOT_GAP


## Chebyshev gap in cells between the home plot (building + entrance) and the dock
## (approach + platform).
static func plot_distance(home: Vector2i, e: Vector2i) -> int:
	var ax0 := home.x
	var ax1 := home.x + HOME_COLS - 1
	var ay0 := home.y
	var ay1 := home.y + HOME_ROWS - 1
	var bx0 := e.x - PIER_HALF - 1
	var bx1 := e.x + PIER_HALF + 1
	var by0 := e.y
	var by1 := e.y + PIER_D
	var dx := maxi(0, maxi(ax0 - bx1, bx0 - ax1))
	var dy := maxi(0, maxi(ay0 - by1, by0 - ay1))
	return maxi(dx, dy)


## True if all land except the `solid` cells is one 4-connected piece.
static func _connected(mask: PackedByteArray, solid: Dictionary) -> bool:
	var total := 0
	var start := NONE
	for i in G * G:
		if mask[i] == 1:
			var c := Vector2i(i % G, floori(float(i) / float(G)))
			if not solid.has(c):
				total += 1
				if start == NONE:
					start = c
	if total == 0:
		return false
	var seen := {start: true}
	var stack: Array[Vector2i] = [start]
	while not stack.is_empty():
		var c: Vector2i = stack.pop_back()
		for d in IslandMap.DIRS4:
			var n: Vector2i = c + d
			if not seen.has(n) and IslandShape.at(mask, n) and not solid.has(n):
				seen[n] = true
				stack.append(n)
	return seen.size() == total


# ------------------------------------------------------------------ searching

## The best valid home plot origin, or NONE. Topmost first, then closest to the island's middle.
static func find_home(mask: PackedByteArray, diag: Dictionary) -> Vector2i:
	var mid := IslandShape.centroid(mask)
	var best := NONE
	var best_score := INF
	for py in range(1, G - HOME_ROWS + 1):
		for px in range(0, G - HOME_COLS + 1):
			var p := Vector2i(px, py)
			if not home_ok(mask, diag, p):
				continue
			var score := float(px + py) * 10.0 + absf((px - py) - (mid.x - mid.y))
			if score < best_score:
				best_score = score
				best = p
	return best


## The best valid dock (its middle approach cell), or NONE. Nearest the bottom-left corner.
static func find_pier(mask: PackedByteArray, diag: Dictionary, home: Vector2i) -> Vector2i:
	var best := NONE
	var best_score := INF
	for ey in range(1, G - PIER_D):
		for ex in range(PIER_HALF, G - PIER_HALF):
			var e := Vector2i(ex, ey)
			if not pier_ok(mask, diag, e, home):
				continue
			var score := _pier_score(e)
			if score < best_score:
				best_score = score
				best = e
	return best


static func _pier_score(e: Vector2i) -> float:
	return 0.5 * e.x - 1.5 * e.y  # far left and far down on the screen


## {"mask", "home", "pier"} if both plots are valid on `mask` as it is, else {}.
static func find_both(mask: PackedByteArray) -> Dictionary:
	var diag := IslandMap.diagonal_set(mask)
	var home := find_home(mask, diag)
	if home == NONE:
		return {}
	var pier := find_pier(mask, diag, home)
	if pier == NONE:
		return {}
	return {"mask": mask, "home": home, "pier": pier}


# ------------------------------------------------------------------ guaranteeing

## Makes sure `mask` has both plots, changing as few cells as possible if it must. Returns
## {"mask", "home", "pier"}, or {} if this mask cannot be repaired (the caller then tries another
## shape). Deterministic.
static func ensure(mask: PackedByteArray) -> Dictionary:
	var r := find_both(mask)
	if not r.is_empty():
		return r
	var m := mask.duplicate()
	var diag := IslandMap.diagonal_set(m)
	var home := find_home(m, diag)
	if home == NONE:
		m = _stamp_home(m)
		if m.is_empty():
			return {}
		diag = IslandMap.diagonal_set(m)
		home = find_home(m, diag)
		if home == NONE:
			return {}
	if find_pier(m, diag, home) == NONE:
		m = _stamp_pier(m, home)
		if m.is_empty():
			return {}
	# Smooth off any spikes the stamping left, but only if both plots survive it.
	var t := IslandShape.largest_region(IslandShape.fill_holes(IslandShape.largest_region(IslandShape.tidy(m))))
	r = find_both(t)
	if r.is_empty():
		r = find_both(m)
	return r


## A copy of `mask` with a home plot stamped in where it costs the fewest changed cells.
## Empty if no placement works.
static func _stamp_home(mask: PackedByteArray) -> PackedByteArray:
	var best := PackedByteArray()
	var best_cost := INF
	var mid := IslandShape.centroid(mask)
	for py in range(1, G - HOME_ROWS + 1):
		for px in range(0, G - HOME_COLS + 1):
			var p := Vector2i(px, py)
			var m := mask.duplicate()
			for dy in HOME_ROWS:
				for dx in HOME_COLS:
					m[IslandShape.idx(p + Vector2i(dx, dy))] = 1
			for dx in HOME_W:
				m[IslandShape.idx(p + Vector2i(dx, -1))] = 0
			var cost := float(_changed(mask, m)) * 1000.0 + float(px + py) * 10.0 + absf((px - py) - (mid.x - mid.y))
			if cost >= best_cost:
				continue
			if IslandShape.count(IslandShape.largest_region(m)) != IslandShape.count(m):
				continue
			if not home_ok(m, IslandMap.diagonal_set(m), p):
				continue
			best_cost = cost
			best = m
	return best


## A copy of `mask` with the dock's approach row added and its platform area cleared, away from the
## home plot, where it costs the fewest changed cells. Empty if no placement works.
static func _stamp_pier(mask: PackedByteArray, home: Vector2i) -> PackedByteArray:
	var best := PackedByteArray()
	var best_cost := INF
	for ey in range(1, G - PIER_D):
		for ex in range(PIER_HALF, G - PIER_HALF):
			var e := Vector2i(ex, ey)
			if plot_distance(home, e) < Tuning.PLOT_GAP:
				continue
			var m := mask.duplicate()
			for a in pier_approach(e):
				m[IslandShape.idx(a)] = 1
			for dy in range(1, PIER_D + 1):
				for dx in range(-PIER_HALF - 1, PIER_HALF + 2):
					var c := e + Vector2i(dx, dy)
					if IslandShape.in_grid(c):
						m[IslandShape.idx(c)] = 0
			var cost := float(_changed(mask, m)) * 1000.0 + _pier_score(e)
			if cost >= best_cost:
				continue
			if IslandShape.count(IslandShape.largest_region(m)) != IslandShape.count(m):
				continue
			var diag := IslandMap.diagonal_set(m)
			if not home_ok(m, diag, home) or not pier_ok(m, diag, e, home):
				continue
			best_cost = cost
			best = m
	return best


static func _changed(a: PackedByteArray, b: PackedByteArray) -> int:
	var n := 0
	for i in G * G:
		if a[i] != b[i]:
			n += 1
	return n


## The island of last resort: a plain rounded block that satisfies every rule by construction
## (the generator checks it like any other and only uses it if every seeded attempt failed).
static func fallback_mask() -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(G * G)
	for y in range(6, 24):  # 20 x 18 cells of 16 px: the same size on screen as the old 10 x 9 block of 32 px tiles
		for x in range(6, 26):
			m[y * G + x] = 1
	return m
