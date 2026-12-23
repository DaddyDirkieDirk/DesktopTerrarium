class_name BuildingLights
extends Node2D
## The lit windows of a building: the sheet `<body>_lights.png` (same layout as the body sheet), drawn over the building and NOT darkened by the
## night tint. Lit in the evening and again before dawn; in the dead of night a building is dark, except now and then ONE window for a short while.
## The times differ a bit per window, per building and per night. They follow from the clock alone (nothing is saved).

const TICK := 0.5  # seconds between looks at the clock; repaints only when something changes
const OFF := -1
const ALL := -2

## Returns what to draw: {"path": body png, "region": Rect2 on the sheet, "at": Vector2 top-left, "flip": bool}, or {} for no lights.
var source: Callable
## Makes each building keep its own hours.
var seed_of: Callable

static var _sheets := {}  # body path -> lights Texture2D (null = this building has none)
static var _windows := {}  # "path|region" -> Array[Rect2], the separate windows in that frame
var _lit := 0  # bit i = window i is on
var _info := {}


func _init(source_fn: Callable, seed_fn: Callable) -> void:
	source = source_fn
	seed_of = seed_fn
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED  # the CanvasModulate night tint does not apply
	material = mat
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _ready() -> void:
	var timer := Timer.new()
	timer.wait_time = TICK
	timer.autostart = true
	timer.timeout.connect(refresh)
	add_child(timer)
	TimeSystem.clock_jumped.connect(refresh)
	refresh()


static func lights_sheet(body_path: String) -> Texture2D:
	if not _sheets.has(body_path):
		var path := body_path.get_basename() + "_lights.png"
		_sheets[body_path] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _sheets[body_path]


## Window `window` of building `id` at `hour` (0..24) of night `day`: ALL = on by the evening or morning hours, OFF, or (late at night)
## a number that picks the one window of the building that is on.
static func state_at(day: int, hour: float, id: int, window := 0) -> int:
	# The evening and the small hours that follow it belong to one night.
	var night := day if hour >= 12.0 else day - 1
	var on_at := Tuning.LIGHTS_EVENING_ON + _roll(night, id, 1) * Tuning.LIGHTS_STAGGER
	var off_at := Tuning.LIGHTS_EVENING_OFF + _roll(night, id, 2) * Tuning.LIGHTS_STAGGER
	var on_late := _roll(night, id, 500 + window) * Tuning.LIGHTS_WINDOW_STAGGER
	var off_late := _roll(night, id, 600 + window) * Tuning.LIGHTS_WINDOW_STAGGER
	if hour >= on_at + on_late and hour < off_at + off_late:
		return ALL
	var wake := Tuning.LIGHTS_MORNING_ON + _roll(night, id, 3) * Tuning.LIGHTS_STAGGER
	var out := Tuning.LIGHTS_MORNING_OFF + _roll(night, id, 4) * Tuning.LIGHTS_STAGGER
	if hour >= wake + on_late and hour < out + off_late:
		return ALL
	if hour >= off_at or hour < wake:  # late night: one roll per game hour
		var slot := int(hour)
		if _roll(night, id, 100 + slot) < Tuning.LIGHTS_LATE_CHANCE:
			var length := lerpf(Tuning.LIGHTS_LATE_MIN_HOURS, Tuning.LIGHTS_LATE_MAX_HOURS, _roll(night, id, 200 + slot))
			var start := float(slot) + _roll(night, id, 300 + slot) * (1.0 - length)
			if hour >= start and hour < start + length:
				return int(_roll(night, id, 400 + slot) * 1000.0)
	return OFF


static func _roll(night: int, id: int, what: int) -> float:
	return float(absi(hash([night, id, what])) % 10000) / 10000.0


func refresh() -> void:
	var info: Dictionary = source.call()
	var lit := 0
	if not info.is_empty():
		var tex := lights_sheet(str(info["path"]))
		if tex != null:
			var count := _windows_of(str(info["path"]), tex, info["region"]).size()
			var id := int(seed_of.call())
			var hour := TimeSystem.day_fraction * 24.0
			for i in count:
				var state := state_at(TimeSystem.day_count, hour, id, i)
				if state == ALL or (state >= 0 and state % count == i):
					lit |= 1 << i
	if lit != _lit or info != _info:
		_lit = lit
		_info = info
		queue_redraw()


func _draw() -> void:
	if _lit == 0:
		return
	var tex := lights_sheet(str(_info["path"]))
	var region: Rect2 = _info["region"]
	var at: Vector2 = _info["at"]
	if bool(_info["flip"]):  # mirrored inside the same rectangle, as the body sprite is
		draw_set_transform(Vector2(at.x * 2.0 + region.size.x, 0.0), 0.0, Vector2(-1.0, 1.0))
	var windows := _windows_of(str(_info["path"]), tex, region)
	for i in windows.size():
		if _lit & (1 << i):
			var part: Rect2 = windows[i]
			draw_texture_rect_region(tex, Rect2(at + part.position, part.size), Rect2(region.position + part.position, part.size))


static func _windows_of(body_path: String, tex: Texture2D, region: Rect2) -> Array:
	var key := "%s|%s" % [body_path, region]
	if not _windows.has(key):
		var found: Array = []
		var img := tex.get_image()
		if img != null and not img.is_empty():
			var bits := BitMap.new()
			bits.create_from_image_alpha(img.get_region(Rect2i(region)))
			for poly in bits.opaque_to_polygons(Rect2i(Vector2i.ZERO, Vector2i(region.size)), 0.5):
				var box := Rect2(poly[0], Vector2.ZERO)
				for p in poly:
					box = box.expand(p)
				found.append(box)
		_windows[key] = found
	return _windows[key]
