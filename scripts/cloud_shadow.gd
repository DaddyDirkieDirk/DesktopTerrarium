class_name CloudShadow
extends Node2D
## Cosmetic cloud shadows: seamless noise scrolling over the island's land all the time (nothing in the game reacts to them).
## The node draws the land tiles once in white; shaders/cloud_shadow.gdshader scrolls the noise with the GPU clock, so there is
## no per-frame script work. The weather sets how much cloud there is, how dark and how fast (the "clouds" entry of a weather in
## content/world/seasons.json), crossfaded when the weather changes. Motion Calm drifts slower; Off freezes the pattern (it still
## shows, and nothing redraws for it). The wind already repaints the window at the ambient frame rate, so this adds no frames.

var _terrarium: Terrarium
var _mat := ShaderMaterial.new()
var _tween: Tween
var _dirty := true
## What the shader is showing now (tweened between weathers).
var cover := 0.0:
	set(v):
		cover = v
		_mat.set_shader_parameter("cover", v)
var strength := 0.0:
	set(v):
		strength = v
		_mat.set_shader_parameter("strength", v)


func setup(t: Terrarium) -> void:
	_terrarium = t
	z_index = Tuning.CLOUD_SHADOW_Z
	z_as_relative = false
	_mat.shader = preload("res://shaders/cloud_shadow.gdshader")
	_mat.set_shader_parameter("noise_tex", _make_noise())
	_mat.set_shader_parameter("bands", float(Tuning.CLOUD_BANDS))
	_mat.set_shader_parameter("scale", Tuning.CLOUD_SCALE)
	_mat.set_shader_parameter("drift", Vector2.from_angle(deg_to_rad(Tuning.WIND_DIRECTION_DEG)))
	material = _mat
	t.layout_changed.connect(func() -> void:
		_dirty = true
		queue_redraw())
	Settings.changed.connect(_motion_changed)
	_motion_changed()


## One small seamless noise image shared by both layers (made once at start, 64 KB).
static func _make_noise() -> ImageTexture:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.03
	n.seed = 7
	return ImageTexture.create_from_image(n.get_seamless_image(128, 128))


func _motion_changed() -> void:
	var amount: float = Tuning.MOTION_LEVELS[Settings.motion]["amount"]
	_mat.set_shader_parameter("speed", amount)
	visible = not Wind.paused


## Sets the look for a weather (`cfg` = the weather's "clouds" entry: cover, strength). `instant` skips the crossfade.
func set_weather(cfg: Dictionary, instant: bool) -> void:
	var c := float(cfg.get("cover", 0.0))
	var s := float(cfg.get("strength", 0.0))
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if instant or Settings.motion == Tuning.MOTION_LEVELS.size() - 1:
		cover = c
		strength = s
		return
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(self, "cover", c, Tuning.WEATHER_FADE)
	_tween.tween_property(self, "strength", s, Tuning.WEATHER_FADE)


func _draw() -> void:
	_dirty = false
	for c in _terrarium.map.land_cells:
		var poly := _terrarium.map.cell_polygon(c)
		if poly.size() >= 3:
			draw_colored_polygon(poly, Color.WHITE)
