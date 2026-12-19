class_name Occupancy
extends RefCounted
## The ONE authoritative record of what is on each island tile (placement, not walking: walking and
## pathfinding keep using IslandMap.blocked). Pure data, no nodes, owned by IslandMap as `map.occ`.
##
## Per tile it records
##  - ground flags: building footprint, dock platform, reserved plot (home plot, its entrance strip,
##    the dock approach) - written by IslandMap._place_structures;
##  - interaction TAGS (a bit set): fishing spot, serving, waiting, door, delivery, bus stop, dock
##    approach, activity spot, worker stand tile. Tags are permanent: they exist whether or not anyone
##    uses the spot;
##  - at most ONE occupant (weed, decoration, crop, worksite object, lantern or other). Never two;
##  - an optional character CLAIM (a weed being trimmed, for example), see claim().
## Land vs sky comes from the land mask (IslandMap.is_land), not from here.
##
## Placement is decided in one place: IslandMap.can_place(def, tile, orientation) -> {ok, reason, ...}.
## An object DEF is a plain Dictionary (see Occupancy.def()).

enum Occ { NONE, WEED, DECOR, CROP, WORKSITE, LANTERN, OTHER, TRASH, PLACED, PENDING }
const OCC_NAMES := ["none", "weed", "decoration", "crop", "worksite", "lantern", "other", "trash", "placed object", "waiting to be built"]

enum Tag { FISHING_SPOT, SERVING, WAITING, DOOR, DELIVERY, BUS_STOP, DOCK_APPROACH, ACTIVITY, STAND, HOUSE_DOOR }
const TAG_NAMES := ["fishing spot", "serving", "waiting", "door", "delivery", "bus stop", "dock approach", "activity spot", "worker stand", "house door"]

const F_FOOTPRINT := 1  ## the home building's footprint
const F_DOCK := 2  ## dock platform
const F_PLOT := 4  ## reserved plot cell (home plot, entrance strip, dock approach)

## cell -> F_* bits
var _ground := {}
## cell -> bit set of Tag
var _tags := {}
## cell -> {"type": Occ, "ref": Object or null}
var _occ := {}
## cell -> owner id (any String/int): a character is working on this tile right now
var _claims := {}


# ------------------------------------------------------------------ defs

## An object definition for can_place. Only `footprint` is needed for a simple object.
##  id: String                       what it is (logs and debug)
##  occ: Occ                         the occupant type it becomes
##  footprint: Vector2i              tiles for orientation 0 (w, h); orientation 1 swaps them
##  orientations: Array[int]         allowed orientations (default [0])
##  stand: Array[Vector2i]           worker STAND tiles, offsets from the footprint origin at orientation 0
##                                   (empty = none needed). For orientation 1 each offset is swapped (x,y).
##  blocks: bool                     walkers cannot enter its tiles (flood-fill checked); default true
##  displaces_weeds: bool            weeds on its tiles are removed when it is placed; default true
static func def(id: String, occupant: int, footprint := Vector2i.ONE, opts := {}) -> Dictionary:
	var d := {"id": id, "occ": occupant, "footprint": footprint, "orientations": [0], "stand": [],
		"blocks": true, "displaces_weeds": true}
	d.merge(opts, true)
	return d


## The footprint size at `orientation` (0 as defined, 1 swapped).
static func size_of(d: Dictionary, orientation: int) -> Vector2i:
	var f: Vector2i = d.get("footprint", Vector2i.ONE)
	return Vector2i(f.y, f.x) if orientation == 1 else f


## Every tile of the footprint when `tile` is its origin (smallest x and y).
static func footprint_cells(d: Dictionary, tile: Vector2i, orientation := 0) -> Array[Vector2i]:
	var s := size_of(d, orientation)
	var out: Array[Vector2i] = []
	for dy in s.y:
		for dx in s.x:
			out.append(tile + Vector2i(dx, dy))
	return out


## ONE helper for every offset that belongs to a placed thing (access tiles, stand tiles, serving and waiting spots, the staff tile, the entrance).
## The map is isometric (a tile is a diamond: screen x grows with x - y, screen y with x + y), so flipping a building left-right on screen IS swapping the
## grid axes: (x, y) becomes (y, x) and the footprint turns from w x h into h x w. That one rule is used for every offset that belongs to a placed thing
## (access, serving, waiting, stand and entrance tiles, the keeper's post). The sprite and its layers are flipped in code (PlacedObject), so no new art is needed.
static func turned_offset(_d: Dictionary, off: Vector2i, orientation: int) -> Vector2i:
	return Vector2i(off.y, off.x) if orientation == 1 else off


## The cells of a placement that BLOCK walking. A def with a `solid` list (offsets from the layout's X marks, see content/placeables/placeables.json
## "layout") blocks only those; every other def blocks its whole footprint (or nothing when `blocks` is false).
static func solid_cells(d: Dictionary, tile: Vector2i, orientation := 0) -> Array[Vector2i]:
	if not bool(d.get("blocks", true)):
		return []
	if not d.has("solid"):
		return footprint_cells(d, tile, orientation)
	var out: Array[Vector2i] = []
	for off in d["solid"]:
		out.append(tile + turned_offset(d, off, orientation))
	return out


