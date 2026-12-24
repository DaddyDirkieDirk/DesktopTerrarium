extends SceneTree
## Writes the placeholder treasure chest (16x16). Run once: godot --headless --path . -s tools/make_treasure_placeholder.gd
## It does not overwrite existing art.

const PATH := "res://art/decorations/spr_treasure.png"


func _init() -> void:
	if not FileAccess.file_exists(PATH):
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill_rect(Rect2i(2, 6, 12, 8), Color("3a2417"))
		img.fill_rect(Rect2i(3, 7, 10, 6), Color("9a6334"))
		img.fill_rect(Rect2i(3, 9, 10, 1), Color("3a2417"))
		img.fill_rect(Rect2i(7, 8, 2, 3), Color("f2c14e"))
		img.save_png(PATH)
	quit()
