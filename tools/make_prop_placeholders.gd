extends Node
## Draws PLACEHOLDER 16x16 props for the new activities: instrument, sketchbook, seed_bucket and hammer (the builder's, not wired to a job yet).
## Never overwrites a file that already exists (so real art is safe). Register in art/sprites_custom.json ("props.<id>").
## Run: godot --headless --path . res://tools/make_prop_placeholders.tscn

const OUT := Color(0.18, 0.13, 0.10)
const WOOD := Color(0.55, 0.36, 0.18)
const WOOD_L := Color(0.72, 0.5, 0.27)
const PAPER := Color(0.95, 0.93, 0.85)
const METAL := Color(0.6, 0.62, 0.66)
const SEED := Color(0.9, 0.78, 0.3)


func _ready() -> void:
	_instrument()
	_sketchbook()
	_seed_bucket()
	_hammer()
	print("prop placeholders written (existing files kept)")
	get_tree().quit()


func _new() -> Image:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img


func _r(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			img.set_pixel(xx, yy, c)


func _save(img: Image, name: String) -> void:
	var p := ProjectSettings.globalize_path("res://art/props/%s.png" % name)
	if FileAccess.file_exists(p):
		return
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	img.save_png(p)


func _instrument() -> void:  # a small guitar-like shape
	var i := _new()
	_r(i, 3, 9, 5, 5, WOOD)
	_r(i, 4, 10, 3, 3, WOOD_L)
	_r(i, 5, 11, 1, 1, OUT)
	_r(i, 8, 8, 1, 1, WOOD)
	_r(i, 9, 6, 1, 3, WOOD)
	_r(i, 10, 4, 1, 3, WOOD)
	_r(i, 10, 3, 2, 2, OUT)
	_save(i, "instrument")


func _sketchbook() -> void:
	var i := _new()
	_r(i, 4, 7, 8, 7, OUT)
	_r(i, 5, 8, 6, 5, PAPER)
	_r(i, 6, 9, 3, 1, Color(0.4, 0.4, 0.45))
	_r(i, 6, 11, 4, 1, Color(0.4, 0.4, 0.45))
	_r(i, 11, 5, 1, 4, Color(0.85, 0.3, 0.2))
	_save(i, "sketchbook")


func _seed_bucket() -> void:
	var i := _new()
	_r(i, 4, 8, 7, 6, WOOD)
	_r(i, 4, 8, 7, 1, WOOD_L)
	_r(i, 5, 7, 5, 1, SEED)
	_r(i, 4, 6, 1, 3, METAL)  # handle
	_r(i, 10, 6, 1, 3, METAL)
	_r(i, 5, 5, 5, 1, METAL)
	_save(i, "seed_bucket")


func _hammer() -> void:
	var i := _new()
	_r(i, 7, 6, 2, 8, WOOD)
	_r(i, 4, 4, 8, 3, METAL)
	_r(i, 4, 4, 8, 1, Color(0.8, 0.82, 0.86))
	_save(i, "hammer")
