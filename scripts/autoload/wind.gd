extends Node
## Shared wind. Publishes the wind as global shader parameters (read by shaders/sway.gdshader)
## and advances the wind clock. Everything else about the sway (gust wave, per-weed phase)
## is computed on the GPU, so there is no per-weed script work.
##
## While `enabled`, a tiny invisible redraw every frame keeps the window repainting at the
## ambient frame rate (Godot would otherwise skip frames where nothing changed).

## False when motion is set to Off: no ambient sway and no push, so no steady redraws.
## How many tiles around a touch get marked (the push radius is ~27 px, a tile is only 16 px wide).
const TOUCH_REACH := 3

var enabled := true
## True while the window is minimised: the wind clock and redraws stop.
var paused := false:
	set(v):
		paused = v
		_refresh()

var _time := 0.0
var _dir := Vector2.RIGHT
var _materials := {}
var _pulse: Node2D
## Seconds left of redrawing that was asked for (a push wobble) even with the wind off.
var _kick := 0.0
## Touch data for the walk-through reaction, see shaders/sway.gdshader.
var _push_img: Image
var _push_tex: ImageTexture


func _ready() -> void:
	_dir = Vector2.from_angle(deg_to_rad(Tuning.WIND_DIRECTION_DEG))
	_add("wind_dir", RenderingServer.GLOBAL_VAR_TYPE_VEC2, _dir)
	_add("wind_time", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
	_add("wind_base", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.WIND_BASE_STRENGTH)
	_add("wind_gust", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.WIND_GUST_STRENGTH)
	_add("wind_gust_speed", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.WIND_GUST_SPEED)
	_add("wind_gust_wavelength", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.WIND_GUST_WAVELENGTH)
	_add("wind_flutter_speed", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.WIND_FLUTTER_SPEED)
	_add("wind_sway_pixels", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.WIND_SWAY_PIXELS)
	_add("wind_snap", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0 if Tuning.WIND_SNAP_PIXELS else 0.0)
	_push_img = Image.create(Tuning.GRID * 2, Tuning.GRID, false, Image.FORMAT_RGBAF)
	_push_img.fill(Color(-1000.0, 0, 0, 0))  # "touched long ago": no reaction
	_push_tex = ImageTexture.create_from_image(_push_img)
	_add("push_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _push_tex)
	_add("island_origin", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2.ZERO)
	_add("island_scale", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0)
	_add("push_tile", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Tuning.TILE)
	_add("push_pixels", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.PUSH_PIXELS * Tuning.PUSH_STRENGTH)
	_add("push_freq", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.PUSH_FREQ)
	_add("push_damping", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.PUSH_DAMPING)
	_add("push_duration", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.PUSH_DURATION)
	_add("push_radius", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.PUSH_RADIUS)
	_add("push_wind_bend", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, Tuning.PUSH_WIND_BEND)
	_pulse = _Pulse.new()
	add_child(_pulse)
	Settings.changed.connect(_apply_motion)
	Seasons.changed.connect(_apply_motion)
	_apply_motion()


## Applies the chosen motion level (Tuning.MOTION_LEVELS): scales the sway and the push.
func _apply_motion() -> void:
	var amount: float = Tuning.MOTION_LEVELS[Settings.motion]["amount"]
	enabled = amount > 0.0
	if not enabled:
		_kick = 0.0
	RenderingServer.global_shader_parameter_set("wind_sway_pixels", Tuning.WIND_SWAY_PIXELS * amount * Seasons.wind_mult)
	RenderingServer.global_shader_parameter_set("push_pixels", Tuning.PUSH_PIXELS * Tuning.PUSH_STRENGTH * amount)
	_refresh()


## Idle frame cap for the ambient animation (or the plain idle cap when motion is Off).
func idle_fps() -> int:
	if paused:
		return Tuning.HIDDEN_FPS
	return Tuning.MOTION_LEVELS[Settings.motion]["fps"] if enabled else Tuning.IDLE_FPS


func _refresh() -> void:
	set_process(not paused and (enabled or _kick > 0.0))


func _add(pname: String, type: int, value: Variant) -> void:
	RenderingServer.global_shader_parameter_add(pname, type, value)


func _process(delta: float) -> void:
	_time += delta
	RenderingServer.global_shader_parameter_set("wind_time", _time)
	_pulse.queue_redraw()
	if _kick > 0.0:
		_kick -= delta
	if not enabled and _kick <= 0.0:
		_refresh()


## Tells the shaders where the island sits (call when the layout changes).
func set_island(origin: Vector2, island_scale: float) -> void:
	RenderingServer.global_shader_parameter_set("island_origin", origin)
	RenderingServer.global_shader_parameter_set("island_scale", island_scale)


## Something walked into the foliage at `island_pos` (island-local pixels), heading `dir`.
## Event-driven: writes the tiles around it (TOUCH_REACH each way, enough to cover Tuning.PUSH_RADIUS) and returns; the shader does the rest.
func touch(island_pos: Vector2, dir: Vector2, strength: float) -> void:
	if not enabled or paused or strength <= 0.0 or dir == Vector2.ZERO:
		return
	var c := IslandMap.pos_to_cell(island_pos)
	var hit := Color(_time, dir.x, dir.y, strength)
	var where := Color(island_pos.x, island_pos.y, 0.0, 1.0)
	for dy in range(-TOUCH_REACH, TOUCH_REACH + 1):
		for dx in range(-TOUCH_REACH, TOUCH_REACH + 1):
			var n := Vector2i(c.x + dx, c.y + dy)
			if n.x >= 0 and n.y >= 0 and n.x < Tuning.GRID and n.y < Tuning.GRID:
				_push_img.set_pixel(n.x * 2, n.y, hit)
				_push_img.set_pixel(n.x * 2 + 1, n.y, where)
	_push_tex.update(_push_img)
	_kick = Tuning.PUSH_DURATION
	_refresh()


## The material for a kind of decor or a weed shape (a key of Tuning.SWAY), or null if it
## does not sway. Kinds with the same numbers share one material, so drawing stays batched.
func material_for(key: String) -> ShaderMaterial:
	var cfg: Dictionary = Tuning.SWAY.get(key, {})
	if cfg.is_empty():
		return null
	return material_with(float(cfg.get("amount", 0.0)), float(cfg["height"]), float(cfg.get("push", 0.0)))


## The shared material for these numbers (one per distinct set, so equal sway batches), or null if the sway is 0.
func material_with(amount: float, height: float, push: float) -> ShaderMaterial:
	if amount <= 0.0:
		return null
	var cfg := {"amount": amount, "height": height, "push": push}
	var mkey := "%s/%s/%s" % [cfg["amount"], cfg["height"], cfg.get("push", 0.0)]
	if not _materials.has(mkey):
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/sway.gdshader")
		m.set_shader_parameter("sway_amount", float(cfg["amount"]))
		m.set_shader_parameter("sway_height", float(cfg["height"]))
		m.set_shader_parameter("push_scale", float(cfg.get("push", 0.0)))
		_materials[mkey] = m
	return _materials[mkey]


## Wind strength (0..1.3 or so) at a screen position right now; the same wave the shader
## uses, for things that are not shaded (buildings).
func strength_at(screen_pos: Vector2) -> float:
	var along := screen_pos.dot(_dir) / Tuning.WIND_GUST_WAVELENGTH
	var crest := 0.5 + 0.5 * sin(TAU * (along - _time * Tuning.WIND_GUST_SPEED / Tuning.WIND_GUST_WAVELENGTH))
	var swell := 0.8 + 0.2 * sin(_time * 0.21)
	return Tuning.WIND_BASE_STRENGTH * swell + Tuning.WIND_GUST_STRENGTH * crest * crest * crest


class _Pulse extends Node2D:
	## Draws a single almost invisible pixel so a repaint is requested.
	func _draw() -> void:
		draw_rect(Rect2(0, 0, 1, 1), Color(0, 0, 0, 0.004))
