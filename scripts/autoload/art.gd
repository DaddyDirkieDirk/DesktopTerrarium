extends Node
## All sprite art is loaded through here, by name, from res://art/sprites.json.
##
## Each entry ("sheet") says which PNG, how big one frame is, how many frames, the frame rate and
## whether it loops, and where the pivot (the point the game places at the thing's position) is.
## So art with a different frame count only needs the JSON edited, no code. If a file is missing, has
## the wrong size or is not declared, the game logs ONE clear warning and draws its built-in
## placeholder for that asset instead. It never crashes.
##
## F6 reloads the JSON and every image while the game runs, to preview art as you draw.

signal reloaded

const MANIFEST := "res://art/sprites.json"
## Art you drew by hand (see ART_GUIDE.md): same format, overrides MANIFEST entries of the same id.
const CUSTOM_MANIFEST := "res://art/sprites_custom.json"

## One sprite sheet: frames laid out left to right (wrapping after `columns` if set).
class Sheet extends RefCounted:
	var id := ""
	var file := ""  # the PNG, relative to res://art/
	var texture: Texture2D
	var image: Image
	var frame := Vector2i.ZERO
	var count := 1
	var columns := 0  # 0 = all frames in one row
	var start := 0  # index of this sheet's first frame inside the PNG (so one PNG can hold several animations)
	var scale := 1  # drawn this many times bigger than the PNG pixels (whole numbers keep it crisp)
	var fps := 0.0
	var loop := true
	var pivot := Vector2.ZERO  # canvas px that sits on the object's position (footprint centre)
	var footprint := Vector2i.ZERO  # tiles the object occupies on the grid (0 = not a grid object)
	var anchor := Vector2.ZERO  # canvas px of the footprint's bottom point: the y-sort line
	var symmetry := 1  # sails: frames cover 1/symmetry of a turn
	var margin := 8  # nine-patch border (ui.panel)
	var names: Array = []  # optional frame names (tile atlas)
	var _empty: Array = []

	func cols() -> int:
		return columns if columns > 0 else count

	func region(i: int) -> Rect2:
		i = clampi(i, 0, count - 1)
		var n := start + i
		return Rect2(Vector2((n % cols()) * frame.x, (n / cols()) * frame.y), Vector2(frame))

	## Frame to show `t` seconds into the animation.
	func frame_at(t: float) -> int:
		if count <= 1 or fps <= 0.0:
			return 0
		var f := int(t * fps)
		return f % count if loop else mini(f, count - 1)

	func index_of(frame_name: String) -> int:
		return names.find(frame_name)

	## True if the frame is fully transparent (an artist left that slot blank).
	func is_blank(i: int) -> bool:
		if _empty.is_empty():
			_empty.resize(count)
			for k in count:
				_empty[k] = image == null or image.get_region(Rect2i(region(k))).is_invisible()
		return _empty[clampi(i, 0, count - 1)]

## While true (the placeholder generator), no sheet is returned, so the code drawing is used.
var force_placeholders := false

## The sprite manifest to read (a test points this elsewhere).
var manifest_path := MANIFEST

var _data := {}
var _sheets := {}
var _warned := {}


func _ready() -> void:
	reload(false)


func reload(announce := true) -> void:
	_sheets.clear()
	_warned.clear()
	_data.clear()
	if not FileAccess.file_exists(manifest_path):
		_warn("manifest", "%s not found; every sprite uses its built-in placeholder." % manifest_path)
	else:
		var json := JSON.new()
		var err := json.parse(FileAccess.get_file_as_string(manifest_path))
		if err != OK:
			_warn("manifest", "%s is not valid JSON (line %d: %s); every sprite uses its built-in placeholder."
				% [manifest_path, json.get_error_line(), json.get_error_message()])
		elif json.data is Dictionary and json.data.get("sheets") is Dictionary:
			_data = json.data["sheets"]
		else:
			_warn("manifest", "%s has no \"sheets\" object; every sprite uses its built-in placeholder." % manifest_path)
	# Hand-drawn art listed in sprites_custom.json wins over the generated list (the generator rewrites
	# sprites.json, never this file). Only for the real manifest: a test pointing elsewhere gets only its own.
	if manifest_path == MANIFEST and FileAccess.file_exists(CUSTOM_MANIFEST):
		var cj := JSON.new()
		if cj.parse(FileAccess.get_file_as_string(CUSTOM_MANIFEST)) == OK and cj.data is Dictionary \
				and cj.data.get("sheets") is Dictionary:
			for id in cj.data["sheets"]:
				_data[id] = cj.data["sheets"][id]
		else:
			_warn("custom", "%s is not valid JSON or has no \"sheets\" object; it is ignored." % CUSTOM_MANIFEST)
	if announce:
		reloaded.emit()


func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_F6:
		reload()
		print("Art reloaded.")


func has_entry(id: String) -> bool:
	return _data.has(id)


## The sheet for `id`, or null (not declared, missing file, wrong size): draw the placeholder.
func sheet(id: String) -> Sheet:
	if force_placeholders:
		return null
	if _sheets.has(id):
		return _sheets[id]
	_sheets[id] = _build(id)
	return _sheets[id]


