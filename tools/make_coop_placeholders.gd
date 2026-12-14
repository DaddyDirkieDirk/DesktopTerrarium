extends Node
## Draws the PLACEHOLDER pixel art for the egg collector job: the collector's character sheet ("eggcollector") and the chicken sheet (16x16 frames).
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
