extends SceneTree
## Draws the PLACEHOLDER decoration atlas (res://art/decorations/decor_atlas.png, 128x32): potted plant (0,0,16x32), signpost (16,0,16x32),
## stone cairn (32,0,16x16), bench (48,0,32x32), lantern unlit (80,0,16x32) and lit (96,0,16x32). Replace it with your own art keeping the rects in content/placeables/placeables.json.
## Run: godot --headless --path . --script res://tools/make_decoration_placeholders.gd   (then --import)


func _init() -> void:
	var im := Image.create(128, 32, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	var pot := Color("a0522d")
	var leaf := Color("3f8f3f")
	var wood := Color("8a5a2b")
	var stone := Color("8f8f98")
	var ink := Color("3d2b1a")
	_rect(im, 5, 22, 6, 6, pot)  # potted plant
	_rect(im, 4, 20, 8, 2, ink)
	for p in [Vector2i(8, 8), Vector2i(6, 12), Vector2i(10, 12), Vector2i(7, 16), Vector2i(9, 16)]:
		_rect(im, p.x - 2, p.y - 2, 4, 6, leaf)
	_rect(im, 16 + 7, 8, 2, 20, wood)  # signpost
	_rect(im, 16 + 2, 6, 12, 8, wood)
	_rect(im, 16 + 3, 7, 10, 6, Color("c9a26b"))
	_rect(im, 32 + 3, 8, 10, 5, stone)  # cairn
	_rect(im, 32 + 5, 4, 6, 4, stone.lightened(0.1))
	_rect(im, 32 + 7, 1, 3, 3, stone.lightened(0.2))
	_rect(im, 48 + 3, 16, 26, 4, wood)  # bench
	_rect(im, 48 + 3, 11, 26, 3, wood.darkened(0.15))
	_rect(im, 48 + 4, 20, 3, 6, ink)
	_rect(im, 48 + 25, 20, 3, 6, ink)
	_rect(im, 80 + 7, 12, 2, 16, ink)  # lantern, unlit (frame at x 80)
	_rect(im, 80 + 4, 6, 8, 8, Color("8c8575"))
	_rect(im, 96 + 7, 12, 2, 16, ink)  # lantern, lit (frame at x 96)
	_rect(im, 96 + 4, 6, 8, 8, Color("ffdc73"))
	_rect(im, 96 + 2, 4, 12, 12, Color(1.0, 0.86, 0.45, 0.25))
	im.save_png("res://art/decorations/decor_atlas.png")
	print("decoration placeholders written")
	quit()


func _rect(im: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			if xx >= 0 and yy >= 0 and xx < im.get_width() and yy < im.get_height():
				im.set_pixel(xx, yy, c)
