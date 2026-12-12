class_name WeatherFx
extends CPUParticles2D
## The one rain/snow emitter (Phase 9). It exists once, has at most Tuning.WEATHER_MAX_PARTICLES particles and is OFF (not emitting, no processing)
## unless it rains or snows and motion is not Off (then the weather's tint alone stands in for it). One shared texture: art/effects/weather_particles.png
## if you drew one (any small image, used for rain and snow alike), else a tiny generated one.

var _terrarium: Terrarium
var _kind := ""
var _cfg := {}


func setup(t: Terrarium) -> void:
	_terrarium = t
	z_index = 120
	z_as_relative = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	local_coords = false
	emitting = false
	one_shot = false
	gravity = Vector2.ZERO
	emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	emission_rect_extents = Vector2(Tuning.WINDOW_SIZE.x * 0.5, 2.0)
	position = Vector2(-t.position.x + Tuning.WINDOW_SIZE.x * 0.5, -t.position.y - 6.0)
	lifetime = 2.4
	preprocess = 0.0
	fixed_fps = 15
	Settings.changed.connect(_motion_changed)


func set_weather(kind: String, particles: Dictionary) -> void:
	_kind = kind
	_cfg = particles.get(kind, {}) as Dictionary
	_apply()


func _motion_changed() -> void:
	_apply()


func _apply() -> void:
	var on := _kind != "" and not _cfg.is_empty() and Settings.motion < Tuning.MOTION_LEVELS.size() - 1
	if not on:
		emitting = false
		visible = false
		return
	visible = true
	amount = maxi(1, int(round(float(Tuning.WEATHER_MAX_PARTICLES) * float(_cfg.get("amount", 1.0)))))
	var speed := float(_cfg.get("speed", 100.0))
	initial_velocity_min = speed * 0.8
	initial_velocity_max = speed * 1.2
	direction = Vector2.DOWN.rotated(deg_to_rad(float(_cfg.get("angle", 0.0))))
	spread = 4.0
	lifetime = (Tuning.WINDOW_SIZE.y + 12.0) / speed
	var c: Array = _cfg.get("color", [1, 1, 1])
	color = Color(float(c[0]), float(c[1]), float(c[2]))
	var sz: Array = _cfg.get("size", [1, 2])
	texture = _texture(int(sz[0]), int(sz[1]))
	emitting = true


func _texture(w: int, h: int) -> Texture2D:
	var path := "res://art/effects/weather_particles.png"
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	var im := Image.create(w, h, false, Image.FORMAT_RGBA8)
	im.fill(Color.WHITE)
	return ImageTexture.create_from_image(im)
