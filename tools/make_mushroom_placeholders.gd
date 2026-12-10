extends Node
## Draws the PLACEHOLDER pixel art for the mushroom grower job: the character sheet ("mushroomer"), the log in both orientations
## (32x32 each), the mushroom stage overlay (4 frames of 16x16) and the basket prop. Re-run it any time; replace the PNGs with real
## art and keep the layouts (ART_GUIDE.md, "Mushroom grower").
## Run: godot --headless --path . res://tools/make_mushroom_placeholders.tscn
## Writes into art/ only; touches no save file.

const SKIN := Color(0.95, 0.80, 0.65)
const CAP := Color(0.78, 0.30, 0.28)
const CAP_D := Color(0.58, 0.20, 0.20)
const CLOAK := Color(0.38, 0.30, 0.55)
const CLOAK_D := Color(0.26, 0.20, 0.40)
const LEG := Color(0.25, 0.20, 0.18)
const OUT := Color(0.18, 0.13, 0.10)
const BARK := Color(0.45, 0.30, 0.17)
const BARK_L := Color(0.60, 0.42, 0.25)
const CUT := Color(0.74, 0.58, 0.38)
const STEM := Color(0.93, 0.92, 0.85)
const WICKER := Color(0.72, 0.55, 0.30)


func _ready() -> void:
	_character()
	_logs()
	_stages()
	_basket()
	print("mushroom placeholders written")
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

func _character() -> void:
	var img := _new(128, 64)
	var n := 0
	for pose in [["idle", 4], ["walk", 12], ["work", 4], ["rest", 2], ["sleep", 2], ["react", 2]]:
		for f in int(pose[1]):
			_person(img, (n % 8) * 16, (n / 8) * 16, str(pose[0]), f)
			n += 1
	_save(img, "art/characters/mushroomer/mushroomer_placeholder.png")


func _person(img: Image, ox: int, oy: int, pose: String, f: int) -> void:
	var dy := 1 if (pose == "idle" or pose == "walk") and f % 2 == 1 else 0
	if pose == "react" and f == 1:
		dy = -2
	if pose == "sleep":
		_r(img, ox + 2, oy + 12, 10, 3, CLOAK)
		_r(img, ox + 2, oy + 14, 10, 1, CLOAK_D)
		_r(img, ox + 11, oy + 11, 3, 4, SKIN)
		_r(img, ox + 10, oy + 9, 5, 3, CAP)
		var zy := 7 - f * 2
		_r(img, ox + 12, oy + zy, 2, 1, Color.WHITE)
		_r(img, ox + 13, oy + zy + 1, 1, 1, Color.WHITE)
		_r(img, ox + 12, oy + zy + 2, 2, 1, Color.WHITE)
		return
	var sit := 3 if pose == "rest" else 0
	var top := 2 + dy + sit
	if pose == "rest":
		_r(img, ox + 4, oy + 13, 8, 2, LEG)
	else:
		var a := 0
		if pose == "walk":
			a = [0, 1, 2, 1, 0, -1, -2, -1, 0, 1, 2, 1][f]
		_r(img, ox + 6 - a, oy + 12 + dy, 2, 3 - dy, LEG)
		_r(img, ox + 8 + a, oy + 12 + dy, 2, 3 - dy, LEG)
	_r(img, ox + 5, oy + top + 6, 6, 5, CLOAK)
	_r(img, ox + 5, oy + top + 10, 6, 1, CLOAK_D)
	var up := pose == "react" or pose == "work"
	var arm := -3 + (f % 2) if pose == "work" else (-2 if pose == "react" else 3)
	_r(img, ox + 4, oy + top + 6 + (0 if not up else arm), 1, 3 if up else 4, CLOAK_D)
	_r(img, ox + 11, oy + top + 6 + (0 if not up else arm), 1, 3 if up else 4, CLOAK_D)
	_r(img, ox + 6, oy + top + 3, 4, 3, SKIN)
	_r(img, ox + 7, oy + top + 4, 1, 1, OUT)
	_r(img, ox + 9, oy + top + 4, 1, 1, OUT)
	# A red toadstool-cap hat with two pale spots.
	_r(img, ox + 4, oy + top + 1, 8, 2, CAP)
	_r(img, ox + 5, oy + top - 1, 6, 2, CAP)
	_r(img, ox + 4, oy + top + 2, 8, 1, CAP_D)
	_r(img, ox + 6, oy + top, 1, 1, Color.WHITE)
	_r(img, ox + 9, oy + top + 1, 1, 1, Color.WHITE)


# ------------------------------------------------------------------ the log: 32x32 per orientation, pivot (16, 26)
# worksites.mushroom_log.h lies along the down-right diagonal (2x1 footprint), .v along the down-left one (1x2).

func _logs() -> void:
	for o in 2:
		var img := _new(32, 32)
		var dir := 1 if o == 0 else -1
		# the centre line of the log runs +-8 px across and +-4 px down from the pivot (16, 26): tile centres at +-4 / +-2
		for t in range(-12, 13):
			var x := 16 + int(round(t * dir * 0.9))
			var y := 24 + int(round(t * 0.45))
			_r(img, x - 2, y - 1, 5, 5, BARK)
			_r(img, x - 2, y - 1, 5, 1, BARK_L)
			_r(img, x - 2, y + 3, 5, 1, BARK.darkened(0.25))
		# the two cut ends
		for end: int in [-12, 12]:
			var x := 16 + int(round(end * dir * 0.9))
			var y := 24 + int(round(end * 0.45))
			_r(img, x - 2, y - 2, 4, 5, CUT)
			_r(img, x - 1, y - 1, 2, 3, CUT.darkened(0.2))
		_save(img, "art/worksites/mushroom_log_%s.png" % ("h" if o == 0 else "v"))


# ------------------------------------------------------------------ stages: 64x16 = 4 frames of 16x16, pivot (8, 12) = the tile's base
# 0 spores, 1 sprouts, 2 growing, 3 grown (picking time)

func _stages() -> void:
	var img := _new(64, 16)
	for s in 4:
		var ox := s * 16
		for dx: int in [-4, 0, 4]:
			var x := ox + 8 + dx
			match s:
				0:
					_r(img, x, 11, 1, 1, STEM)
				1:
					_r(img, x, 9, 1, 3, STEM)
				2:
					_r(img, x, 8, 1, 4, STEM)
					_r(img, x - 1, 7, 3, 1, Color(0.85, 0.80, 0.70))
				3:
					_r(img, x, 7, 1, 5, STEM)
					_r(img, x - 2, 5, 5, 2, Color(0.92, 0.62, 0.35))
					_r(img, x - 1, 4, 3, 1, Color(0.98, 0.72, 0.42))
	_save(img, "art/worksites/mushroom_log_stages.png")


# ------------------------------------------------------------------ basket prop: 16x16, pivot (8, 15) bottom centre

func _basket() -> void:
	var img := _new(16, 16)
	_r(img, 4, 10, 8, 5, WICKER)
	_r(img, 4, 10, 8, 1, WICKER.lightened(0.2))
	_r(img, 4, 12, 8, 1, WICKER.darkened(0.2))
	_r(img, 5, 7, 1, 4, WICKER.darkened(0.1))  # handle
	_r(img, 10, 7, 1, 4, WICKER.darkened(0.1))
	_r(img, 5, 6, 6, 1, WICKER.darkened(0.1))
	_save(img, "art/props/basket.png")
