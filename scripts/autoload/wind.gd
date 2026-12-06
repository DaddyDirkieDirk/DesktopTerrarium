extends Node
## Shared wind. Publishes the wind as global shader parameters (read by shaders/sway.gdshader)
## and advances the wind clock. Everything else about the sway (gust wave, per-plant phase)
## is computed on the GPU, so there is no per-plant script work.
##
## While `enabled`, a tiny invisible redraw every frame keeps the window repainting at the
## ambient frame rate (Godot would otherwise skip frames where nothing changed).

var enabled := true:
	set(v):
		enabled = v
		set_process(v)

var _time := 0.0
var _dir := Vector2.RIGHT
var _materials := {}
var _pulse: Node2D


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
	_pulse = _Pulse.new()
	add_child(_pulse)
	set_process(enabled)


func _add(pname: String, type: int, value: Variant) -> void:
	RenderingServer.global_shader_parameter_add(pname, type, value)


func _process(delta: float) -> void:
	_time += delta
	RenderingServer.global_shader_parameter_set("wind_time", _time)
	_pulse.queue_redraw()


## The material for a kind of decor or a plant shape (a key of Tuning.SWAY), or null if it
## does not sway. Kinds with the same numbers share one material, so drawing stays batched.
func material_for(key: String) -> ShaderMaterial:
	var cfg: Dictionary = Tuning.SWAY.get(key, {})
	if cfg.is_empty() or float(cfg.get("amount", 0.0)) <= 0.0:
		return null
	var mkey := "%s/%s" % [cfg["amount"], cfg["height"]]
	if not _materials.has(mkey):
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/sway.gdshader")
		m.set_shader_parameter("sway_amount", float(cfg["amount"]))
		m.set_shader_parameter("sway_height", float(cfg["height"]))
		_materials[mkey] = m
	return _materials[mkey]


## Wind strength (0..1.3 or so) at a screen position right now; the same wave the shader
## uses, for things that are not shaded (the windmill).
func strength_at(screen_pos: Vector2) -> float:
	var along := screen_pos.dot(_dir) / Tuning.WIND_GUST_WAVELENGTH
	var crest := 0.5 + 0.5 * sin(TAU * (along - _time * Tuning.WIND_GUST_SPEED / Tuning.WIND_GUST_WAVELENGTH))
	var swell := 0.8 + 0.2 * sin(_time * 0.21)
	return Tuning.WIND_BASE_STRENGTH * swell + Tuning.WIND_GUST_STRENGTH * crest * crest * crest


class _Pulse extends Node2D:
	## Draws a single almost invisible pixel so a repaint is requested.
	func _draw() -> void:
		draw_rect(Rect2(0, 0, 1, 1), Color(0, 0, 0, 0.004))
