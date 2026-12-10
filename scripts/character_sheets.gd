class_name CharacterSheets
extends RefCounted
## The character sheets (res://art/characters/spr_<Name>.png): 16x16 frames in reading order, ONE shared frame map for all of them
## (content/characters/animations.json: animation name -> first frame, frame count, fps, loop), optional per-character overrides, the
## feet pivot and the prop hand anchors. Every texture is loaded ONCE and shared by everyone who wears that sheet (residents,
## visitors, the viewer). Nothing here is per frame: callers ask for a frame and draw it.

const PATH := "res://content/characters/animations.json"

static var _data := {}
static var _tex := {}  # sheet path -> Texture2D (or null if missing)
static var _warned := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var json := JSON.new()
		if FileAccess.file_exists(PATH) and json.parse(FileAccess.get_file_as_string(PATH)) == OK and json.data is Dictionary:
			_data = json.data
		else:
			push_warning("CharacterSheets: %s is missing or not valid JSON; no character animations." % PATH)
			_data = {"animations": {}}
	return _data


static func reload() -> void:
	_data = {}
	_tex.clear()
	_warned.clear()


static func frame_size() -> Vector2i:
	var f: Array = data().get("frame", [16, 16])
	return Vector2i(int(f[0]), int(f[1]))


## The feet (bottom centre, 8,16) of a frame: sits on the character's position, and a left-facing frame is mirrored exactly around it.
## `ch` = the character's data entry (optional `pivot` override).
static func pivot(ch: Dictionary = {}, _path := "") -> Vector2:
	var p: Array = ch.get("pivot", data().get("pivot", [8, 16]))
	return Vector2(float(p[0]), float(p[1]))


## Names of the animations in the shared map.
static func names() -> Array:
	return (data().get("animations", {}) as Dictionary).keys()


## One animation {first, count, fps, loop}: the shared one with the character's own overrides on top. Empty if there is none.
static func anim(name: String, ch: Dictionary = {}) -> Dictionary:
	var shared: Dictionary = data().get("animations", {})
	if not shared.has(name):
		return {}
	var a: Dictionary = (shared[name] as Dictionary).duplicate()
	var over: Dictionary = (ch.get("animations", {}) as Dictionary).get(name, {})
	for k in over:
		a[k] = over[k]
	return a


## The texture of a sheet, loaded once (null if the file is missing: warns once).
static func texture(path: String) -> Texture2D:
	if _tex.has(path):
		return _tex[path]
	var tex: Texture2D = null
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):  # straight from disk, so a redrawn PNG shows up after a reload
		var img := Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	if tex == null and ResourceLoader.exists(path):
		tex = ResourceLoader.load(path, "Texture2D") as Texture2D
	if tex == null:
		_warn("missing:" + path, "character sheet %s is missing." % path)
	_tex[path] = tex
	return tex


static func frame_count(path: String) -> int:
	var tex := texture(path)
	if tex == null:
		return 0
	var fs := frame_size()
	return (tex.get_width() / fs.x) * (tex.get_height() / fs.y)


## True if the sheet exists and really has all the frames of animation `name` (so frame 14/15 can be missing on a short sheet).
static func supports(path: String, name: String, ch: Dictionary = {}) -> bool:
	var a := anim(name, ch)
	if a.is_empty() or path == "":
		return false
	return frame_count(path) >= int(a["first"]) + int(a["count"])


## The absolute frame number to show `t` seconds into animation `a`.
static func frame_at(a: Dictionary, t: float) -> int:
	var n := int(a.get("count", 1))
	var fps := float(a.get("fps", 0.0))
	if n <= 1 or fps <= 0.0:
		return int(a.get("first", 0))
	var f := int(t * fps)
	return int(a.get("first", 0)) + (f % n if bool(a.get("loop", true)) else mini(f, n - 1))


## Draws absolute frame `frame` of the sheet at `at` (the feet), pixel-snapped. `flip` mirrors it left-right.
static func draw(ci: CanvasItem, path: String, frame: int, at := Vector2.ZERO, flip := false, ch: Dictionary = {}) -> bool:
	var tex := texture(path)
	if tex == null:
		return false
	var fs := frame_size()
	var cols := maxi(1, tex.get_width() / fs.x)
	var src := Rect2(Vector2((frame % cols) * fs.x, (frame / cols) * fs.y), Vector2(fs))
	var pv := pivot(ch, path)
	if flip:
		# Mirrored around the pivot: a negative width mirrors the frame inside the rectangle that STARTS at `left`, so the pivot stays at `at`.
		var left := (at + Vector2(pv.x - float(fs.x), -pv.y)).round()
		ci.draw_texture_rect_region(tex, Rect2(left, Vector2(-fs.x, fs.y)), src)
	else:
		ci.draw_texture_rect_region(tex, Rect2((at - pv).round(), Vector2(fs)), src)
	return true


## Where a prop attaches while `anim_name` plays, relative to the feet, mirrored by `face` (1 = right, -1 = left).
static func hand(anim_name: String, ch: Dictionary, face: float) -> Vector2:
	var over: Dictionary = ch.get("hands", {})
	var h: Array = over.get(anim_name, (data().get("hands", {}) as Dictionary).get(anim_name, [6, -5]))
	return Vector2(float(h[0]) * face, float(h[1]))


## Warns about `text` the first time `key` is seen (a missing animation: once per character, not once per frame).
static func warn_once(key: String, text: String) -> void:
	_warn(key, text)


static func _warn(key: String, text: String) -> void:
	if not _warned.has(key):
		_warned[key] = true
		push_warning("CharacterSheets: " + text)


