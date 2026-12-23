class_name PlacedObject
extends Sprite2D
## Something the player placed (a decoration now; buildings and work objects use the same thing): ONE static sprite taken from a shared
## atlas, y-sorted with everything else. No logic, no process: it costs nothing while idle. All the facts are in the placeable's data entry
## (content/placeables/placeables.json); this node only remembers which entry, where and which way.

var def_id := ""
var tile := Vector2i.ZERO  # the footprint's origin (smallest x and y)
var orientation := 0
var mirrored := false  ## a building placed mirrored (orientation 1): the sprite and every layer flip around the anchor
var lifted := false  ## taken up while it is being moved (Terrarium.lift_placed): hidden, not on the island for the moment
var cells: Array[Vector2i] = []
var lantern: Lantern = null  ## a "lantern" decoration carries its lamp here (see Terrarium._attach_lantern)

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
	mirrored = o == 1 and str(e.get("category", "")) == "building"
	offset = -Vector2(float(an[0]), float(an[1]))
	if mirrored:  # mirror around the anchor (the footprint's middle): the canvas now extends the other way
		offset.x = -(float(r[2]) - float(an[0]))
	flip_h = mirrored or (o == 1 and (e.get("orientations", [0]) as Array).size() > 1 and not _swaps_footprint(e))
	position = world_pos(map, footprint_cells)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _lights == null and str(e.get("category", "")) == "building" and texture != null and BuildingLights.lights_sheet(texture.resource_path) != null:
		_lights = BuildingLights.new(_light_info, func() -> int: return hash([def_id, tile]))
		add_child(_lights)


var _lights: BuildingLights


func _light_info() -> Dictionary:
	return {"path": texture.resource_path, "region": region_rect, "at": offset, "flip": flip_h}


## The sprite is mirrored for orientation 1 (the footprint of a 1x1 or square object does not turn); a 2x1 one turns the other way on the grid.
func _swaps_footprint(e: Dictionary) -> bool:
	var f: Array = e.get("footprint", [1, 1])
	return int(f[0]) != int(f[1])


static var _images := {}  # atlas path -> Image (for the click test only; made on first use)


## Is the island-local point on a visible pixel of this building (not just inside its canvas)? Transparent corners do not count, so
## buildings whose canvases overlap but whose pictures do not can each be clicked.
func hit_test(local_pos: Vector2) -> bool:
	var rc := canvas_rect()
	if not rc.has_point(local_pos):
		return false
	var path := texture.resource_path if texture != null else ""
	if path == "":
		return true
	if not _images.has(path):
		_images[path] = texture.get_image()
	var img: Image = _images[path]
	if img == null or img.is_empty():
		return true
	var p := local_pos - rc.position
	var x := int(p.x)
	if flip_h:
		x = int(rc.size.x) - 1 - x
	var px := int(region_rect.position.x) + x
	var py := int(region_rect.position.y) + int(p.y)
	if px < 0 or py < 0 or px >= img.get_width() or py >= img.get_height():
		return false
	return img.get_pixel(px, py).a > 0.1


## The canvas rectangle (island-local), for the click-through shape of tall objects (buildings).
func canvas_rect() -> Rect2:
	return Rect2(position + offset, region_rect.size)


func get_state() -> Dictionary:
	var st := {"id": def_id, "t": [tile.x, tile.y], "o": orientation}
	if lantern != null:
		st["lit"] = lantern.lit
	if level > 0:
		st["lv"] = level
		st["look"] = look
	return st



# ------------------------------------------------------------------ upgrades (looks only)

var level := 0  ## upgrades bought (0 = the default frame); what a level unlocks is decided elsewhere, the look is only a frame of the sheet
var look := ""  ## the look id chosen at the last upgrade ("a", "b" ...)


## The placeable's `upgrades` block ({frame, columns, levels: [{name, cost, looks: [{id, name, frame}]}]}), or {} when it cannot be upgraded.
func upgrade_data() -> Dictionary:
	return Content.placeables.get(def_id, {}).get("upgrades", {})


