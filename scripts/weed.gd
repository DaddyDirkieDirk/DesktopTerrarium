class_name Weed
extends Node2D
## A weed with water, light and nutrient needs. It grows through
## seed -> sprout -> mature -> flowering. It never dies: neglect only makes it wilt.

const STAGE_NAMES := ["Seed", "Sprout", "Mature", "Flowering"]

var species: SpeciesData
var cell := Vector2i.ZERO
var water := 0.5
var nutrients := 0.8
## 0..3; the integer part is the growth stage.
var growth := 0.0
var wilt := 0.0
## Which look of an art-variant species (species.art_variants > 1) this one has; stable per tile.
var variant := 0

var _t := 0.0
var _vis_key := -1
var _bounce := 0.0
## Set only by tools/make_placeholders.gd: draw without the night glow (it is added in code).
var bare := false


func stage() -> int:
	return mini(int(growth), 3)


func water_it(amount := Tuning.WATER_AMOUNT) -> void:
	water = minf(1.0, water + amount)
	_bounce = 1.0
	set_process(true)


func status() -> String:
	var light := TimeSystem.light_level()
	if water < 0.2:
		return "Thirsty"
	if light < species.light_min:
		return "Wants more light"
	if light > species.light_max:
		return "Too bright"
	if nutrients < species.nutrient_min:
		return "Needs nutrients"
	if stage() == 3:
		return "Blooming"
	return "Happy"


func info_text() -> String:
	return "%s - %s - %s - water %d%%" % [
		species.display_name, STAGE_NAMES[stage()], status(), int(water * 100.0)]


func get_state() -> Dictionary:
	return {"water": water, "nutrients": nutrients, "growth": growth, "wilt": wilt}


func set_state(d: Dictionary) -> void:
	water = clampf(float(d.get("water", water)), 0.0, 1.0)
	nutrients = clampf(float(d.get("nutrients", nutrients)), 0.0, 1.0)
	growth = clampf(float(d.get("growth", growth)), 0.0, 3.0)
	wilt = clampf(float(d.get("wilt", wilt)), 0.0, 1.0)


func _ready() -> void:
	# Deterministic pose, so the same island always looks the same.
	_t = cell.x * 1.37 + cell.y * 2.11
	# Light foliage sways a little (Tuning.SWAY by weed shape); other weeds stay still.
	material = Wind.material_for(species.shape)
	set_process(false)  # only runs for the short "watered" wobble


## The "watered" wobble: the only per-frame work a weed ever does.
func _process(delta: float) -> void:
	_t += delta
	_bounce = maxf(0.0, _bounce - delta * 2.5)
	queue_redraw()
	if _bounce <= 0.0:
		set_process(false)


## Advance by `dt` game seconds. Called from the island's slow tick (and the
## offline catch-up), not every frame. Repaints only if something visible changed.
func simulate(dt: float, light: float, daylight: float, boost := 1.0) -> void:
	water = maxf(0.0, water - species.water_use * dt)
	# Rain and dew top weeds up to a modest level on their own.
	if water < Tuning.AMBIENT_WATER_CAP:
		water = minf(Tuning.AMBIENT_WATER_CAP, water + Tuning.AMBIENT_WATER_RATE * dt)

	var unmet := 0
	if water < 0.2:
		unmet += 1
	if light < species.light_min or light > species.light_max:
		unmet += 1
	if nutrients < species.nutrient_min:
		unmet += 1
	var rate := pow(0.3, unmet)
	if water < 0.05:
		rate = 0.0
	elif unmet == 0 and water >= Tuning.WATER_BONUS_THRESHOLD:
		rate *= 1.0 + Tuning.WATER_BONUS
	rate *= boost

	if growth < 3.0:
		growth = minf(3.0, growth + rate * dt / species.stage_time)
		nutrients -= Tuning.NUTRIENT_USE * rate * dt
	nutrients = clampf(nutrients + Tuning.NUTRIENT_REGEN * dt, 0.0, 1.0)

	# Neglect wilts slowly; a drink brings it back.
	if water < 0.15:
		wilt = minf(1.0, wilt + Tuning.WILT_RATE * dt)
	elif water > 0.3:
		wilt = maxf(0.0, wilt - Tuning.WILT_RECOVER * dt)

	# Repaint only when growth, wilt or (for glowing mushrooms) the night glow
	# changed enough to see.
	var key := int(growth * 40.0) * 100000 + int(wilt * 20.0) * 100
	if species.shape == "mushroom":
		key += int(daylight * 6.0)
	if key != _vis_key:
		_vis_key = key
		queue_redraw()


func _draw() -> void:
	if _draw_art():
		return
	_draw_placeholder()


