extends Node
## Draws the PLACEHOLDER pixel art for the egg collector job: the collector's character sheet ("eggcollector"), the coop (3 frames
## of 32x32: night / day empty / day with eggs), the egg overlay (3 levels of 16x16) and the chicken sheet (16x16 frames).
## Re-run it any time; replace the PNGs with real art, keep the layouts and edit the frame sizes / counts in art/sprites_custom.json
## (ART_GUIDE.md, "Coop and chickens").
## Run: godot --headless --path . res://tools/make_coop_placeholders.tscn
## Writes into art/ only; touches no save file.

const SKIN := Color(0.95, 0.80, 0.65)
const SHIRT := Color(0.45, 0.62, 0.35)
const SHIRT_D := Color(0.32, 0.46, 0.25)
const HAT := Color(0.90, 0.78, 0.40)
const LEG := Color(0.30, 0.24, 0.20)
const OUT := Color(0.18, 0.13, 0.10)
const WOOD := Color(0.60, 0.42, 0.24)
const WOOD_D := Color(0.42, 0.28, 0.15)
const WOOD_L := Color(0.74, 0.55, 0.32)
const ROOF := Color(0.72, 0.30, 0.22)
const ROOF_D := Color(0.52, 0.20, 0.15)
const STRAW := Color(0.92, 0.80, 0.42)
const EGG := Color(0.98, 0.95, 0.88)
const EGG_D := Color(0.82, 0.74, 0.62)
const HEN := Color(0.96, 0.94, 0.90)
const HEN_D := Color(0.78, 0.72, 0.64)
const COMB := Color(0.85, 0.20, 0.18)
const BEAK := Color(0.95, 0.70, 0.20)


func _ready() -> void:
	_character()
	_coop()
	_eggs()
	_chicken()
	print("coop placeholders written")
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


# ------------------------------------------------------------------ the collector: 128x64, 8 columns of 16x16
# frames: idle 0-3, walk 4-15, work 16-19, rest 20-21, sleep 22-23, react 24-25 (pivot (8, 15) = the feet)

func _character() -> void:
	var img := _new(128, 64)
	var n := 0
	for pose in [["idle", 4], ["walk", 12], ["work", 4], ["rest", 2], ["sleep", 2], ["react", 2]]:
		for f in int(pose[1]):
			_person(img, (n % 8) * 16, (n / 8) * 16, str(pose[0]), f)
			n += 1
	_save(img, "art/characters/eggcollector/eggcollector_placeholder.png")


func _person(img: Image, ox: int, oy: int, pose: String, f: int) -> void:
	var dy := 1 if (pose == "idle" or pose == "walk") and f % 2 == 1 else 0
	if pose == "react" and f == 1:
		dy = -2
	if pose == "sleep":
		_r(img, ox + 2, oy + 12, 10, 3, SHIRT)
		_r(img, ox + 2, oy + 14, 10, 1, SHIRT_D)
		_r(img, ox + 11, oy + 11, 3, 4, SKIN)
		_r(img, ox + 10, oy + 9, 4, 2, HAT)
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
	_r(img, ox + 5, oy + top + 6, 6, 5, SHIRT)
	var up := pose == "react" or pose == "work"
	var arm := -3 + (f % 2) if pose == "work" else (-2 if pose == "react" else 3)  # reaches into the nest and back
	_r(img, ox + 4, oy + top + 6 + (0 if not up else arm), 1, 3 if up else 4, SHIRT_D)
	_r(img, ox + 11, oy + top + 6 + (0 if not up else arm), 1, 3 if up else 4, SHIRT_D)
	_r(img, ox + 6, oy + top + 3, 4, 3, SKIN)
	_r(img, ox + 7, oy + top + 4, 1, 1, OUT)
	_r(img, ox + 9, oy + top + 4, 1, 1, OUT)
	# A straw hat with a wide brim.
	_r(img, ox + 4, oy + top + 2, 8, 1, HAT)
	_r(img, ox + 6, oy + top, 4, 2, HAT)


# ------------------------------------------------------------------ coop: 96x32 = 3 frames of 32x32, pivot (16, 24), anchor (16, 32)
# frame 0 NIGHT (door shut), 1 DAY_EMPTY (door open), 2 DAY_EGGS_READY (door open, a flag/straw sticks out)

