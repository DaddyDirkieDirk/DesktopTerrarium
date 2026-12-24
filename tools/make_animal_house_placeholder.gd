extends SceneTree
## Writes the placeholder animal house (64x64, 2x2 footprint, anchor (32, 48)) and its 16x16 icon. It does not overwrite existing art.
## Run once: godot --headless --path . -s tools/make_animal_house_placeholder.gd

const BUILDING := "res://art/buildings/spr_animal_house.png"
const ICON := "res://art/ui/icons/icon_animal_house.png"
const LINE := Color("3a2417")


func _init() -> void:
	if not FileAccess.file_exists(BUILDING):
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for x in range(17, 47):
			var d := absi(x - 32) if x < 32 else absi(x - 31)
			var bottom := 55 - d / 2  # the two front edges of the footprint
			for y in range(bottom - 17, bottom + 1):
				var wall := Color("c9854a") if x < 32 else Color("a5693a")
				img.set_pixel(x, y, LINE if y == bottom or x == 17 or x == 46 else wall)
		for x in range(14, 50):  # the roof
			var d := absi(x - 32) if x < 32 else absi(x - 31)
			var eave := 42 - d / 3
			var top := 17 + d / 2
			for y in range(top, eave + 1):
				img.set_pixel(x, y, LINE if y == top or y == eave else (Color("b5473c") if x < 32 else Color("8f342f")))
		img.fill_rect(Rect2i(27, 44, 9, 10), LINE)  # the door
		img.fill_rect(Rect2i(28, 45, 7, 9), Color("55331f"))
		for p in [Vector2i(30, 30), Vector2i(33, 30), Vector2i(28, 33), Vector2i(35, 33)]:  # a paw print
			img.fill_rect(Rect2i(p, Vector2i(2, 2)), Color("f4e4c1"))
		img.fill_rect(Rect2i(30, 34, 5, 4), Color("f4e4c1"))
		img.save_png(BUILDING)
	if not FileAccess.file_exists(ICON):
		var icon := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		for p in [Vector2i(3, 5), Vector2i(6, 2), Vector2i(9, 2), Vector2i(12, 5)]:
			icon.fill_rect(Rect2i(p - Vector2i(1, 0), Vector2i(3, 3)), LINE)
		icon.fill_rect(Rect2i(5, 8, 7, 6), LINE)
		icon.save_png(ICON)
	quit()