## Real art (art/weeds/<species id>.png, one frame per growth stage). Wilting tints it and the
## "watered" wobble leans it; the night glow of mushrooms stays in code. False if there is none.
func _draw_art() -> bool:
	var id := "weeds." + species.id
	if Art.sheet(id) == null:
		return false
	var tint := Color.WHITE.lerp(Color(0.78, 0.70, 0.50), wilt * 0.75)
	var frame := stage() if species.art_variants <= 1 else variant % species.art_variants
	var sway := _bounce * sin(_t * 30.0) * 4.0 * Tuning.TILE_SCALE
	if sway != 0.0:
		draw_set_transform_matrix(Transform2D(Vector2(1, 0), Vector2(-sway / (40.0 * Tuning.TILE_SCALE), 1), Vector2.ZERO))
	if species.art_variants > 1:  # look-only sheets do not change with growth: scale instead
		var gs := 0.4 + 0.6 * clampf(growth / 2.0, 0.0, 1.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(gs, gs))
	Art.draw(self, id, frame, Vector2.ZERO, false, tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if species.shape == "mushroom" and stage() > 0:
		var glow := (1.0 - TimeSystem.daylight()) * (1.0 - wilt) * (0.4 + 0.6 * float(stage() >= 2))
		if glow > 0.05:
			var top := Vector2(0, -16.0 * Tuning.TILE_SCALE * (0.4 + 0.2 * stage()))
			draw_circle(top, 30.0 * Tuning.TILE_SCALE, Color(species.accent, 0.12 * glow))
			draw_circle(top, 16.0 * Tuning.TILE_SCALE, Color(species.accent, 0.14 * glow))
	return true


func _draw_placeholder() -> void:
	var st := stage()
	var s := 0.25 + 0.75 * clampf(growth / 3.0, 0.0, 1.0)
	var sag := 1.0 - 0.45 * wilt
	var col := species.color.lerp(Color(0.62, 0.55, 0.32), wilt * 0.75)
	var accent := species.accent
	# Ambient sway now comes from the wind shader; only the "watered" wobble is drawn here.
	var sway := _bounce * sin(_t * 30.0) * 4.0 * Tuning.TILE_SCALE

	# Ground shadow.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 16.0 * s + 4.0, Color(0, 0, 0, 0.18))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if st == 0:
		draw_set_transform(Vector2(0, -2), 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2.ZERO, 9.0, Color(0.33, 0.22, 0.14))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if growth > 0.5:
			draw_circle(Vector2(0, -6), 2.5, col)
		return

	match species.shape:
		"fern":
			_draw_fern(s, sag, col, accent, sway, st)
		"moss":
			_draw_moss(s, sag, col, accent, sway, st)
		"vine":
			_draw_vine(s, sag, col, accent, sway, st)
		"mushroom":
			_draw_mushroom(s, sag, col, accent, st)
		"tuft":
			_draw_tuft(s)
		_:
			draw_circle(Vector2(0, -12 * s), 10.0 * s, col)


func _draw_fern(s: float, sag: float, col: Color, accent: Color, sway: float, st: int) -> void:
	for i in range(-3, 4):
		var a := i * 0.38
		var length := 52.0 * s * sag * (1.0 - absf(i) * 0.08)
		var tip := Vector2(sin(a) * length * 0.9 + sway, -cos(a) * length)
		var mid := tip * 0.55 + Vector2(sin(a) * 6.0 * s, 0)
		draw_polyline(PackedVector2Array([Vector2.ZERO, mid, tip]),
			col.darkened(absf(i) * 0.04), 3.0 * s + 1.0, true)
		for k in range(1, 4):
			var p := tip * (0.3 * k)
			draw_circle(p + Vector2(4.0 * s, 0), 3.5 * s, col.lightened(0.1))
			draw_circle(p - Vector2(4.0 * s, 0), 3.5 * s, col.lightened(0.1))
		if st == 3:
			draw_circle(tip, 2.6, accent)


func _draw_moss(s: float, sag: float, col: Color, accent: Color, sway: float, st: int) -> void:
	draw_set_transform(Vector2(0, -2), 0.0, Vector2(1.0, 0.6))
	for k in 7:
		var ang := k * 0.9
		var r := 16.0 * s * (0.4 + 0.6 * fmod(k * 0.37, 1.0))
		var off := Vector2(cos(ang), sin(ang)) * r
		draw_circle(off, (9.0 + (k % 3) * 2.0) * s * (0.6 + 0.4 * sag), col.lightened(0.05 * (k % 3)))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if st >= 2:
		for k in 5:
			var ang := k * 1.3 + 0.4
			var base := Vector2(cos(ang), sin(ang) * 0.6) * 12.0 * s
			var tip := base + Vector2(sway * 0.3, -10.0 * s * sag)
			draw_line(base, tip, accent.darkened(0.2), 1.5)
			draw_circle(tip, 2.2 if st < 3 else 3.0, accent)


func _draw_vine(s: float, sag: float, col: Color, accent: Color, sway: float, st: int) -> void:
	var h := 70.0 * s * sag
	var pts := PackedVector2Array()
	for k in 9:
		var t := k / 8.0
		pts.append(Vector2(sin(t * 5.0 + _t * 0.8) * 7.0 * s + sway * t, -t * h))
	draw_polyline(pts, col.darkened(0.2), 2.5 * s + 0.8, true)
	for k in range(1, 9):
		var side := 1.0 if k % 2 == 0 else -1.0
		draw_circle(pts[k] + Vector2(7.0 * s * side, 0), 5.0 * s, col)
	if st >= 3:
		for k in [3, 5, 7, 8]:
			var side2 := 1.0 if k % 2 == 1 else -1.0
			var c: Vector2 = pts[k] + Vector2(10.0 * side2, -2)
			for p in 5:
				var pa := p * TAU / 5.0 + _t * 0.2
				draw_circle(c + Vector2(cos(pa), sin(pa)) * 4.5, 3.6, accent)
			draw_circle(c, 2.6, Color(1.0, 0.9, 0.4))
	elif st == 2:
		draw_circle(pts[8], 3.5, accent)


func _draw_mushroom(s: float, sag: float, col: Color, accent: Color, st: int) -> void:
	var glow := 0.0 if bare else (1.0 - TimeSystem.daylight()) * (1.0 - wilt) * (0.4 + 0.6 * float(st >= 2))
	var clusters := [[-12.0, 2.0, 0.8], [10.0, 4.0, 0.6], [0.0, -4.0, 1.0]]
	for cl in clusters:
		var k: float = cl[2]
		var off := Vector2(cl[0], cl[1])
		var stem_h := 22.0 * s * k * sag
		draw_rect(Rect2(off.x - 3.0 * k, off.y - stem_h, 6.0 * k, stem_h), Color(0.9, 0.88, 0.82))
		var top := off + Vector2(0, -stem_h)
		var cap := PackedVector2Array()
		for a in 9:
			var ang := PI + a * PI / 8.0
			cap.append(top + Vector2(cos(ang) * 16.0 * s * k, sin(ang) * 12.0 * s * k))
		draw_colored_polygon(cap, col)
		draw_circle(top + Vector2(-4.0 * s * k, -5.0 * s * k), 2.0 * s * k, accent.lerp(Color.WHITE, 0.4))
		draw_circle(top + Vector2(5.0 * s * k, -3.0 * s * k), 1.6 * s * k, accent.lerp(Color.WHITE, 0.4))
		if glow > 0.05:
			draw_circle(top, 26.0 * s * k, Color(accent, 0.16 * glow))
			draw_circle(top, 14.0 * s * k, Color(accent, 0.18 * glow))


## Small fixed offset inside the cell so tufts do not all sit dead-centre.
## Stable per-tile look (0..99), so the same island always looks the same.
static func variant_for(c: Vector2i) -> int:
	return int(IslandPlaceholder.hash01(c, 33) * 100.0)


static func tuft_offset(v: int) -> Vector2:
	return Vector2((v % 5 - 2) * 6.0, ((v / 5) % 3 - 1) * 3.0) * Tuning.TILE_SCALE


## Placeholder tufts, four looks (species.art_variants): spiky, wide fan, tall reeds, short bushy with a
## seed head. Blades run from the base (y = 0) upwards, which is what the sway shader needs.
## `s` is the growth scale (0.25 .. 1).
func _draw_tuft(s: float) -> void:
	var look := variant % 4
	var o := Vector2.ZERO
	var col := species.color.lerp(Color(0.62, 0.55, 0.32), wilt * 0.75)
	match look:
		0:  # spiky
			for k in 5:
				var a := (k - 2) * 0.35
				var h := (10.0 + ((k + variant) % 3) * 3.0) * s
				var tip := o + Vector2(sin(a) * h * 0.8, -cos(a) * h)
				draw_line(o + Vector2((k - 2) * 1.5, 0), tip, col.lightened(0.07 * (k % 3)), 2.0)
		1:  # wide fan
			for k in 7:
				var a := (k - 3) * 0.5
				var h := (8.0 + (k % 2) * 3.0) * s
				draw_line(o + Vector2((k - 3) * 1.8, 0), o + Vector2(sin(a) * h * 1.3, -cos(a) * h),
					col.lightened(0.05 * (k % 3)), 1.8)
		2:  # tall reeds
			for k in 4:
				var a := (k - 1.5) * 0.18
				var h := (15.0 + ((k + variant) % 3) * 3.0) * s
				draw_line(o + Vector2((k - 1.5) * 2.5, 0), o + Vector2(sin(a) * h, -cos(a) * h),
					col.darkened(0.05).lightened(0.06 * (k % 2)), 1.6)
		_:  # short and bushy, with a seed head
			for k in 6:
				var a := (k - 2.5) * 0.4
				var h := (6.0 + (k % 3) * 2.0) * s
				draw_line(o + Vector2((k - 2.5) * 1.6, 0), o + Vector2(sin(a) * h, -cos(a) * h),
					col.lightened(0.1 * (k % 2)), 2.4)
			if s > 0.7:
				draw_line(o, o + Vector2(1, -13) * s, col.darkened(0.1), 1.4)
				draw_circle(o + Vector2(1, -14) * s, 2.0, species.accent)
