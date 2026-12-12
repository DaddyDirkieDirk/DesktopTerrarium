extends SceneTree
## Prints the most common opaque colours of a png (to choose season palette swaps). Run: godot --headless --path . --script res://tools/colour_histogram.gd -- res://art/tiles/tiles_atlas.png
func _init() -> void:
	var path := OS.get_cmdline_user_args()[0]
	var im := Image.load_from_file(ProjectSettings.globalize_path(path))
	var h := {}
	for y in im.get_height():
		for x in im.get_width():
			var c := im.get_pixel(x, y)
			if c.a > 0.9:
				var k := c.to_html(false)
				h[k] = int(h.get(k, 0)) + 1
	var keys := h.keys()
	keys.sort_custom(func(a, b) -> bool: return h[a] > h[b])
	for i in mini(16, keys.size()):
		print(keys[i], " ", h[keys[i]])
	print("distinct: ", keys.size())
	quit()
