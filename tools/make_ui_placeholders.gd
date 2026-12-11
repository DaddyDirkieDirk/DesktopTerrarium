extends SceneTree
## Draws the PLACEHOLDER book art into res://art/ui (replace any file with your own art of the same size: nothing else changes):
## book_panel.png 48x48 (9-slice, 8 px corners), book_button.png / book_button_pressed.png 24x16 (9-slice, 4 px), bookmark_tab.png 24x16,
## book_arrow_left.png / book_arrow_right.png 8x8, coin.png 8x8, book_icon_main.png 16x16 (one bookmark icon per building).
## Run: godot --headless --path . --script res://tools/make_ui_placeholders.gd   (then --import)

const PAPER := Color("e8d9b5")
const PAPER_DARK := Color("d2bf94")
const INK := Color("3d2b1a")
const LEATHER := Color("7a4a2a")
const GOLD := Color("f0c040")
const GOLD_DARK := Color("b08020")


func _init() -> void:
	_panel()
	_button("book_button.png", PAPER_DARK, PAPER)
	_button("book_button_pressed.png", PAPER, PAPER_DARK)
	_tab()
	_arrow("book_arrow_left.png", true)
	_arrow("book_arrow_right.png", false)
	_coin()
	_icon_main()
	print("UI placeholders written to res://art/ui")
	quit()


func _img(w: int, h: int) -> Image:
	var im := Image.create(w, h, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	return im


func _save(im: Image, name: String) -> void:
	im.save_png("res://art/ui/" + name)


func _frame(im: Image, outer: Color, fill: Color, rim: Color) -> void:
	var w := im.get_width()
	var h := im.get_height()
	for y in h:
		for x in w:
			var edge := mini(mini(x, w - 1 - x), mini(y, h - 1 - y))
			if edge == 0:
				if not ((x == 0 or x == w - 1) and (y == 0 or y == h - 1)):
					im.set_pixel(x, y, outer)
			elif edge == 1:
				im.set_pixel(x, y, rim)
			else:
				im.set_pixel(x, y, fill)


func _panel() -> void:
	var im := _img(48, 48)
	_frame(im, INK, PAPER, LEATHER)
	for y in range(2, 46):
		for x in range(2, 46):
			if mini(mini(x - 2, 45 - x), mini(y - 2, 45 - y)) == 0:
				im.set_pixel(x, y, PAPER_DARK)
	_save(im, "book_panel.png")


func _button(name: String, fill: Color, rim: Color) -> void:
	var im := _img(24, 16)
	_frame(im, INK, fill, rim)
	_save(im, name)


func _tab() -> void:
	var im := _img(24, 16)
	_frame(im, INK, LEATHER, LEATHER.lightened(0.25))
	_save(im, "bookmark_tab.png")


func _arrow(name: String, left: bool) -> void:
	var im := _img(8, 8)
	for i in 4:
		for y in range(i, 8 - i):
			var x := (3 - i) if left else (4 + i)
			im.set_pixel(clampi(x, 0, 7), y, INK)
	_save(im, name)


func _coin() -> void:
	var im := _img(8, 8)
	for y in 8:
		for x in 8:
			var d := Vector2(x - 3.5, y - 3.5).length()
			if d < 3.3:
				im.set_pixel(x, y, GOLD if d < 2.5 else GOLD_DARK)
	im.set_pixel(3, 3, GOLD_DARK)
	im.set_pixel(4, 4, GOLD_DARK)
	_save(im, "coin.png")


func _icon_main() -> void:
	var im := _img(16, 16)
	for y in range(8, 15):  # a little house
		for x in range(3, 13):
			im.set_pixel(x, y, PAPER)
	for i in 7:
		for x in range(8 - i - 1, 8 + i + 1):
			if x >= 1 and x < 15:
				im.set_pixel(x, 7 - i + 1, LEATHER.lightened(0.2))
	for y in range(10, 15):
		for x in range(7, 10):
			im.set_pixel(x, y, INK)
	_save(im, "book_icon_main.png")
