class_name AnimationViewer
extends VBoxContainer
## Debug tool (inside the Home panel's debug section): look at any character sheet in res://art/characters, one animation of the shared
## frame map (content/characters/animations.json) at a time. Pick a sheet and an animation, play it or step through the frames, flip
## the facing, and show the pivot (feet), the click area and the prop hand anchor. "Play hop" shows the work-done hop on that sheet.
## Nothing here runs unless the section is open and something is playing.

const ZOOM := 6
const DIR := "res://art/characters"

var _sheet_pick: OptionButton
var _anim_pick: OptionButton
var _frame_label: Label
var _play: Button
var _face: Button
var _overlay: CheckBox
var _prop_pick: OptionButton
var _scope: OptionButton
var _hand_label: Label
var _canvas: Control
var _info: Label

var _playing := true
var _facing := 1.0
var _step := -1  # >= 0: a frame held by hand (index within the animation)
var _clock := 0.0
var _hop_t := -1.0  # >= 0: a hop is playing (seconds into it)
var _timer: Timer


func _ready() -> void:
	add_child(HSeparator.new())
	var title := Label.new()
	title.text = "Animation viewer"
	add_child(title)
	var row := HFlowContainer.new()
	add_child(row)
	_sheet_pick = OptionButton.new()
	_sheet_pick.item_selected.connect(func(_i: int) -> void: _changed())
	row.add_child(_sheet_pick)
	_anim_pick = OptionButton.new()
	_anim_pick.item_selected.connect(func(_i: int) -> void: _step = -1; _clock = 0.0; _changed())
	row.add_child(_anim_pick)
	var row2 := HFlowContainer.new()
	add_child(row2)
	_play = Button.new()
	_play.text = "Pause"
	_play.pressed.connect(func() -> void:
		_playing = not _playing
		_step = -1 if _playing else maxi(_step, 0)
		_play.text = "Pause" if _playing else "Play"
		if _playing:
			_timer.start())
	row2.add_child(_play)
	for d in [["<", -1], [">", 1]]:
		var b := Button.new()
		b.text = d[0]
		var dir: int = d[1]
		b.pressed.connect(func() -> void: _step_by(dir))
		row2.add_child(b)
	_face = Button.new()
	_face.text = "Facing: right"
	_face.pressed.connect(func() -> void:
		_facing = -_facing
		_face.text = "Facing: right" if _facing > 0.0 else "Facing: left"
		_canvas.queue_redraw())
	row2.add_child(_face)
	var hop := Button.new()
	hop.text = "Play hop"
	hop.pressed.connect(func() -> void:
		_hop_t = 0.0
		_timer.start())
	row2.add_child(hop)
	_overlay = CheckBox.new()
	_overlay.text = "Pivot, click area, hand"
	_overlay.button_pressed = true
	_overlay.toggled.connect(func(_on: bool) -> void: _canvas.queue_redraw())
	row2.add_child(_overlay)
	# Prop alignment: hold a prop at the hand anchor of this animation and nudge the anchor until it sits right.
	var row3 := HFlowContainer.new()
	add_child(row3)
	_prop_pick = OptionButton.new()
	_prop_pick.add_item("(no prop)")
	for id in Art.ids("props."):
		_prop_pick.add_item(str(id).trim_prefix("props."))
	_prop_pick.item_selected.connect(func(_i: int) -> void: _canvas.queue_redraw())
	row3.add_child(_prop_pick)
	for n in [["←", Vector2(-1, 0)], ["→", Vector2(1, 0)], ["↑", Vector2(0, -1)], ["↓", Vector2(0, 1)]]:
		var nb := Button.new()
		nb.text = n[0]
		var d: Vector2 = n[1]
		nb.tooltip_text = "Move the hand anchor of this animation by one pixel (the game shows it at once; nothing is written to disk)."
		nb.pressed.connect(func() -> void: _nudge(d))
		row3.add_child(nb)
	_scope = OptionButton.new()
	_scope.add_item("All characters")
	_scope.add_item("This character only")
	_scope.item_selected.connect(func(_i: int) -> void: _update_labels())
	row3.add_child(_scope)
	var copy := Button.new()
	copy.text = "Copy JSON"
	copy.tooltip_text = "Copies the line to paste into animations.json (all characters) or the character's entry in residents.json."
	copy.pressed.connect(func() -> void: DisplayServer.clipboard_set(_hand_json()))
	row3.add_child(copy)
	_hand_label = Label.new()
	_hand_label.modulate = Color(1, 1, 1, 0.7)
	_hand_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hand_label.custom_minimum_size = Vector2.ZERO
	add_child(_hand_label)
	_canvas = Control.new()
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_canvas.custom_minimum_size = Vector2(16 * ZOOM + 40, (16 + int(Tuning.HOP_HEIGHT) + 2) * ZOOM)
	_canvas.draw.connect(_draw_preview)
	add_child(_canvas)
	_frame_label = Label.new()
	add_child(_frame_label)
	_info = Label.new()
	_info.modulate = Color(1, 1, 1, 0.7)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2.ZERO
	add_child(_info)
	_timer = Timer.new()
	_timer.wait_time = 1.0 / 30.0
	_timer.timeout.connect(_tick)
	add_child(_timer)
	visibility_changed.connect(_on_visibility)
	_fill_sheets()
	_changed()