func _coop() -> void:
	var img := _new(96, 32)
	for f in 3:
		var ox := f * 16 * 2
		_r(img, ox + 3, oy_shadow(), 26, 4, Color(0, 0, 0, 0.18))  # ground shadow
		_r(img, ox + 5, 13, 22, 13, WOOD)  # the walls
		_r(img, ox + 5, 13, 22, 1, WOOD_L)
		for x in range(7, 27, 4):
			_r(img, ox + x, 14, 1, 12, WOOD_D)  # planks
		_r(img, ox + 3, 8, 26, 5, ROOF)  # the roof
		_r(img, ox + 5, 5, 22, 3, ROOF)
		_r(img, ox + 7, 3, 18, 2, ROOF)
		_r(img, ox + 3, 12, 26, 1, ROOF_D)
		_r(img, ox + 5, 7, 22, 1, ROOF_D)
		# The little door (pop hole) with a ramp.
		if f == 0:
			_r(img, ox + 13, 18, 6, 8, WOOD_D)  # shut
			_r(img, ox + 13, 18, 6, 1, WOOD_L)
		else:
			_r(img, ox + 13, 18, 6, 8, OUT)  # open
			_r(img, ox + 12, 26, 8, 2, WOOD_L)  # ramp
		if f == 2:
			_r(img, ox + 23, 20, 4, 1, STRAW)  # straw poking out of the nest box
			_r(img, ox + 24, 19, 2, 1, STRAW)
			_r(img, ox + 27, 10, 1, 6, OUT)  # a small flag: eggs are ready
			_r(img, ox + 28, 10, 3, 2, COMB)
	_save(img, "art/worksites/coop.png")


func oy_shadow() -> int:
	return 24


# ------------------------------------------------------------------ eggs overlay: 48x16 = 3 levels of 16x16 (1, 2, 3 groups of eggs)
# Drawn at egg_offset from the footprint centre; keep the eggs in the lower part so they lie in front of the coop.

func _eggs() -> void:
	var img := _new(48, 16)
	var spots := [[6, 10], [3, 12], [9, 12]]
	for level in 3:
		var ox := level * 16
		for i in level + 1:
			var x: int = int(spots[i][0])
			var y: int = int(spots[i][1])
			_r(img, ox + x, y, 3, 3, EGG)
			_r(img, ox + x, y + 2, 3, 1, EGG_D)
	_save(img, "art/worksites/coop_eggs.png")


# ------------------------------------------------------------------ chicken: 128x32 (8 columns, 2 rows of 16x16)
# frames: idle 0-1, walk 2-5, peck 6-7, react 8-9 (pivot (8, 15) = the feet)

func _chicken() -> void:
	var img := _new(128, 32)
	var n := 0
	for pose in [["idle", 2], ["walk", 4], ["peck", 2], ["react", 2]]:
		for f in int(pose[1]):
			_hen(img, (n % 8) * 16, (n / 8) * 16, str(pose[0]), f)
			n += 1
	_save(img, "art/creatures/chicken_placeholder.png")


func _hen(img: Image, ox: int, oy: int, pose: String, f: int) -> void:
	var bob := 1 if pose == "walk" and f % 2 == 1 else 0
	var hop := -3 if pose == "react" and f == 1 else 0
	var y := oy + hop
	_r(img, ox + 4, y + 8 + bob, 8, 5, HEN)  # body
	_r(img, ox + 4, y + 11 + bob, 8, 2, HEN_D)
	_r(img, ox + 2, y + 7 + bob, 3, 3, HEN_D)  # tail
	# head (down at the ground when pecking)
	var hy := y + (11 if pose == "peck" and f == 1 else 5) + bob
	var hx := ox + (12 if pose == "peck" else 11)
	_r(img, hx - 1, hy, 3, 3, HEN)
	_r(img, hx, hy - 1, 1, 1, COMB)
	_r(img, hx + 2, hy + 1, 1, 1, BEAK)
	_r(img, hx, hy + 1, 1, 1, OUT)
	# legs
	var a := 1 if pose == "walk" and f % 2 == 0 else 0
	_r(img, ox + 6 - a, y + 13, 1, 2, BEAK)
	_r(img, ox + 9 + a, y + 13, 1, 2, BEAK)
	if pose == "react":  # wings up
		_r(img, ox + 4, y + 6, 2, 3, HEN)
		_r(img, ox + 10, y + 6, 2, 3, HEN)
