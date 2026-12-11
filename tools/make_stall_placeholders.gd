extends SceneTree
## Draws the PLACEHOLDER art for the market stall (Phase 5). Only writes files that do NOT exist yet, so art you replaced is never overwritten:
##   art/buildings/market_stall.png   128x64: the stall (0,0,64x64), then 16x16 signs: closed (64,0), back soon (80,0), sold out (96,0)
##   art/ui/bubble_icons.png          160x16: 16x16 frames: purchase, closed, sold out, back soon, farm plot, beehive, mushroom log, campfire, coop, needs-an-object
##   art/ui/book_icon_market_stall.png  the stall's bookmark icon (same size as book_icon_main.png)
##   art/characters/spr_Dirk.png      a copy of spr_Barry.png (Dirk's placeholder sheet)
## Run: godot --headless --path . --script res://tools/make_stall_placeholders.gd   (then --import)


func _init() -> void:
	if not FileAccess.file_exists("res://art/buildings/market_stall.png"):
		_stall()
	var bub := Image.load_from_file(ProjectSettings.globalize_path("res://art/ui/bubble_icons.png")) if FileAccess.file_exists("res://art/ui/bubble_icons.png") else null
	if bub == null:
		_bubbles()
	elif bub.get_width() < 160:  # the Phase 6 work-object icons are missing: widen the atlas, keeping the first 4 frames as they are
		_bubbles(bub)
	if not FileAccess.file_exists("res://art/ui/book_icon_market_stall.png"):
		var main := load("res://art/ui/book_icon_main.png") as Texture2D
		var sz := main.get_size() if main != null else Vector2(16, 16)
		var im := Image.create(int(sz.x), int(sz.y), false, Image.FORMAT_RGBA8)
		im.fill(Color(0, 0, 0, 0))
		_rect(im, 2, 5, int(sz.x) - 4, 3, Color("c0503a"))
		_rect(im, 2, 8, int(sz.x) - 4, int(sz.y) - 11, Color("c9a26b"))
		im.save_png("res://art/ui/book_icon_market_stall.png")
	if not FileAccess.file_exists("res://art/characters/spr_Dirk.png"):
		DirAccess.copy_absolute(ProjectSettings.globalize_path("res://art/characters/spr_Barry.png"), ProjectSettings.globalize_path("res://art/characters/spr_Dirk.png"))
	print("stall placeholders written")
	quit()


func _stall() -> void:
	var im := Image.create(128, 64, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	var wood := Color("8a5a2b")
	var ink := Color("3d2b1a")
	var red := Color("c0503a")
	var cream := Color("f0e3c8")
	_rect(im, 6, 26, 3, 24, wood)  # posts
	_rect(im, 55, 26, 3, 24, wood)
	_rect(im, 6, 36, 52, 14, wood.lightened(0.1))  # counter front
	_rect(im, 4, 34, 56, 3, wood.darkened(0.2))  # counter top
	for i in 7:  # striped awning
		_rect(im, 3 + i * 8, 14, 8, 11, red if i % 2 == 0 else cream)
	_rect(im, 3, 25, 58, 2, ink)
	_rect(im, 3, 13, 58, 1, ink)
	_rect(im, 14, 38, 8, 6, Color("d9a441"))  # goods on the counter
	_rect(im, 28, 38, 8, 6, Color("7aa84a"))
	_rect(im, 42, 38, 8, 6, Color("d9a441"))
	_sign(im, 64, Color("c0503a"))
	_sign(im, 80, Color("d9a441"))
	_sign(im, 96, Color("8f8f98"))
	im.save_png("res://art/buildings/market_stall.png")


func _sign(im: Image, x: int, c: Color) -> void:
	_rect(im, x + 2, 3, 12, 8, Color("3d2b1a"))
	_rect(im, x + 3, 4, 10, 6, c)
	_rect(im, x + 7, 11, 2, 4, Color("3d2b1a"))


## 160x16: ten 16x16 frames: purchase, closed, sold out, back soon, then the work-object icons farm plot, beehive, mushroom log, campfire, coop
## and a generic "needs an object". `keep` = an existing 64 px atlas whose first four frames are kept as they are.
func _bubbles(keep: Image = null) -> void:
	var im := Image.create(160, 16, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	var first := 0
	if keep != null:
		im.blit_rect(keep, Rect2i(0, 0, mini(keep.get_width(), 64), 16), Vector2i(0, 0))
		first = 4
	for i in range(first, 10):
		_rect(im, i * 16 + 1, 1, 14, 11, Color("3d2b1a"))
		_rect(im, i * 16 + 2, 2, 12, 9, Color("fff8e6"))
		_rect(im, i * 16 + 6, 12, 3, 2, Color("3d2b1a"))
	if keep == null:
		_rect(im, 6, 4, 4, 5, Color("d9a441"))  # purchase: a coin
		_rect(im, 16 + 4, 5, 8, 3, Color("c0503a"))  # closed: a bar
		_rect(im, 32 + 4, 7, 8, 3, Color("8f8f98"))  # sold out: an empty basket
		_rect(im, 32 + 4, 4, 1, 3, Color("8f8f98"))
		_rect(im, 32 + 11, 4, 1, 3, Color("8f8f98"))
		_rect(im, 48 + 7, 3, 2, 4, Color("d9a441"))  # back soon: a clock hand
		_rect(im, 48 + 7, 6, 4, 2, Color("d9a441"))
	_rect(im, 64 + 4, 5, 8, 4, Color("7a4a24"))  # farm plot: a brown bed with a sprout
	_rect(im, 64 + 7, 3, 2, 3, Color("3f8f3f"))
	_rect(im, 80 + 5, 4, 6, 5, Color("d9a441"))  # beehive: a yellow box
	_rect(im, 80 + 7, 6, 2, 2, Color("3d2b1a"))
	_rect(im, 96 + 4, 6, 8, 3, Color("8a5a2b"))  # mushroom log: a log with a cap
	_rect(im, 96 + 6, 3, 4, 3, Color("c0503a"))
	_rect(im, 112 + 6, 6, 4, 3, Color("8f8f98"))  # campfire: stones and a flame
	_rect(im, 112 + 7, 3, 2, 3, Color("e8742a"))
	_rect(im, 128 + 4, 5, 8, 4, Color("f0e3c8"))  # coop: a pale house
	_rect(im, 128 + 6, 3, 4, 2, Color("c0503a"))
	_rect(im, 144 + 7, 3, 2, 4, Color("3d2b1a"))  # needs an object: a "!"
	_rect(im, 144 + 7, 8, 2, 2, Color("3d2b1a"))
	im.save_png("res://art/ui/bubble_icons.png")


func _rect(im: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			if xx >= 0 and yy >= 0 and xx < im.get_width() and yy < im.get_height():
				im.set_pixel(xx, yy, c)