func _on_visibility() -> void:
	if is_visible_in_tree():
		_fill_sheets()
		_timer.start()
	else:
		_timer.stop()


func _fill_sheets() -> void:
	var keep := _sheet_path()
	var files: Array[String] = []
	for f in DirAccess.get_files_at(DIR):
		if f.to_lower().begins_with("spr_") and f.to_lower().ends_with(".png"):
			files.append(f)
	files.sort_custom(func(a: String, b: String) -> bool: return a.to_lower() < b.to_lower())
	_sheet_pick.clear()
	for f in files:
		_sheet_pick.add_item(f.get_basename().substr(4))
		_sheet_pick.set_item_metadata(_sheet_pick.item_count - 1, "%s/%s" % [DIR, f])
		if "%s/%s" % [DIR, f] == keep:
			_sheet_pick.select(_sheet_pick.item_count - 1)
	var names := CharacterSheets.names()
	var cur := _anim_pick.get_item_text(_anim_pick.selected) if _anim_pick.selected >= 0 else ""
	_anim_pick.clear()
	for n in names:
		_anim_pick.add_item(str(n))
		if str(n) == cur:
			_anim_pick.select(_anim_pick.item_count - 1)
	if _anim_pick.selected < 0 and _anim_pick.item_count > 0:
		_anim_pick.select(0)


func _sheet_path() -> String:
	if _sheet_pick == null or _sheet_pick.selected < 0:
		return ""
	return str(_sheet_pick.get_item_metadata(_sheet_pick.selected))


func _anim_name() -> String:
	return _anim_pick.get_item_text(_anim_pick.selected) if _anim_pick.selected >= 0 else "idle"


## The character's data entry (per-character overrides, faces_right), if this sheet belongs to a resident in residents.json.
func _character() -> Dictionary:
	var path := _sheet_path()
	for src in [Residents.starting, Residents.pool]:
		for id in src:
			if str(src[id].get("sheet", "")).to_lower() == path.to_lower():
				return src[id]
	return {}


func _changed() -> void:
	_canvas.queue_redraw()
	_update_labels()


func _step_by(dir: int) -> void:
	var a := CharacterSheets.anim(_anim_name(), _character())
	var n := maxi(1, int(a.get("count", 1)))
	_playing = false
	_play.text = "Play"
	_step = posmod((_step if _step >= 0 else _frame_in_anim(a)) + dir, n)
	_changed()


func _frame_in_anim(a: Dictionary) -> int:
	return CharacterSheets.frame_at(a, _clock) - int(a.get("first", 0))


func _tick() -> void:
	_clock += _timer.wait_time
	if _hop_t >= 0.0:
		_hop_t += _timer.wait_time
		if _hop_t >= Tuning.HOP_SECONDS:
			_hop_t = -1.0
			if not _playing:
				_timer.stop()
		_canvas.queue_redraw()
		return
	if _playing:
		_canvas.queue_redraw()
		_update_labels()
	else:
		_timer.stop()


func _update_labels() -> void:
	var ch := _character()
	var a := CharacterSheets.anim(_anim_name(), ch)
	var path := _sheet_path()
	if a.is_empty() or path == "":
		_frame_label.text = "-"
		return
	var idx := _step if _step >= 0 else _frame_in_anim(a)
	_frame_label.text = "%s: frame %d (%d of %d, %s fps, %s)" % [_anim_name(), int(a["first"]) + idx, idx + 1, int(a["count"]),
		float(a.get("fps", 0.0)), "loops" if bool(a.get("loop", true)) else "once"]
	_hand_label.text = "Hand anchor (%s, facing right): %s" % [_anim_name(), _hand_json()]
	var warn := "" if CharacterSheets.supports(path, _anim_name(), ch) else "  (this sheet is missing these frames: the game shows idle instead)"
	_info.text = "%s  faces %s%s%s" % [path.get_file(), "right" if bool(ch.get("faces_right", true)) else "left",
		"  - override" if not ch.is_empty() and ch.has("animations") else "", warn]


