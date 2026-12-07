class_name Windmill
extends Node2D
## The windmill: starts broken, then is repaired and upgraded in tiers (WindmillTierData)
## using resources the cat collects. Its effects are growth_mult and a flour trickle.
##
## Cheap on the CPU: the sails only turn in short "gusts" every so often, and the node
## runs _process only during a gust.

signal tier_changed

var tier := 0
var tiers: Array[WindmillTierData] = []

var _angle := 0.3
var _gust_left := 0.0
var _gust_timer: Timer
var _flour_frac := 0.0


func _ready() -> void:
	tiers = Content.sorted_windmill_tiers()
	set_process(false)
	_gust_timer = Timer.new()
	_gust_timer.one_shot = true
	_gust_timer.timeout.connect(_on_gust_timer)
	add_child(_gust_timer)
	_schedule_gust()


func data() -> WindmillTierData:
	return tiers[clampi(tier, 0, tiers.size() - 1)] if not tiers.is_empty() else null


func next_data() -> WindmillTierData:
	return tiers[tier + 1] if tier + 1 < tiers.size() else null


func is_broken() -> bool:
	return tier == 0


func growth_mult() -> float:
	var d := data()
	return d.growth_mult if d != null else 1.0


func can_upgrade() -> bool:
	var n := next_data()
	return n != null and Inventory.can_afford(n.cost)


## Pays for and builds the next tier. Returns false if it is maxed out or too expensive.
func upgrade() -> bool:
	var n := next_data()
	if n == null or not Inventory.spend(n.cost):
		return false
	set_tier(tier + 1)
	Sfx.play("windmill_upgrade")
	_gust_left = Tuning.WINDMILL_GUST_SECONDS  # a happy spin to celebrate
	set_process(true)
	return true


func set_tier(t: int) -> void:
	tier = clampi(t, 0, maxi(tiers.size() - 1, 0))
	queue_redraw()
	_schedule_gust()
	tier_changed.emit()


## Passive output for `game_seconds` of game time (also called for offline catch-up).
func produce(game_seconds: float) -> void:
	var d := data()
	if d == null or d.flour_per_minute <= 0.0:
		return
	_flour_frac += d.flour_per_minute * game_seconds / 60.0
	var whole := int(_flour_frac)
	if whole > 0:
		_flour_frac -= whole
		Inventory.add("flour", whole)


## `local_p` is island-local. The windmill is drawn WINDMILL_SCALE times its design size.
func hit_test(local_p: Vector2) -> bool:
	var p := (local_p - position) / Tuning.WINDMILL_SCALE
	var d := data()
	var reach := (d.blade_length if d != null else 20.0) + 6.0
	return Rect2(-22, -66, 44, 70).has_point(p) or p.distance_to(HUB) < reach


# ------------------------------------------------------------------ gusts

const HUB := Vector2(0, -62)


func _schedule_gust() -> void:
	if _gust_timer == null:
		return
	_gust_timer.stop()
	if is_broken():
		return  # too rickety to turn
	_gust_timer.start(randf_range(Tuning.WINDMILL_GUST_MIN, Tuning.WINDMILL_GUST_MAX))


func _on_gust_timer() -> void:
	_gust_left = Tuning.WINDMILL_GUST_SECONDS
	set_process(true)


func _process(delta: float) -> void:
	_gust_left -= delta
	# Ease in and out so the sails don't snap into motion.
	var k := clampf(minf(_gust_left, Tuning.WINDMILL_GUST_SECONDS - _gust_left) / 0.6, 0.0, 1.0)
	# The sails follow the wind passing over the windmill: calm air turns them slowly,
	# a gust crest turns them fast.
	var wind := remap(clampf(Wind.strength_at(global_position), 0.0, 1.0), 0.0, 1.0,
		Tuning.WINDMILL_WIND_MIN, Tuning.WINDMILL_WIND_MAX) if Wind.enabled else 1.0
	_angle += Tuning.WINDMILL_SPIN_SPEED * (0.25 + 0.75 * k) * wind * delta
	queue_redraw()
	if _gust_left <= 0.0:
		set_process(false)
		_schedule_gust()


# ---------------------------------------------------------------- drawing

## Which part to draw: "" = all, or "ground" / "tower" / "sails". Only the placeholder generator
## (tools/make_placeholders.gd) sets this, to render each part into its own sprite sheet.
var part := ""


## Where the sail hub is, relative to the windmill's base, in pixels (the tower leans when damaged).
func hub_offset() -> Vector2:
	var d := data()
	var lean := 3.0 * (d.damage if d != null else 0.0)
	return (HUB + Vector2(lean * 0.9, 0)) * Tuning.WINDMILL_SCALE


