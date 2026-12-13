extends SceneTree
## Draws PLACEHOLDER art for the Residents page (Phase 5) into res://art/ui/residents. Only writes files that do NOT exist yet: draw over a file (keep its size) and it is used.
##   slot_frame.png, slot_empty.png, slot_candidate.png   36x36: a resident's slot, a free place (silhouette), a waiting arrival's frame (the portrait, 32x32, sits inside)
##   badge_work.png, badge_new.png                        8x8: "needs a work object", "new arrival"
##   job_<job id>.png                                     16x16, one per job in content/residents/jobs.json
##   act_<activity id>.png                                16x16, one per activity in content/residents/activities.json (the three favourites show these)
## Run: godot --headless --path . --script res://tools/make_resident_ui_placeholders.gd   (then --import)

const DIR := "res://art/ui/residents/"
const INK := Color("3d2b1a")
const PAPER := Color("f0e3c8")


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	_save("slot_frame", _slot(PAPER.darkened(0.08), INK, false))
	_save("slot_candidate", _slot(Color("f6e7a8"), Color("c9902a"), true))
	var empty := _slot(PAPER.darkened(0.2), INK.lightened(0.35), false)
	var sil := PAPER.darkened(0.38)
	for y in range(8, 16):  # head
		for x in range(14, 22):
			if (x - 17.5) * (x - 17.5) + (y - 11.5) * (y - 11.5) <= 17.0:
				empty.set_pixel(x, y, sil)
	for y in range(18, 31):  # shoulders
		for x in range(8, 28):
			if (x - 17.5) * (x - 17.5) / 100.0 + (y - 31.0) * (y - 31.0) / 144.0 <= 1.0:
				empty.set_pixel(x, y, sil)
	_save("slot_empty", empty)
	var work := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	work.fill(INK)
	for y in range(1, 7):
		for x in range(1, 7):
			work.set_pixel(x, y, Color("e0903a"))
	_save("badge_work", work)
	var fresh := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	fresh.fill(INK)
	for y in range(1, 7):
		for x in range(1, 7):
			fresh.set_pixel(x, y, Color("6fbf5a"))
	for y in range(2, 5):
		fresh.set_pixel(3, y, PAPER)
		fresh.set_pixel(4, y, PAPER)
	fresh.set_pixel(3, 5, PAPER)
	fresh.set_pixel(4, 5, PAPER)
	_save("badge_new", fresh)
	for id in _json("res://content/residents/jobs.json").get("jobs", {}):
		_save("job_" + str(id), _tile(str(id)))
	_save("job_none", _tile("none"))
	for id in _json("res://content/residents/activities.json").get("activities", {}):
		_save("act_" + str(id), _tile("act_" + str(id)))
	print("resident ui placeholders written to ", DIR)
	quit()


func _json(path: String) -> Dictionary:
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(path)) != OK or not j.data is Dictionary:
		return {}
	return j.data


func _save(name: String, im: Image) -> void:
	var path := DIR + name + ".png"
	if not FileAccess.file_exists(path):
		im.save_png(path)


func _slot(fill: Color, border: Color, double: bool) -> Image:
	var im := Image.create(36, 36, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	for y in 36:
		for x in 36:
			var edge := mini(mini(x, 35 - x), mini(y, 35 - y))
			if edge == 0 or (double and edge == 2):
				im.set_pixel(x, y, border)
			elif edge >= 1:
				im.set_pixel(x, y, fill)
	return im


func _tile(id: String) -> Image:
	var im := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	var c := Color.from_hsv(float(id.hash() % 360) / 360.0, 0.35, 0.85)
	for y in range(2, 14):
		for x in range(2, 14):
			im.set_pixel(x, y, INK if (x == 2 or x == 13 or y == 2 or y == 13) else c)
	return im