func _draw_preview() -> void:
	var path := _sheet_path()
	if path == "":
		return
	var ch := _character()
	var name := _anim_name()
	var a := CharacterSheets.anim(name, ch)
	var hop_off := 0.0
	if _hop_t >= 0.0:
		var p := clampf(_hop_t / Tuning.HOP_SECONDS, 0.0, 1.0)
		var peak := clampf(Tuning.HOP_PEAK, 0.1, 0.9)
		var h := sin(p / peak * PI * 0.5) if p < peak else cos((p - peak) / (1.0 - peak) * PI * 0.5)
		hop_off = roundf(h * Tuning.HOP_HEIGHT)
		a = CharacterSheets.anim("jump_up" if p < peak else "fall_down", ch)
		name = "jump_up" if p < peak else "fall_down"
	if a.is_empty():
		return
	var frame := int(a["first"]) + _step if _step >= 0 and _hop_t < 0.0 else CharacterSheets.frame_at(a, _clock)
	# Feet at the middle bottom of the preview, lifted a little for the hop.
	var feet := Vector2(_canvas.size.x * 0.5, (16 + Tuning.HOP_HEIGHT) * ZOOM)
	_canvas.draw_set_transform(feet - Vector2(0, hop_off * ZOOM), 0.0, Vector2(ZOOM, ZOOM))
	var flip := (_facing < 0.0) if bool(ch.get("faces_right", true)) else (_facing > 0.0)
	CharacterSheets.draw(_canvas, path, frame, Vector2.ZERO, flip, ch)
	if _overlay.button_pressed:
		var pv := CharacterSheets.pivot(ch, path)
		var fs := Vector2(CharacterSheets.frame_size())
		_canvas.draw_set_transform(feet, 0.0, Vector2(ZOOM, ZOOM))
		# Click area: the frame plus the hop height above it (what Person.hit_test uses).
		_canvas.draw_rect(Rect2(-pv - Vector2(0, Tuning.HOP_HEIGHT), fs + Vector2(0, Tuning.HOP_HEIGHT)), Color(0.3, 0.8, 1.0, 0.9), false, 1.0 / ZOOM)
		_canvas.draw_rect(Rect2(-pv, fs), Color(0.3, 1.0, 0.4, 0.8), false, 1.0 / ZOOM)
		# Pivot (feet) and the hand anchor for this animation, facing the way the preview faces.
		_canvas.draw_line(Vector2(-2, 0), Vector2(2, 0), Color(1, 0.3, 0.3), 1.0 / ZOOM * 1.5)
		_canvas.draw_line(Vector2(0, -2), Vector2(0, 2), Color(1, 0.3, 0.3), 1.0 / ZOOM * 1.5)
		var hand := CharacterSheets.hand(name, ch, _facing) - Vector2(0, hop_off)
		if _prop_pick.selected > 0:
			Art.draw(_canvas, "props.%s" % _prop_pick.get_item_text(_prop_pick.selected), 0, hand, _facing < 0.0)
		_canvas.draw_circle(hand, 0.7, Color(1, 0.9, 0.2))
	_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The hand anchor now (facing right) for the shown animation: the character's own, else the shared default.
func _hand_right() -> Vector2:
	return CharacterSheets.hand(_anim_name(), _character(), 1.0)


## Moves the anchor one pixel. "All characters" edits the shared default (content/characters/animations.json `hands`); "This
## character only" edits the character's own `hands` override. Only in memory: the game uses it straight away, and "Copy JSON"
## gives the line to put in the file.
func _nudge(d: Vector2) -> void:
	var now := _hand_right() + d
	var entry := [int(now.x), int(now.y)]
	var ch := _character()
	if _scope.selected == 1 and not ch.is_empty():
		var hands: Dictionary = ch.get("hands", {})
		hands[_anim_name()] = entry
		ch["hands"] = hands
	else:
		var all: Dictionary = CharacterSheets.data().get("hands", {})
		all[_anim_name()] = entry
		CharacterSheets.data()["hands"] = all
	_canvas.queue_redraw()
	_update_labels()


func _hand_json() -> String:
	var h := _hand_right()
	if _scope.selected == 1 and not _character().is_empty():
		return "\"hands\": {\"%s\": [%d, %d]}" % [_anim_name(), int(h.x), int(h.y)]
	return "\"%s\": [%d, %d]" % [_anim_name(), int(h.x), int(h.y)]