## The next level's data ({} at the top).
func next_upgrade() -> Dictionary:
	var lv: Array = upgrade_data().get("levels", [])
	return lv[level] if level < lv.size() else {}


## A number the levels can change (stock_cap, spots ...): the placeable's own value, replaced by every bought level that names it.
func stat(key: String, default_value: Variant) -> Variant:
	var v: Variant = Content.placeables.get(def_id, {}).get(key, default_value)
	var lv: Array = upgrade_data().get("levels", [])
	for i in mini(level, lv.size()):
		if (lv[i] as Dictionary).has(key):
			v = lv[i][key]
	return v


## How fast this building's keeper works: x(1 + Tuning.KEEPER_SPEED_PER_LEVEL) per upgrade bought.
## `faster_keeper: false` on the placeable turns this off (the restaurant: its levels give seats and pantry only).
func work_speed() -> float:
	if not bool(Content.placeables.get(def_id, {}).get("faster_keeper", true)):
		return 1.0
	return 1.0 + Tuning.KEEPER_SPEED_PER_LEVEL * level


## A keeper's timed task (base seconds) at this building's level.
func work_seconds(base: float) -> float:
	return base / work_speed()


## Rectangle of sheet frame `i` (frames run left to right, then down).
func frame_rect(i: int) -> Rect2:
	var u := upgrade_data()
	var f: Array = u.get("frame", [region_rect.size.x, region_rect.size.y])
	var cols := maxi(1, int(u.get("columns", 1)))
	return Rect2(float(f[0]) * (i % cols), float(f[1]) * (i / cols), float(f[0]), float(f[1]))


## Buys level `level + 1` with look `look_id` (no payment here) and shows its frame. False when there is nothing to buy or the look is unknown.
func apply_upgrade(look_id: String) -> bool:
	var nx := next_upgrade()
	if nx.is_empty():
		return false
	for l in nx.get("looks", []):
		if str(l["id"]) == look_id:
			level += 1
			look = look_id
			region_rect = frame_rect(int(l["frame"]))
			return true
	return false


## Puts a saved level and look back (no payment); a stale look falls back to the level's first one.
func restore_upgrade(lv: int, look_id: String) -> void:
	var lvls: Array = upgrade_data().get("levels", [])
	lv = clampi(lv, 0, lvls.size())
	if lv == 0:
		return
	var looks: Array = lvls[lv - 1].get("looks", [])
	if looks.is_empty():
		return
	var pick: Dictionary = looks[0]
	for l in looks:
		if str(l["id"]) == look_id:
			pick = l
	level = lv
	look = str(pick["id"])
	region_rect = frame_rect(int(pick["frame"]))

## After a move (a mirror state may have changed): drops every layer sprite so they are made again, positioned and flipped for the new state.
func reset_layers() -> void:
	for s in _overlays.values():
		(s as Node).queue_free()
	_overlays.clear()
	_shown = ""
	for s in _season_layers.values():
		(s as Node).queue_free()
	_season_layers.clear()
	if _stock_sprite != null:
		_stock_sprite.queue_free()
		_stock_sprite = null
	_stock_frame = 0
	_stock_lv = 0


## Puts an overlay layer (top-left `at` from the anchor, size `r`) where it belongs when this building is mirrored: it moves to the mirrored position and,
## unless the layer says `"mirror": false` (a sign with text), is flipped too.
func _mirror_layer(s: Sprite2D, o: Dictionary, at: Array, r: Array) -> void:
	s.position = Vector2(float(at[0]), float(at[1]))
	if mirrored:
		s.position.x = -(float(at[0]) + float(r[2]))
		s.flip_h = bool(o.get("mirror", true))


# ------------------------------------------------------------------ overlay slots (signs on buildings)

var _overlays := {}  # id -> Sprite2D, made the first time that sign is shown
var _shown := ""