## Draws one frame with its pivot at `at` (in the canvas item's own space). Returns false if
## there is no art, so the caller can draw its placeholder.
func draw(ci: CanvasItem, id: String, frame: int, at := Vector2.ZERO, flip := false,
		mod := Color.WHITE) -> bool:
	var s := sheet(id)
	if s == null:
		return false
	var r := s.region(frame)
	var k := float(s.scale)
	var size := Vector2(s.frame) * k
	var pv := s.pivot * k
	var rect := Rect2((at - pv).round(), size)
	if flip:
		# Mirrored: the pivot stays at `at`; a negative width mirrors the frame inside its rectangle.
		rect = Rect2(Vector2(at.x - (size.x - pv.x), at.y - pv.y).round(), Vector2(-size.x, size.y))
	ci.draw_texture_rect_region(s.texture, rect, r, mod)
	return true


## Like draw(), but `variant` is wrapped to the number of frames (variants of one thing).
func draw_variant(ci: CanvasItem, id: String, variant: int, at := Vector2.ZERO, flip := false,
		mod := Color.WHITE) -> bool:
	var s := sheet(id)
	if s == null:
		return false
	return draw(ci, id, posmod(variant, s.count), at, flip, mod)


func _build(id: String) -> Sheet:
	var e: Variant = _data.get(id)
	if not e is Dictionary:
		return null
	var s := Sheet.new()
	s.id = id
	var fr: Array = e.get("frame", [])
	if fr.size() != 2 or int(fr[0]) <= 0 or int(fr[1]) <= 0:
		_warn(id, "sheet '%s' has no valid \"frame\" [width, height]; using the placeholder." % id)
		return null
	s.frame = Vector2i(int(fr[0]), int(fr[1]))
	s.count = maxi(1, int(e.get("frames", 1)))
	s.columns = int(e.get("columns", 0))
	s.start = maxi(0, int(e.get("start", 0)))
	s.scale = maxi(1, int(e.get("scale", 1)))
	s.fps = float(e.get("fps", 0.0))
	s.loop = bool(e.get("loop", true))
	var pv: Array = e.get("pivot", [s.frame.x / 2, s.frame.y])
	s.pivot = Vector2(float(pv[0]), float(pv[1])) if pv.size() == 2 else Vector2(s.frame.x / 2.0, s.frame.y)
	s.names = e.get("names", [])
	var fp: Array = e.get("footprint", [])
	s.footprint = Vector2i(int(fp[0]), int(fp[1])) if fp.size() == 2 else Vector2i.ZERO
	var an: Array = e.get("anchor", [])
	s.anchor = Vector2(float(an[0]), float(an[1])) if an.size() == 2 else s.pivot
	s.symmetry = maxi(1, int(e.get("symmetry", 1)))
	s.margin = maxi(0, int(e.get("margin", 8)))
	var file := str(e.get("file", ""))
	s.file = file
	var path := "res://art/" + file
	var tex := _load_texture(path)
	if tex == null:
		_warn(id, "art/%s is missing (needed by '%s'); using the placeholder." % [file, id])
		return null
	var want := Vector2i(s.frame.x * s.cols(), s.frame.y * ceili(float(s.start + s.count) / s.cols()))
	var got := Vector2i(tex.get_width(), tex.get_height())
	# The sheet may be larger than the frames need (blank cells so the whole sheet is a power of two).
	if got.x < want.x or got.y < want.y or got.x % s.frame.x != 0 or got.y % s.frame.y != 0:
		_warn(id, "art/%s is %dx%d but sprites.json expects %dx%d (%d frame(s) of %dx%d); using the placeholder."
			% [file, got.x, got.y, want.x, want.y, s.count, s.frame.x, s.frame.y])
		return null
	if not (_is_pot(s.frame.x) and _is_pot(s.frame.y)):
		_warn(id + ":pot", "'%s' frames are %dx%d: canvases should be powers of two (16, 32, 64, 128...)."
			% [id, s.frame.x, s.frame.y])
	s.texture = tex
	s.image = tex.get_image() if tex.has_method("get_image") else null
	return s


static func _is_pot(n: int) -> bool:
	return n > 0 and (n & (n - 1)) == 0


## Imported textures in the editor and exports; for files just dropped into the folder (not yet
## imported) the image is read straight from disk, so overwriting a PNG shows up after F6.
func _load_texture(path: String) -> Texture2D:
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		var img := Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	if ResourceLoader.exists(path):
		return ResourceLoader.load(path, "Texture2D") as Texture2D
	return null


func _warn(key: String, text: String) -> void:
	if not _warned.has(key + text):
		_warned[key + text] = true
		push_warning("Art: " + text)


## Every declared sheet id that starts with `prefix` (sorted), e.g. "people." for the people's looks.
func ids(prefix: String) -> Array:
	var out: Array = []
	for id in _data:
		if str(id).begins_with(prefix):
			out.append(str(id))
	out.sort()
	return out
