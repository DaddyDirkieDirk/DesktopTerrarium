extends SceneTree
## Draws PLACEHOLDER UI icons in res://art/ui (8x8 small icons, 16x16 standard icons). Only writes files that do NOT exist yet, so art you
## replaced is never overwritten. Phase 2: icon_flip.png (8x8, shown beside the ghost of a building until the player has flipped once).
## Run: godot --headless --path . --script res://tools/make_ui_icons_placeholders.gd   (then --import)


func _init() -> void:
	_icon("icon_flip", 8, 8, func(im: Image) -> void:
		var ink := Color("3d2b1a")
		var hi := Color("f0e3c8")
		for x in range(1, 7):  # a double-headed arrow
			im.set_pixel(x, 4, ink)
			im.set_pixel(x, 3, hi)
		im.set_pixel(1, 3, ink); im.set_pixel(2, 2, ink); im.set_pixel(2, 5, ink)
		im.set_pixel(6, 3, ink); im.set_pixel(5, 2, ink); im.set_pixel(5, 5, ink))
	_icon("icon_remove", 16, 16, func(im: Image) -> void:  # a trash can
		var ink := Color("3d2b1a")
		var fill := Color("c9a26b")
		for y in range(5, 14):
			for x in range(4, 12):
				im.set_pixel(x, y, ink if (x == 4 or x == 11 or y == 13) else fill)
		for x in range(3, 13):
			im.set_pixel(x, 4, ink)
		for x in range(6, 10):
			im.set_pixel(x, 3, ink)
		for y in range(6, 12, 2):
			im.set_pixel(6, y, ink); im.set_pixel(8, y, ink))
	_icon("icon_move", 16, 16, func(im: Image) -> void:  # a hand
		var ink := Color("3d2b1a")
		var fill := Color("e8c9a0")
		for y in range(7, 14):
			for x in range(4, 12):
				im.set_pixel(x, y, ink if (x == 4 or x == 11 or y == 13) else fill)
		for f in [4, 6, 8, 10]:
			for y in range(2 + (f % 3), 8):
				im.set_pixel(f, y, ink)
				if f + 1 < 12:
					im.set_pixel(f + 1, y, fill))
	print("ui icon placeholders written")
	quit()


func _icon(name: String, w: int, h: int, draw: Callable) -> void:
	var path := "res://art/ui/%s.png" % name
	if FileAccess.file_exists(path):
		return
	var im := Image.create(w, h, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	draw.call(im)
	im.save_png(path)
