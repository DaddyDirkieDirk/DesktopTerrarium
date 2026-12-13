extends SceneTree
## Draws PLACEHOLDER item icons, 16x16, into res://art/ui/icons (the book's workshop page shows them): one `icon_<id>.png` for every placeable and every
## work object, `icon_unknown.png` (used when an id has no icon yet) and `icon_auto.png` (the small Auto place button). Placeables are cut from their own
## art (cropped to what is drawn and shrunk by a whole number to fit 16x16), work objects get a coloured tile. Only writes files that do NOT exist yet, so art
## you drew is never overwritten: draw over the file (keep 16x16) and it is used as is.
## Run: godot --headless --path . --script res://tools/make_item_icon_placeholders.gd   (then --import)

const DIR := "res://art/ui/icons/"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var p := _json("res://content/placeables/placeables.json").get("placeables", {}) as Dictionary
	for id in p:
		var e: Dictionary = p[id]
		var art: Dictionary = e.get("art", {})
		var src := Image.load_from_file(ProjectSettings.globalize_path("res://art/" + str(art.get("atlas", ""))))
		var r: Array = art.get("rect", [0, 0, 16, 16])
		_save(str(id), _fit(src, Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))) if src != null else _tile(str(id)))
	var w := _json("res://content/worksites/worksites.json").get("worksites", {}) as Dictionary
	for id in w:
		_save(str(id), _tile(str(id)))
	_save("unknown", _tile("unknown"))
	var auto := _blank()
	var ink := Color("3d2b1a")
	for i in range(3, 13):  # a plus: "place it for me"
		auto.set_pixel(i, 8, ink)
		auto.set_pixel(8, i, ink)
	_save("auto", auto, "icon_auto")
	print("item icon placeholders written to ", DIR)
	quit()


func _json(path: String) -> Dictionary:
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(path)) != OK or not j.data is Dictionary:
		return {}
	return j.data


func _blank() -> Image:
	var im := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	return im


func _save(id: String, im: Image, file := "") -> void:
	var path := DIR + (file if file != "" else "icon_" + id) + ".png"
	if not FileAccess.file_exists(path):
		im.save_png(path)


## The opaque part of `rect` in `src`, shrunk by a whole number (nearest) until it fits 16x16 and centred.
func _fit(src: Image, rect: Rect2i) -> Image:
	var used := Rect2i()
	var any := false
	for y in rect.size.y:
		for x in rect.size.x:
			if src.get_pixel(rect.position.x + x, rect.position.y + y).a > 0.1:
				var pt := Vector2i(x, y)
				used = Rect2i(pt, Vector2i.ONE) if not any else used.expand(pt).expand(pt + Vector2i.ONE)
				any = true
	if not any:
		return _blank()
	var f := maxi(1, int(ceil(float(maxi(used.size.x, used.size.y)) / 16.0)))
	var out := _blank()
	var w := used.size.x / f
	var h := used.size.y / f
	var off := Vector2i((16 - w) / 2, (16 - h) / 2)
	for y in h:
		for x in w:
			out.set_pixel(off.x + x, off.y + y, src.get_pixel(rect.position.x + used.position.x + x * f + f / 2, rect.position.y + used.position.y + y * f + f / 2))
	return out


func _tile(id: String) -> Image:
	var im := _blank()
	var h := id.hash()
	var c := Color.from_hsv(float(h % 360) / 360.0, 0.35, 0.85)
	var ink := Color("3d2b1a")
	for y in range(3, 14):
		for x in range(2, 14):
			im.set_pixel(x, y, ink if (x == 2 or x == 13 or y == 3 or y == 13) else c)
	return im
