extends Node
## Draws the PLACEHOLDER pixel art for the beekeeper job: the character sheet, the hive box (2 states), the bee overlay and the
## smoker prop. Re-run it any time; replace the PNGs with real art and keep the sheet layout (ART_GUIDE.md, "Beekeeper").
## Run: godot --headless --path . res://tools/make_beekeeper_placeholders.tscn
## Writes into art/ only; touches no save file.

const SKIN := Color(0.95, 0.80, 0.65)
const HAT := Color(0.86, 0.74, 0.42)
const VEIL := Color(0.95, 0.95, 0.9, 0.55)
const SUIT := Color(0.98, 0.84, 0.30)
const SUIT_D := Color(0.78, 0.62, 0.18)
const LEG := Color(0.35, 0.25, 0.18)
const OUT := Color(0.18, 0.13, 0.10)
const WOOD := Color(0.72, 0.52, 0.30)
const WOOD_D := Color(0.50, 0.34, 0.18)
const ROOF := Color(0.80, 0.30, 0.22)
const HONEY := Color(1.0, 0.78, 0.15)
const BEE := Color(1.0, 0.85, 0.15)


func _ready() -> void:
	_character()
	_hive()
	_bees()
	_smoker()
	print("beekeeper placeholders written")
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
				var old := img.get_pixel(xx, yy)
				img.set_pixel(xx, yy, c if c.a >= 1.0 else old.blend(c))


# ------------------------------------------------------------------ the character: 128x64, 8 columns of 16x16
# frames: idle 0-3, walk 4-15, work 16-19, rest 20-21, sleep 22-23, react 24-25 (pivot (8, 15) = the feet)

func _character() -> void:
	var img := _new(128, 64)
	var poses := [["idle", 4], ["walk", 12], ["work", 4], ["rest", 2], ["sleep", 2], ["react", 2]]
	var n := 0
	for pose in poses:
		for f in int(pose[1]):
			_person(img, (n % 8) * 16, (n / 8) * 16, str(pose[0]), f)
			n += 1
	_save(img, "art/characters/beekeeper/beekeeper_placeholder.png")


func _person(img: Image, ox: int, oy: int, pose: String, f: int) -> void:
	var dy := 0  # whole-body lift
	var lean := 0
	match pose:
		"idle":
			dy = 1 if f % 2 == 1 else 0
		"walk":
			dy = 1 if f % 2 == 1 else 0
		"react":
			dy = -2 if f == 1 else 0
	if pose == "sleep":
		# Lying down: body along the ground, a small "z" above the head.
		_r(img, ox + 2, oy + 12, 10, 3, SUIT)
		_r(img, ox + 2, oy + 14, 10, 1, SUIT_D)
		_r(img, ox + 11, oy + 11, 3, 4, SKIN)
		_r(img, ox + 10, oy + 10, 5, 2, HAT)
		_r(img, ox + 1, oy + 12, 2, 3, LEG)
		var zy := 7 - f * 2
		_r(img, ox + 12, oy + zy, 2, 1, Color.WHITE)
		_r(img, ox + 13, oy + zy + 1, 1, 1, Color.WHITE)
		_r(img, ox + 12, oy + zy + 2, 2, 1, Color.WHITE)
		return
	var sit := 3 if pose == "rest" else 0
	var top := 2 + dy + sit
	# legs
	if pose == "rest":
		_r(img, ox + 4, oy + 13, 8, 2, LEG)  # legs stretched forward
	else:
		var a := 0
		if pose == "walk":
			a = [0, 1, 2, 1, 0, -1, -2, -1, 0, 1, 2, 1][f] if f < 12 else 0
		_r(img, ox + 6 - a, oy + 12 + dy, 2, 3 - dy, LEG)
		_r(img, ox + 8 + a, oy + 12 + dy, 2, 3 - dy, LEG)
	# body and arms
	_r(img, ox + 5, oy + top + 6, 6, 5, SUIT)
	_r(img, ox + 5, oy + top + 10, 6, 1, SUIT_D)
	var arm_l := 3
	var arm_r := 3
	if pose == "react":
		arm_l = -2
		arm_r = -2
	if pose == "work":
		arm_r = -3 + (f % 2)  # the smoker hand goes up and down
	_r(img, ox + 4, oy + top + 6 + (0 if arm_l > 0 else arm_l), 1, 4 if arm_l > 0 else 3, SUIT_D)
	_r(img, ox + 11, oy + top + 6 + (0 if arm_r > 0 else arm_r), 1, 4 if arm_r > 0 else 3, SUIT_D)
	# head, veil and hat
	_r(img, ox + 6, oy + top + 2, 4, 4, SKIN)
	_r(img, ox + 5, oy + top + 2, 6, 4, VEIL)
	_r(img, ox + 7, oy + top + 3, 1, 1, OUT)
	_r(img, ox + 9, oy + top + 3, 1, 1, OUT)
	_r(img, ox + 3, oy + top + 1, 10, 1, HAT)  # brim
	_r(img, ox + 5, oy + top - 1, 6, 2, HAT)  # crown
	if pose == "work":
		# A puff of smoke from the smoker held up on the right.
		_r(img, ox + 12, oy + top + 2 - f, 2, 2, Color(0.85, 0.85, 0.85, 0.7))


