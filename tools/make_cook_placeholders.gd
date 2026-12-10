extends Node
## Draws the PLACEHOLDER pixel art for the cook job: the character sheet ("cook"), the campfire base (16x16), the flame animation
## for the COOKING state (4 frames of 16x32) and the pan prop. Re-run it any time; replace the PNGs with real art, keep the layouts
## and edit the frame size / count in art/sprites_custom.json if the new flame differs (ART_GUIDE.md, "Cook and campfire").
## Run: godot --headless --path . res://tools/make_cook_placeholders.tscn
## Writes into art/ only; touches no save file.

const SKIN := Color(0.95, 0.80, 0.65)
const APRON := Color(0.95, 0.94, 0.90)
const APRON_D := Color(0.78, 0.76, 0.70)
const SHIRT := Color(0.80, 0.42, 0.22)
const SHIRT_D := Color(0.62, 0.30, 0.15)
const HAT := Color(0.98, 0.98, 0.96)
const LEG := Color(0.30, 0.24, 0.20)
const OUT := Color(0.18, 0.13, 0.10)
const STONE := Color(0.55, 0.55, 0.58)
const STONE_L := Color(0.72, 0.72, 0.75)
const LOG := Color(0.40, 0.27, 0.15)
const LOG_L := Color(0.52, 0.36, 0.20)
const EMBER := Color(0.88, 0.28, 0.12)


func _ready() -> void:
	_fire()
	_flames()
	_pan()
	print("cook placeholders written")
	get_tree().quit()


func _save(img: Image, path: String) -> void:
	var p := ProjectSettings.globalize_path("res://" + path)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	img.save_png(p)


func _new(w: int, h: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img


func _r(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			if xx >= 0 and yy >= 0 and xx < img.get_width() and yy < img.get_height():
				img.set_pixel(xx, yy, c if c.a >= 1.0 else img.get_pixel(xx, yy).blend(c))


# ------------------------------------------------------------------ the character: 128x64, 8 columns of 16x16
# frames: idle 0-3, walk 4-15, work 16-19, rest 20-21, sleep 22-23, react 24-25 (pivot (8, 15) = the feet)

func _fire() -> void:
	var img := _new(16, 16)
	_r(img, 2, 11, 12, 3, Color(0, 0, 0, 0.2))  # ground shadow
	for p in [[2, 9], [4, 11], [7, 12], [10, 11], [12, 9], [3, 7], [11, 7], [5, 6], [9, 6]]:  # a ring of stones
		_r(img, int(p[0]), int(p[1]), 2, 2, STONE)
		_r(img, int(p[0]), int(p[1]), 2, 1, STONE_L)
	for i in 6:  # two crossed logs
		_r(img, 4 + i, 9 - (i / 2), 2, 2, LOG if i % 2 == 0 else LOG_L)
		_r(img, 10 - i, 9 - (i / 2), 2, 2, LOG_L if i % 2 == 0 else LOG)
	_r(img, 6, 9, 4, 1, EMBER)  # embers between the logs
	_r(img, 7, 8, 2, 1, Color(1.0, 0.6, 0.2))
	_save(img, "art/worksites/campfire.png")


# ------------------------------------------------------------------ flames: 64x32 = 4 frames of 16x32, pivot (8, 28)
# The base of the flame sits at y = 24-27 (just above the pivot); the tongues flicker taller and shorter from frame to frame.

func _flames() -> void:
	var img := _new(64, 32)
	var heights := [[11, 15, 9], [13, 12, 10], [9, 16, 12], [12, 13, 8]]
	for f in 4:
		var ox := f * 16
		for i in 3:
			var cx := ox + 5 + i * 3
			var h: int = heights[f][i]
			for y in range(h):
				var w := 3 if y < h / 2 else (2 if y < h * 3 / 4 else 1)
				var yy := 27 - y
				_r(img, cx - w / 2, yy, w, 1, Color(0.95, 0.42, 0.10))
				if y < h * 2 / 3 and w >= 2:
					_r(img, cx - (w - 1) / 2, yy, w - 1, 1, Color(1.0, 0.82, 0.28))
		_r(img, ox + 4, 26, 8, 2, Color(1.0, 0.7, 0.2, 0.6))  # the bright base
		if f % 2 == 0:
			_r(img, ox + 6 + f, 10 + f, 1, 1, Color(1.0, 0.75, 0.3))  # a spark
	_save(img, "art/worksites/campfire_flames.png")


# ------------------------------------------------------------------ pan prop: 16x16, pivot (8, 15) bottom centre

func _pan() -> void:
	var img := _new(16, 16)
	_r(img, 4, 10, 6, 4, Color(0.30, 0.30, 0.33))  # the pan
	_r(img, 4, 10, 6, 1, Color(0.5, 0.5, 0.55))
	_r(img, 10, 11, 4, 1, LOG)  # the handle
	_r(img, 5, 8, 3, 2, Color(0.85, 0.6, 0.3))  # something in it
	_save(img, "art/props/pan.png")