func _draw() -> void:
	var d := data()
	if d == null:
		return
	# Each part comes from its art sheet when there is one, else from the code-drawn placeholder:
	#   windmill.ground (worn patch), windmill.tower_<tier>, windmill.sails_<tier> (pre-rotated).
	if part == "" or part == "ground":
		if not Art.draw(self, "windmill.ground", 0):
			_draw_ground()
	if part == "" or part == "tower":
		if not Art.draw(self, "windmill.tower_%d" % tier, 0):
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * Tuning.WINDMILL_SCALE)
			_draw_tower(d)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if part == "" or part == "sails":
		if not _draw_sail_art(d):
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * Tuning.WINDMILL_SCALE)
			_draw_sails(d)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The sails as art: the frame for the current angle, centred on the hub. The frames cover one
## blade's turn (1/symmetry of a full turn), since the sails look the same after that.
func _draw_sail_art(d: WindmillTierData) -> bool:
	var id := "windmill.sails_%d" % tier
	var sh := Art.sheet(id)
	if sh == null:
		return false
	var frame := 0
	if d.damage <= 0.5:
		var period := TAU / float(sh.symmetry)
		frame = int(fposmod(_angle, period) / period * sh.count) % sh.count
	return Art.draw(self, id, frame, hub_offset())


## A worn patch of ground over the 3x3 footprint.
func _draw_ground() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 112.0 * Tuning.TILE_SCALE, Color(0.52, 0.42, 0.30, 0.45))
	draw_circle(Vector2.ZERO, 82.0 * Tuning.TILE_SCALE, Color(0.58, 0.47, 0.33, 0.45))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Tower and roof, in design units (the caller scales by WINDMILL_SCALE).
func _draw_tower(d: WindmillTierData) -> void:
	var dmg := d.damage
	# Tower: a tapered body, with planks askew when damaged.
	var lean := 3.0 * dmg
	var body := PackedVector2Array([Vector2(-17, 4), Vector2(17, 4), Vector2(10 + lean, -58), Vector2(-10 + lean, -58)])
	draw_colored_polygon(PackedVector2Array([Vector2(-19, 8), Vector2(19, 8), Vector2(0, 14)]), Color(0, 0, 0, 0.18))
	draw_colored_polygon(body, d.tower_color)
	draw_polyline(PackedVector2Array([body[0], body[3], body[2], body[1]]), d.tower_color.darkened(0.35), 1.5)
	# Plank lines.
	for i in 4:
		var y := -6.0 - i * 13.0
		var tilt := (1.5 if i % 2 == 0 else -2.0) * dmg
		draw_line(Vector2(-14 + i * 1.5, y + tilt), Vector2(14 - i * 1.5, y - tilt), d.tower_color.darkened(0.25), 1.0)
	# Door and window.
	draw_rect(Rect2(-5, -14, 10, 18), d.tower_color.darkened(0.45))
	draw_rect(Rect2(-3 + lean * 0.5, -40, 6, 8), Color(0.98, 0.86, 0.5) if dmg < 0.5 else Color(0.2, 0.18, 0.18))
	if dmg > 0.5:  # a missing plank
		draw_rect(Rect2(4, -30, 6, 5), Color(0.15, 0.13, 0.13))
	# Roof.
	var apex := Vector2(lean * 0.8, -78 + 2 * dmg)
	draw_colored_polygon(PackedVector2Array([Vector2(-14 + lean, -56), Vector2(14 + lean, -56), apex]), d.roof_color)
	draw_polyline(PackedVector2Array([Vector2(-14 + lean, -56), apex, Vector2(14 + lean, -56)]), d.roof_color.darkened(0.35), 1.5)


## Sails and hub, in design units (the caller scales by WINDMILL_SCALE).
func _draw_sails(d: WindmillTierData) -> void:
	var dmg := d.damage
	var lean := 3.0 * dmg
	var hub := HUB + Vector2(lean * 0.9, 0)
	for i in d.blade_count:
		var a := _angle + TAU * i / maxf(d.blade_count, 1)
		if dmg > 0.5:  # a lone broken sail dangling at an angle
			a = 1.15
		_draw_sail(hub, a, d, dmg > 0.5)
	draw_circle(hub, 4.0, d.tower_color.darkened(0.5))
	draw_circle(hub, 2.0, d.sail_color)


func _draw_sail(hub: Vector2, a: float, d: WindmillTierData, broken: bool) -> void:
	var dir := Vector2.from_angle(a)
	var side := dir.orthogonal()
	var len := d.blade_length
	var tip := hub + dir * len
	draw_line(hub, tip, d.tower_color.darkened(0.45), 2.0)
	var w := 6.5 if not broken else 5.0
	var s0 := hub + dir * (len * 0.25)
	var quad := PackedVector2Array([s0, tip, tip + side * w, s0 + side * w])
	if broken:  # ragged: the outer part has fallen off
		quad = PackedVector2Array([s0, hub + dir * len * 0.65, hub + dir * len * 0.6 + side * w, s0 + side * w * 0.8])
		draw_line(hub + dir * len * 0.65, tip, d.tower_color.darkened(0.45), 1.0)
	draw_colored_polygon(quad, d.sail_color)
	draw_polyline(PackedVector2Array([quad[0], quad[1], quad[2], quad[3], quad[0]]), d.tower_color.darkened(0.4), 1.0)
