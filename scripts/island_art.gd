class_name IslandArt
extends RefCounted
## Optional real art for the island, found by name. Missing files fall back to the
## placeholder drawing in Terrarium._draw, so pieces can be swapped in one at a time.
## See art/island/README.md for the slot names and how to anchor the images.

const DIR := "res://art/island/"

static var _cache := {}


## Texture for an edge piece ("edge_se", "corner_s", "interior", ...) or null.
static func tile(piece: String) -> Texture2D:
	return _load("tile_" + piece)


## One image for the whole hanging rock/dirt/roots underside, or null.
static func underside() -> Texture2D:
	return _load("underside")


static func _load(name: String) -> Texture2D:
	if _cache.has(name):
		return _cache[name]
	var tex: Texture2D = null
	for ext in ["png", "webp"]:
		var path: String = DIR + name + "." + ext
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
			break
	_cache[name] = tex
	return tex
