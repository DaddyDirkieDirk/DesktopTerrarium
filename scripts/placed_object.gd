class_name PlacedObject
extends Sprite2D
## Something the player placed (a decoration now; buildings and work objects use the same thing): ONE static sprite taken from a shared
## atlas, y-sorted with everything else. No logic, no process: it costs nothing while idle. All the facts are in the placeable's data entry
## (content/placeables/placeables.json); this node only remembers which entry, where and which way.

var def_id := ""
var tile := Vector2i.ZERO  # the footprint's origin (smallest x and y)
var orientation := 0
var cells: Array[Vector2i] = []

static var _atlases := {}  # atlas path -> Texture2D (loaded once, shared by every object and the ghost)


static func atlas_texture(art: Dictionary) -> Texture2D:
	var path := "res://art/" + str(art.get("atlas", ""))
	if not _atlases.has(path):
		_atlases[path] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _atlases[path]


## Where the sprite's anchor sits: the middle of the footprint (feet), also its y-sort line.
static func world_pos(map: IslandMap, footprint_cells: Array[Vector2i]) -> Vector2:
	var sum := Vector2.ZERO
	for c in footprint_cells:
		sum += map.anchor(c)
	return sum / float(maxi(1, footprint_cells.size()))


func setup(map: IslandMap, id: String, at: Vector2i, o: int, footprint_cells: Array[Vector2i]) -> void:
	def_id = id
	tile = at
	orientation = o
	cells = footprint_cells
	var e: Dictionary = Content.placeables.get(id, {})
	var art: Dictionary = e.get("art", {})
	texture = atlas_texture(art)
	var r: Array = art.get("rect", [0, 0, 16, 16])
	region_enabled = true
	region_rect = Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
	centered = false
	var an: Array = e.get("anchor", [r[2] / 2, r[3]])
	offset = -Vector2(float(an[0]), float(an[1]))
	flip_h = o == 1 and (e.get("orientations", [0]) as Array).size() > 1 and not _swaps_footprint(e)
	position = world_pos(map, footprint_cells)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## The sprite is mirrored for orientation 1 (the footprint of a 1x1 or square object does not turn); a 2x1 one turns the other way on the grid.
func _swaps_footprint(e: Dictionary) -> bool:
	var f: Array = e.get("footprint", [1, 1])
	return int(f[0]) != int(f[1])


## The canvas rectangle (island-local), for the click-through shape of tall objects (buildings).
func canvas_rect() -> Rect2:
	return Rect2(position + offset, region_rect.size)


func get_state() -> Dictionary:
	return {"id": def_id, "t": [tile.x, tile.y], "o": orientation}
