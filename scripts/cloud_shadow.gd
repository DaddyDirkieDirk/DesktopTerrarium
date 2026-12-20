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
var _mesh: ArrayMesh
var _objects: Objects
var _objects_mat: ShaderMaterial
var _mask_origin := Vector2.ZERO
## What the shader is showing now (tweened between weathers).
var cover := 0.0:
	set(v):
		cover = v
		_mat.set_shader_parameter("cover", v)
		if _objects_mat != null:
			_objects_mat.set_shader_parameter("cover", v)
var strength := 0.0:
	set(v):
		strength = v
		_mat.set_shader_parameter("strength", v)
		if _objects_mat != null:
			_objects_mat.set_shader_parameter("strength", v)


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
	_objects_mat = _mat.duplicate() as ShaderMaterial
	_objects_mat.set_shader_parameter("skip_land", true)
	_objects = Objects.new()
	_objects.shadow = self
	_objects.material = _objects_mat
	add_child(_objects)
	t.objects_changed.connect(_objects.queue_redraw)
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
	_objects_mat.set_shader_parameter("speed", amount)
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
	var polys: Array[PackedVector2Array] = []
	# All land cells go into ONE mesh (triangle fans): one draw call instead of one per cell.
	var verts := PackedVector2Array()
	var idx := PackedInt32Array()
	for c in _terrarium.map.land_cells:
		var poly := _terrarium.map.cell_polygon(c)
		if poly.size() >= 3:
			var base := verts.size()
			verts.append_array(poly)
			for i in range(1, poly.size() - 1):
				idx.append_array(PackedInt32Array([base, base + i, base + i + 1]))
			polys.append(poly)
	if not verts.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_INDEX] = idx
		_mesh = ArrayMesh.new()  # kept in a member: the canvas item draws it after this function returns
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		draw_mesh(_mesh, null)
	_build_land_mask(polys)
	_objects.queue_redraw()


## A 1-bit picture of the land (one pixel per island pixel) for the shader: where it is set the land tiles already carry the shadow.
func _build_land_mask(polys: Array[PackedVector2Array]) -> void:
	if polys.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for poly in polys:
		for p in poly:
			lo = lo.min(p)
			hi = hi.max(p)
	lo = lo.floor()
	hi = hi.ceil()
	var size := Vector2i(hi - lo)
	var img := Image.create(size.x, size.y, false, Image.FORMAT_L8)
	for poly in polys:
		var b := Vector2.ZERO
		var bhi := Vector2(-INF, -INF)
		b = Vector2(INF, INF)
		for p in poly:
			b = b.min(p)
			bhi = bhi.max(p)
		for y in range(int(floorf(b.y)), int(ceilf(bhi.y))):
			for x in range(int(floorf(b.x)), int(ceilf(bhi.x))):
				if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), poly):
					img.set_pixel(x - int(lo.x), y - int(lo.y), Color.WHITE)
	_objects_mat.set_shader_parameter("land_mask", ImageTexture.create_from_image(img))
	_objects_mat.set_shader_parameter("mask_origin", lo)
	_objects_mat.set_shader_parameter("mask_size", Vector2(size))


## What sticks out above the land (the placed buildings, the home) gets the shadow too: this layer draws their sprites; the
## shader leaves out the pixels over the land tiles, which the parent node already shadows (so nothing is darkened twice).
class Objects extends Node2D:
	var shadow: CloudShadow

	func _draw() -> void:
		var t := shadow._terrarium
		for po in t.placed:
			if po.visible and not po.lifted and po.texture != null:
				var r := po.region_rect if po.region_enabled else Rect2(Vector2.ZERO, po.texture.get_size())
				var at := po.position + po.offset - (r.size * 0.5 if po.centered else Vector2.ZERO)
				var rect := Rect2(at.round(), r.size)
				if po.flip_h:
					rect = Rect2(Vector2(rect.end.x, rect.position.y), Vector2(-r.size.x, r.size.y))
				draw_texture_rect_region(po.texture, rect, r)
		var hb := t.home_building
		if hb != null and hb.visible:
			hb.draw_body_into(self)
