class_name FoliageArt
extends RefCounted
## Optional real art for swaying foliage, found by name; missing files fall back to the
## placeholder drawing in Decor. See art/foliage/README.md for the slots and anchoring.

const DIR := "res://art/foliage/"
## Placeholder variants drawn for a grass tuft (and art slots tuft_0 .. tuft_N-1).
const TUFT_VARIANTS := 4

static var _cache := {}


## Image for tuft variant `i` (0 .. TUFT_VARIANTS-1), or null.
static func tuft(i: int) -> Texture2D:
	return _load("tuft_%d" % (i % TUFT_VARIANTS))


## Image for a flower patch variant, or null.
static func flower(i: int) -> Texture2D:
	return _load("flower_%d" % (i % 4))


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
