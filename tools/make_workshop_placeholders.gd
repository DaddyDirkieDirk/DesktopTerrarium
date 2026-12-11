extends SceneTree
## Draws the PLACEHOLDER art for the workshop (Phase 7). Only writes files that do NOT exist yet, so art you replaced is never overwritten:
##   art/buildings/workshop.png          64x64: the workshop (footprint 3x2, anchor (32, 56))
##   art/ui/book_icon_workshop.png       the workshop's bookmark icon (same size as book_icon_main.png)
##   art/characters/spr_Markus.png       a copy of spr_Barry.png (Markus's placeholder sheet)
## Run: godot --headless --path . --script res://tools/make_workshop_placeholders.gd   (then --import)


func _init() -> void:
	if not FileAccess.file_exists("res://art/buildings/workshop.png"):
		var im := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		im.fill(Color(0, 0, 0, 0))
		var wood := Color("8a5a2b")
		var ink := Color("3d2b1a")
		_rect(im, 4, 26, 56, 28, wood)  # walls
		_rect(im, 4, 26, 56, 2, ink)
		_rect(im, 2, 14, 60, 12, Color("5a6f8a"))  # roof
		_rect(im, 2, 14, 60, 1, ink)
		_rect(im, 2, 25, 60, 1, ink)
		_rect(im, 26, 36, 12, 18, ink)  # door
		_rect(im, 28, 38, 8, 16, wood.darkened(0.25))
		_rect(im, 9, 34, 10, 9, Color("f0e3c8"))  # windows
		_rect(im, 45, 34, 10, 9, Color("f0e3c8"))
		_rect(im, 48, 6, 6, 9, Color("8f8f98"))  # chimney
		im.save_png("res://art/buildings/workshop.png")
	if not FileAccess.file_exists("res://art/ui/book_icon_workshop.png"):
		var main := load("res://art/ui/book_icon_main.png") as Texture2D
		var sz := main.get_size() if main != null else Vector2(16, 16)
		var ic := Image.create(int(sz.x), int(sz.y), false, Image.FORMAT_RGBA8)
		ic.fill(Color(0, 0, 0, 0))
		_rect(ic, 2, 4, int(sz.x) - 4, 4, Color("5a6f8a"))
		_rect(ic, 3, 8, int(sz.x) - 6, int(sz.y) - 11, Color("c9a26b"))
		ic.save_png("res://art/ui/book_icon_workshop.png")
	if not FileAccess.file_exists("res://art/characters/spr_Markus.png"):
		DirAccess.copy_absolute(ProjectSettings.globalize_path("res://art/characters/spr_Barry.png"), ProjectSettings.globalize_path("res://art/characters/spr_Markus.png"))
	print("workshop placeholders written")
	quit()


func _rect(im: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			if xx >= 0 and yy >= 0 and xx < im.get_width() and yy < im.get_height():
				im.set_pixel(xx, yy, c)
