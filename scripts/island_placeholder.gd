class_name IslandPlaceholder
extends RefCounted
## The built-in (code-drawn) look of the island tiles. It is what the game draws when
## art/sprites.json has no usable "tiles.atlas", and what tools/make_placeholders.gd renders into
## art/tiles/tiles_atlas.png. One function per tile piece, so the PNG and the fallback always match.

const TILE := Tuning.TILE
const BAND := Tuning.THICKNESS

const GRASS_A := Color(0.45, 0.66, 0.34)
const GRASS_B := Color(0.49, 0.70, 0.37)
const WALL_RIGHT := Color(0.38, 0.27, 0.18)
const WALL_LEFT := Color(0.47, 0.34, 0.22)
const ROCK_RIGHT := Color(0.33, 0.27, 0.25)
const ROCK_LEFT := Color(0.42, 0.35, 0.32)

## Which sides of a piece are open sky: se = towards +x cell, sw = +y, nw = -x, ne = -y.
const OPEN := {
	"interior": [], "inner_s": [], "inner_e": [], "inner_w": [], "inner_n": [],
	"edge_se": ["se"], "edge_sw": ["sw"], "edge_nw": ["nw"], "edge_ne": ["ne"],
	"corner_s": ["se", "sw"], "corner_e": ["se", "ne"], "corner_w": ["sw", "nw"], "corner_n": ["nw", "ne"],
	"strip_a": ["se", "nw"], "strip_b": ["sw", "ne"],
	"peninsula_se": ["sw", "nw", "ne"], "peninsula_sw": ["se", "nw", "ne"],
	"peninsula_nw": ["se", "sw", "ne"], "peninsula_ne": ["se", "sw", "nw"],
	"islet": ["se", "sw", "nw", "ne"],
}


## Stable 0..1 value per cell and slot, so the rock and strata look the same every launch.
static func hash01(c: Vector2i, k: int) -> float:
	return float(((c.x * 73856093) ^ (c.y * 19349663) ^ (k * 83492791)) & 0xffff) / 65535.0


## Draws tile `piece` with its diamond centred on `p`. `checker` picks the light/dark grass,
## `cell` seeds the stones on the cliff face.
static func draw_piece(ci: CanvasItem, piece: String, p: Vector2, checker: int, cell: Vector2i) -> void:
	var cut: Vector2 = IslandMap.DIAG_CUT.get(piece, Vector2.ZERO)
	if cut != Vector2.ZERO:
		_draw_diagonal(ci, piece, cut, p, checker, cell)
		return
	var hx := TILE.x * 0.5
	var hy := TILE.y * 0.5
	var band := Vector2(0, BAND)
	var top := p + Vector2(0, -hy)
	var right := p + Vector2(hx, 0)
	var bottom := p + Vector2(0, hy)
	var left := p + Vector2(-hx, 0)
	var open: Array = OPEN.get(piece, [])
	var se := open.has("se")
	var sw := open.has("sw")
	var nw := open.has("nw")
	var ne := open.has("ne")
	if se:
		ci.draw_colored_polygon(PackedVector2Array([right, bottom, bottom + band, right + band]), WALL_RIGHT)
		_strata(ci, right, bottom, cell, 1, WALL_RIGHT)
	if sw:
		ci.draw_colored_polygon(PackedVector2Array([bottom, left, left + band, bottom + band]), WALL_LEFT)
		_strata(ci, bottom, left, cell, 2, WALL_LEFT)
	var col := GRASS_A if checker % 2 == 0 else GRASS_B
	if piece != "interior":
		col = col.lightened(0.04)  # edge tiles read a little sunnier
	var pts := PackedVector2Array([top, right, bottom, left])
	ci.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	ci.draw_polyline(pts, Color(0, 0, 0, 0.07), 1.0)
	if se:
		ci.draw_polyline(PackedVector2Array([right, bottom]), Color(0.62, 0.82, 0.45), maxf(1.0, 3.0 * Tuning.TILE_SCALE))
	if sw:
		ci.draw_polyline(PackedVector2Array([bottom, left]), Color(0.62, 0.82, 0.45), maxf(1.0, 3.0 * Tuning.TILE_SCALE))
	if ne:
		ci.draw_polyline(PackedVector2Array([top, right]), Color(0.40, 0.58, 0.30), maxf(1.0, 2.0 * Tuning.TILE_SCALE))
	if nw:
		ci.draw_polyline(PackedVector2Array([left, top]), Color(0.40, 0.58, 0.30), maxf(1.0, 2.0 * Tuning.TILE_SCALE))
	if piece.begins_with("inner_"):  # a little shadow notch where the cliff turns
		ci.draw_circle(p + Vector2(0, hy * 0.55), 3.0 * Tuning.TILE_SCALE, Color(0, 0, 0, 0.10))


