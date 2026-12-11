class_name ResidentsPanel
extends PanelContainer
## Everyone who lives on the island (R): name, what they are, and what they are doing right now.
## Click a row's "Find" to make them wave (a heart over their head).

var _list: VBoxContainer
var _confirming := ""  # resident id whose "Ask to leave" awaits a second click
var _title: Label


func setup(panel_style: StyleBox) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(460, 0)
	visible = false
	add_theme_stylebox_override("panel", panel_style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	_title = Label.new()
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.add_theme_font_size_override("font_size", 20)
	head.add_child(_title)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func() -> void: visible = false)
	head.add_child(close)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	col.add_child(_list)
	Residents.changed.connect(_refresh)
	visibility_changed.connect(_refresh)
	# While open, what everyone is doing refreshes every few seconds.
	var t := Timer.new()
	t.wait_time = 3.0
	t.autostart = true
	t.timeout.connect(_refresh)
	add_child(t)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_R:
		visible = not visible
	elif k.keycode == KEY_ESCAPE and visible:
		visible = false


func _refresh() -> void:
	if not visible:
		return
	_title.text = "Residents (%d of %d)" % [Residents.members.size(), Home.resident_cap()]
	for c in _list.get_children():
		c.queue_free()
	for m in Residents.members:
		if not is_instance_valid(m):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var portrait := CharacterPortrait.new(2)
		portrait.show_person(m.archetype)
		row.add_child(portrait)
		var name_l := Label.new()
		name_l.text = "%s the %s" % [m.display_name, m.kind_label().to_lower()]
		name_l.tooltip_text = "Job: " + Residents.job_summary(m.archetype) + "\n" + str(Residents.archetype(m.archetype).get("description", "")) + "\nFavourites: " + Residents.favourites_text(m.archetype)
		name_l.mouse_filter = Control.MOUSE_FILTER_STOP
		name_l.custom_minimum_size = Vector2(170, 0)
		row.add_child(name_l)
		var st := Label.new()
		st.text = (m as Person).status_text().get_slice(": ", 1)
		st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		st.modulate = Color(1, 1, 1, 0.75)
		st.clip_text = true
		row.add_child(st)
		var find := Button.new()
		find.text = "Find"
		find.pressed.connect(func() -> void:
			if is_instance_valid(m):
				m.react())
		row.add_child(find)
		if m is Person and Residents.can_leave(m as Person):
			var p := m as Person
			var leave_btn := Button.new()
			if p.asked_to_leave:
				leave_btn.text = "Stay"
				leave_btn.tooltip_text = "Leaving on the evening bus. Click to let them stay."
				leave_btn.pressed.connect(func() -> void: Residents.cancel_leave(p))
			elif _confirming == p.resident_id:
				leave_btn.text = "Sure?"
				leave_btn.tooltip_text = "They will move out when the evening bus arrives."
				leave_btn.pressed.connect(func() -> void:
					_confirming = ""
					Residents.ask_to_leave(p))
			else:
				leave_btn.text = "Ask to leave"
				leave_btn.pressed.connect(func() -> void:
					_confirming = p.resident_id
					_refresh())
			row.add_child(leave_btn)
		_list.add_child(row)