## The SEATS of a placement in the world: [{cell, face (1 = faces right on screen, -1 = left), lift (px the sitter is raised), meal, index}].
## Offsets turn with the building like every other offset; mirroring the building also turns the way a chair faces.
static func seat_cells(d: Dictionary, tile: Vector2i, orientation := 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var i := 0
	for s in d.get("seats", []):
		var face := int(s.get("face", 1))
		out.append({"cell": tile + turned_offset(d, s["offset"], orientation), "face": -face if orientation == 1 else face,
			"lift": float(s.get("lift", 2)), "meal": bool(s.get("meal", false)), "index": i})
		i += 1
	return out


## The ACCESS tiles in the world for a placement: [{cell, tag}] (tag "" = just kept free). `access` offsets swap (x, y) at orientation 1.
static func access_cells(d: Dictionary, tile: Vector2i, orientation := 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a in d.get("access", []):
		var off: Vector2i = turned_offset(d, a["offset"], orientation)
		out.append({"cell": tile + off, "tag": str(a.get("tag", ""))})
	return out


## The stand tiles in the world for a placement.
static func stand_cells(d: Dictionary, tile: Vector2i, orientation := 0) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for o in d.get("stand", []):
		out.append(tile + turned_offset(d, o, orientation))
	return out


# ------------------------------------------------------------------ ground flags

func clear_ground() -> void:
	_ground.clear()


func add_ground(c: Vector2i, flag: int) -> void:
	_ground[c] = int(_ground.get(c, 0)) | flag


func has_ground(c: Vector2i, flag: int) -> bool:
	return int(_ground.get(c, 0)) & flag != 0


func has_any_ground(c: Vector2i) -> bool:
	return _ground.has(c)


## Cells with a given ground flag.
func ground_cells(flag: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in _ground:
		if int(_ground[c]) & flag != 0:
			out.append(c)
	return out


# ------------------------------------------------------------------ tags

func add_tag(c: Vector2i, tag: int) -> void:
	_tags[c] = int(_tags.get(c, 0)) | (1 << tag)


func has_tag(c: Vector2i, tag: int) -> bool:
	return int(_tags.get(c, 0)) & (1 << tag) != 0


func has_any_tag(c: Vector2i) -> bool:
	return _tags.has(c)


## Removes one kind of tag from every tile (used when the building changes stage and its working tiles move).
func clear_tag(tag: int) -> void:
	var bit := 1 << tag
	for c in _tags.keys():
		var v := int(_tags[c]) & ~bit
		if v == 0:
			_tags.erase(c)
		else:
			_tags[c] = v


func remove_tag(c: Vector2i, tag: int) -> void:
	if not _tags.has(c):
		return
	var v := int(_tags[c]) & ~(1 << tag)
	if v == 0:
		_tags.erase(c)
	else:
		_tags[c] = v


func clear_all_tags() -> void:
	_tags.clear()


## The tags on a tile, as names.
func tag_names(c: Vector2i) -> Array[String]:
	var out: Array[String] = []
	var v := int(_tags.get(c, 0))
	for t in TAG_NAMES.size():
		if v & (1 << t) != 0:
			out.append(TAG_NAMES[t])
	return out


## Cells carrying a tag.
func cells_with_tag(tag: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in _tags:
		if has_tag(c, tag):
			out.append(c)
	return out


# ------------------------------------------------------------------ occupants

func occupant_type(c: Vector2i) -> int:
	return int(_occ[c]["type"]) if _occ.has(c) else Occ.NONE


func occupant_ref(c: Vector2i) -> Object:
	if not _occ.has(c):
		return null
	var r = _occ[c]["ref"]
	return r if is_instance_valid(r) else null


func is_occupied(c: Vector2i) -> bool:
	return _occ.has(c)


## Records an occupant. Returns false (and changes nothing) if the tile already has one.
func set_occupant(c: Vector2i, type: int, ref: Object = null) -> bool:
	if _occ.has(c):
		push_warning("Occupancy: %s already has a %s, cannot add a %s." % [c, OCC_NAMES[occupant_type(c)], OCC_NAMES[type]])
		return false
	_occ[c] = {"type": type, "ref": ref}
	return true


func clear_occupant(c: Vector2i) -> void:
	_occ.erase(c)


func clear_occupants() -> void:
	_occ.clear()
	_claims.clear()


## How many tiles hold an occupant of `type`.
func count(type: int) -> int:
	var n := 0
	for c in _occ:
		if int(_occ[c]["type"]) == type:
			n += 1
	return n


func occupied_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.assign(_occ.keys())
	return out


# ------------------------------------------------------------------ character claims

## A character reserves a tile (the gardener's weed, for instance). False if someone else holds it.
func claim(c: Vector2i, owner_id) -> bool:
	if _claims.has(c) and _claims[c] != owner_id:
		return false
	_claims[c] = owner_id
	return true


func release(c: Vector2i, owner_id) -> void:
	if _claims.get(c) == owner_id:
		_claims.erase(c)


func claimed_by(c: Vector2i):
	return _claims.get(c)


## Ground-level reservation: plot cell, footprint, dock, or any interaction tag. Nothing is placed on these.
func is_excluded(c: Vector2i) -> bool:
	return _ground.has(c) or _tags.has(c)
