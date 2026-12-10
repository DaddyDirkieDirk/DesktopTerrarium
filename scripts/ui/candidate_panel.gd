class_name CandidatePanel
extends PanelContainer
## The candidate card: who is waiting at the door, what they would do and like. Opened by clicking them
## (Visits.candidate_clicked). Invite moves them in; when the island is full the player first picks who
## moves out to make room (and confirms). Decline sends them back; they may return after a few buses.

## A small standing picture of the person, at 3x.
class Portrait extends Control:
	var look := ""

	func _init() -> void:
		custom_minimum_size = Vector2(64, 72)

	func _draw() -> void:
		if look == "":
			return
		draw_set_transform(Vector2(32, 66), 0.0, Vector2(3, 3))
		Art.draw(self, "people.%s.idle" % look, 0)


var _portrait: Portrait
var _title: Label
var _text: Label
var _count: Label
var _buttons: HBoxContainer
var _replace_box: VBoxContainer
var _candidate: Person


func setup(panel_style: StyleBox) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(360, 0)
	visible = false
	add_theme_stylebox_override("panel", panel_style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)
	_portrait = Portrait.new()
	head.add_child(_portrait)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 20)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_text)
	_count = Label.new()
	_count.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_count.modulate = Color(1, 1, 1, 0.8)
	col.add_child(_count)
	_replace_box = VBoxContainer.new()
	_replace_box.add_theme_constant_override("separation", 4)
	col.add_child(_replace_box)
	_buttons = HBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 8)
	col.add_child(_buttons)
	var yes := Button.new()
	yes.text = "Invite"
	yes.pressed.connect(_invite)
	_buttons.add_child(yes)
	var no := Button.new()
	no.text = "Decline"
	no.tooltip_text = "They go back to the dock. They may come back after a few buses."
	no.pressed.connect(func() -> void:
		Visits.dismiss_candidate()
		visible = false)
	_buttons.add_child(no)
	var later := Button.new()
	later.text = "Keep waiting"
	later.pressed.connect(func() -> void: visible = false)
	_buttons.add_child(later)
	Visits.candidate_clicked.connect(_open)
	Visits.changed.connect(func() -> void:
		if visible and Visits.candidate_node == null:
			visible = false)


func _open(v: Person) -> void:
	_candidate = v
	var e := Residents.archetype(v.archetype)
	_title.text = "%s, %s" % [v.display_name, v.kind_label()]
	_portrait.look = v.look
	_portrait.queue_redraw()
	var likes := PackedStringArray()
	var acts: Dictionary = e.get("activities", {})
	var ids: Array = acts.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return float(acts[a]) > float(acts[b]))
	for id in ids.slice(0, 3):
		likes.append(str(Residents.activity(id).get("name", id)).to_lower())
	_text.text = "Job: %s\nLikes: %s\n%s" % [Residents.job_summary(v.archetype),
		", ".join(likes) if not likes.is_empty() else "nothing in particular",
		str(e.get("description", ""))]
	var note := Worksites.no_space_note(v.archetype)
	if note != "":
		_text.text += "

" + note
	_show_choice()
	visible = true


## The first view: the headcount and the Invite button (its text says if someone must move out).
func _show_choice() -> void:
	for c in _replace_box.get_children():
		c.queue_free()
	_buttons.visible = true
	var full := Residents.is_full()
	_count.text = "Residents: %d of %d%s" % [Residents.members.size(), Home.resident_cap(),
		" - full. Inviting means someone moves out." if full else "."]
	(_buttons.get_child(0) as Button).text = "Invite (someone moves out)" if full else "Invite"


func _invite() -> void:
	if _candidate == null or Visits.candidate_node != _candidate:
		visible = false
		return
	if not Residents.is_full():
		Visits.accept_candidate()
		visible = false
		return
	# Full: pick who makes room, then confirm.
	_buttons.visible = false
	for c in _replace_box.get_children():
		c.queue_free()
	var l := Label.new()
	l.text = "Who should move out? (%s cannot be asked.)" % Residents.archetype(Residents.STARTER).get("name", "The first resident")
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_replace_box.add_child(l)
	for p in Residents.people():
		var b := Button.new()
		b.text = "%s the %s" % [p.display_name, p.kind_label().to_lower()]
		b.pressed.connect(func() -> void: _confirm_replace(p))
		_replace_box.add_child(b)
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(_show_choice)
	_replace_box.add_child(back)


func _confirm_replace(p: Person) -> void:
	for c in _replace_box.get_children():
		c.queue_free()
	var l := Label.new()
	l.text = "%s will leave right away and %s moves in. Sure?" % [p.display_name, _candidate.display_name]
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_replace_box.add_child(l)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_replace_box.add_child(row)
	var yes := Button.new()
	yes.text = "Yes, swap"
	yes.pressed.connect(func() -> void:
		if is_instance_valid(p) and Visits.accept_candidate(p):
			visible = false
		else:
			_show_choice())
	row.add_child(yes)
	var no := Button.new()
	no.text = "Back"
	no.pressed.connect(_invite)
	row.add_child(no)
