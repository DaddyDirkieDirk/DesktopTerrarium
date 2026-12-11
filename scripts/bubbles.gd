class_name Bubbles
extends Node2D
## A small POOLED set of speech bubbles (purchase, closed, sold out ...): at most Tuning.BUBBLE_CAP exist, ever. `show_bubble(person, kind, seconds)`
## takes a free one (or the oldest if all are busy), puts it above the person and hides it again after `seconds`. Icons come from ONE atlas
## (art/ui/bubble_icons.png, 16x16 frames, ids in FRAMES). Event driven: one coalescing timer that runs only while a bubble is up; no _process.

const ATLAS := "res://art/ui/bubble_icons.png"
## Frames of the atlas. The work-object icons use the worksite's id as the kind (a resident waiting for it); "needs_object" is the fallback.
const FRAMES := {"purchase": 0, "closed": 1, "sold_out": 2, "back_soon": 3, "farm_plot": 4, "beehive": 5, "mushroom_log": 6, "campfire": 7, "coop": 8, "needs_object": 9}


## The atlas frame of a bubble kind (a worksite id falls back to "needs_object"); -1 for none or unknown.
static func frame_of(kind: String) -> int:
	if FRAMES.has(kind):
		return int(FRAMES[kind])
	if kind != "" and Worksites.defs.has(kind):
		return int(FRAMES["needs_object"])
	return -1


var _pool: Array[Sprite2D] = []
var _until: Array[float] = []  # real-time (msec) each bubble should disappear at
var _timer: Timer
var _tex: Texture2D


func _ready() -> void:
	z_index = 20
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_expire)
	add_child(_timer)
	_tex = load(ATLAS) as Texture2D if ResourceLoader.exists(ATLAS) else null


## How many are showing now (debug).
func active_count() -> int:
	var n := 0
	for s in _pool:
		if s.visible:
			n += 1
	return n


func show_bubble(who: Node2D, kind: String, seconds := Tuning.BUBBLE_SECONDS) -> void:
	if who == null or not is_instance_valid(who) or _tex == null:
		return
	if not FRAMES.has(kind):
		if not Worksites.defs.has(kind):
			return
		kind = "needs_object"
	var i := _free_index()
	var s := _pool[i]
	s.region_rect = Rect2(float(FRAMES[kind]) * 16.0, 0.0, 16.0, 16.0)
	s.position = who.position + Vector2(0, -34)
	s.visible = true
	_until[i] = Time.get_ticks_msec() + seconds * 1000.0
	_rearm()


func _free_index() -> int:
	for i in _pool.size():
		if not _pool[i].visible:
			return i
	if _pool.size() < Tuning.BUBBLE_CAP:
		var s := Sprite2D.new()
		s.texture = _tex
		s.region_enabled = true
		s.centered = false
		s.offset = Vector2(-8, -16)
		s.visible = false
		add_child(s)
		_pool.append(s)
		_until.append(0.0)
		return _pool.size() - 1
	var oldest := 0  # all busy: the one that would vanish first is reused
	for i in _pool.size():
		if _until[i] < _until[oldest]:
			oldest = i
	return oldest


func _rearm() -> void:
	var next := INF
	for i in _pool.size():
		if _pool[i].visible:
			next = minf(next, _until[i])
	if next < INF:
		_timer.start(maxf(0.05, (next - Time.get_ticks_msec()) / 1000.0))


func _expire() -> void:
	var now := Time.get_ticks_msec()
	for i in _pool.size():
		if _pool[i].visible and _until[i] <= now + 20.0:
			_pool[i].visible = false
	_rearm()


func clear() -> void:
	for s in _pool:
		s.visible = false
	_timer.stop()