# ------------------------------------------------------------------ hive: 32x16 = 2 frames of 16x16 (normal, honey ready)
# pivot (8, 12) = the box's foot on the ground

func _hive() -> void:
	var img := _new(32, 16)
	for f in 2:
		var ox := f * 16
		_r(img, ox + 3, oy_shadow(), 10, 2, Color(0, 0, 0, 0.22))  # ground shadow
		_r(img, ox + 4, 6, 8, 6, WOOD)
		_r(img, ox + 4, 6, 1, 6, WOOD_D)
		_r(img, ox + 4, 9, 8, 1, WOOD_D)
		_r(img, ox + 3, 4, 10, 2, ROOF)
		_r(img, ox + 4, 3, 8, 1, ROOF.darkened(0.2))
		_r(img, ox + 7, 10, 2, 1, OUT)  # entrance
		if f == 1:
			_r(img, ox + 5, 6, 1, 3, HONEY)  # honey ready: drips and a glow at the roof edge
			_r(img, ox + 10, 6, 1, 2, HONEY)
			_r(img, ox + 6, 2, 4, 1, Color(1.0, 0.9, 0.4, 0.7))
	_save(img, "art/worksites/beehive.png")


func oy_shadow() -> int:
	return 11


# ------------------------------------------------------------------ bees: 64x16 = 4 frames of 16x16, three bees bobbing

func _bees() -> void:
	var img := _new(64, 16)
	for f in 4:
		var ox := f * 16
		for i in 3:
			var ph := (float(f) + i * 1.3) * TAU / 4.0
			var x := 8 + int(round(cos(ph) * (4.0 + i)))
			var y := 5 + i * 2 + int(round(sin(ph * 2.0)))
			_r(img, ox + x, y, 2, 1, BEE)
			_r(img, ox + x, y + 1, 1, 1, OUT)
			_r(img, ox + x + 1, y - 1, 1, 1, Color(1, 1, 1, 0.8))  # a wing
	_save(img, "art/worksites/beehive_bees.png")


# ------------------------------------------------------------------ smoker prop: 16x16, pivot (8, 15) bottom centre

func _smoker() -> void:
	var img := _new(16, 16)
	_r(img, 6, 10, 5, 5, Color(0.55, 0.55, 0.58))
	_r(img, 6, 10, 5, 1, Color(0.72, 0.72, 0.75))
	_r(img, 11, 11, 3, 1, Color(0.4, 0.4, 0.42))  # spout
	_r(img, 5, 12, 1, 3, WOOD_D)  # bellows
	_r(img, 12, 8, 2, 2, Color(0.85, 0.85, 0.85, 0.7))
	_save(img, "art/props/smoker.png")