## A diagonal piece: the half-diamond of land, with the cliff face on a flat (south-facing) cut.
## A cut facing east or west is edge-on in this view, so it is only a lip.
static func _draw_diagonal(ci: CanvasItem, piece: String, cut: Vector2, p: Vector2, checker: int,
		cell: Vector2i) -> void:
	var hx := TILE.x * 0.5
	var band := Vector2(0, BAND)
	var left := p + Vector2(-hx, 0)
	var right := p + Vector2(hx, 0)
	if cut.y > 0.0:
		var wall := WALL_LEFT.lerp(WALL_RIGHT, 0.5)
		ci.draw_colored_polygon(PackedVector2Array([left, right, right + band, left + band]), wall)
		_strata(ci, left, right, cell, 3, wall)
	var col := (GRASS_A if checker % 2 == 0 else GRASS_B).lightened(0.04)
	var poly := IslandMap.piece_polygon(piece, p)
	ci.draw_colored_polygon(poly, col)
	var outline := poly.duplicate()
	outline.append(poly[0])
	ci.draw_polyline(outline, Color(0, 0, 0, 0.07), 1.0)
	# The lip along the cut: bright on the visible (front or side) cliffs, dark on a back edge.
	var a := poly[poly.size() - 1]
	var b := poly[0]
	var n := poly.size()
	for i in n:
		var pa := poly[i]
		var pb := poly[(i + 1) % n]
		if absf((pa - p).dot(cut)) < 0.5 and absf((pb - p).dot(cut)) < 0.5:
			a = pa
			b = pb
	if cut.y < 0.0:
		ci.draw_polyline(PackedVector2Array([a, b]), Color(0.40, 0.58, 0.30), maxf(1.0, 2.0 * Tuning.TILE_SCALE))
	else:
		ci.draw_polyline(PackedVector2Array([a, b]), Color(0.62, 0.82, 0.45), maxf(1.0, 3.0 * Tuning.TILE_SCALE))


## Horizontal strata lines and stones on a cliff face between top-edge points a and b.
static func _strata(ci: CanvasItem, a: Vector2, b: Vector2, cell: Vector2i, k: int, base: Color) -> void:
	var dark := base.darkened(0.25)
	for i in 2:
		var y := (i + 1) * BAND / 3.0
		ci.draw_line(a + Vector2(0, y), b + Vector2(0, y), dark, 1.0)
	var t := 0.25 + 0.5 * hash01(cell, k)
	var stone := a.lerp(b, t) + Vector2(0, BAND * (0.3 + 0.4 * hash01(cell, k + 5)))
	ci.draw_circle(stone, 2.2 * Tuning.TILE_SCALE, base.lightened(0.18))


## A small static cloud puff. `side` mirrors the shape (1 left, -1 right).
## Keep it inside Tuning.MASK_SIDE_PAD: on Windows anything outside the click-through
## shape is not drawn.
static func draw_cloud(ci: CanvasItem, c: Vector2, side: float) -> void:
	var puffs := [
		[Vector2(0, 0), 15.0], [Vector2(-13 * side, 5), 10.5],
		[Vector2(11 * side, 4.5), 11.0], [Vector2(1.5 * side, 8), 12.5]]
	for p in puffs:
		ci.draw_circle(c + p[0], p[1], Color(1, 1, 1, 0.50))
	for p in puffs:
		ci.draw_circle(c + p[0] + Vector2(0, -2), p[1] * 0.72, Color(1, 1, 1, 0.45))