## Shows the overlay `id` from the placeable's art.overlays (a sign, a flag ... each may name its own `atlas`) and hides the one shown before; "" hides all. The sprite is
## made on first use and only toggled afterwards, so a state change costs nothing and an idle object costs nothing.
func show_overlay(id: String) -> void:
	if id == _shown:
		return
	if _shown != "" and _overlays.has(_shown):
		(_overlays[_shown] as Sprite2D).visible = false
	_shown = id
	if id == "":
		return
	if not _overlays.has(id):
		var e: Dictionary = Content.placeables.get(def_id, {})
		for o in (e.get("art", {}) as Dictionary).get("overlays", []):
			if str(o.get("id", "")) != id:
				continue
			var s := Sprite2D.new()
			s.texture = atlas_texture(o) if o.has("atlas") else texture  # an overlay may come from its own sheet
			s.region_enabled = true
			var r: Array = o["rect"]
			s.region_rect = Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
			s.centered = false
			var at: Array = o.get("at", [0, 0])
			_mirror_layer(s, o, at, r)
			s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			s.top_level = false
			add_child(s)
			_overlays[id] = s
	if _overlays.has(id):
		(_overlays[id] as Sprite2D).visible = true


# ------------------------------------------------------------------ stock overlay (goods on the shelf)

var _stock_sprite: Sprite2D
var _stock_frame := 0
var _stock_lv := 0


## Draws the shelf layer of the placeable's `art.stock_overlay` over the body (same canvas and anchor): frame 0 shows nothing. Two forms:
##  - {"atlas", "frame": [w, h]}: frames side by side, frame `i` of the strip;
##  - {"atlas", "frame": [w, h], "columns": n, "frames": [[low, ...], [medium, ...], [full, ...]]}: a grid sheet; the row is the fill (1..3) and the column the
##    upgrade level (the last entry is used for higher levels), each entry a frame number counted left to right, then down.
## The sprite is made on first use and only changes its region afterwards.
func show_stock_frame(i: int) -> void:
	if i == _stock_frame and level == _stock_lv:
		return
	_stock_frame = i
	_stock_lv = level
	var so: Dictionary = (Content.placeables.get(def_id, {}).get("art", {}) as Dictionary).get("stock_overlay", {})
	if so.is_empty():
		return
	if _stock_sprite == null:
		_stock_sprite = Sprite2D.new()
		_stock_sprite.texture = atlas_texture(so)
		_stock_sprite.region_enabled = true
		_stock_sprite.centered = false
		_stock_sprite.position = offset
		_stock_sprite.flip_h = mirrored and bool(so.get("mirror", true))
		_stock_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_stock_sprite)
	var f: Array = so.get("frame", [32, 32])
	var table: Array = so.get("frames", [])
	if table.is_empty():
		_stock_sprite.region_rect = Rect2(float(f[0]) * i, 0.0, float(f[0]), float(f[1]))
	elif i > 0:
		var row: Array = table[mini(i, table.size()) - 1]
		var idx := int(row[mini(level, row.size() - 1)])
		var cols := maxi(1, int(so.get("columns", 1)))
		_stock_sprite.region_rect = Rect2(float(f[0]) * (idx % cols), float(f[1]) * (idx / cols), float(f[0]), float(f[1]))
	_stock_sprite.visible = i > 0


# ------------------------------------------------------------------ seasonal overlays (a snow cap ...)

var _season_layers := {}  # overlay index -> Sprite2D


## Overlays in art.overlays that carry a `"season": "winter"` (a snow cap on the roof ...) are shown only in that season. With no such art
## nothing is made and nothing is shown. Called when the object appears and when the season changes (an event, never per frame).
func apply_season(season: String) -> void:
	var e: Dictionary = Content.placeables.get(def_id, {})
	var overlays: Array = (e.get("art", {}) as Dictionary).get("overlays", [])
	for i in overlays.size():
		var o: Dictionary = overlays[i]
		if str(o.get("season", "")) == "":
			continue
		var on := str(o["season"]) == season
		if on and not _season_layers.has(i):
			var s := Sprite2D.new()
			s.texture = texture
			s.region_enabled = true
			var r: Array = o["rect"]
			s.region_rect = Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
			s.centered = false
			var at: Array = o.get("at", [0, 0])
			_mirror_layer(s, o, at, r)
			s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			add_child(s)
			_season_layers[i] = s
		if _season_layers.has(i):
			(_season_layers[i] as Sprite2D).visible = on
