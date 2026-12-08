class_name CandidatePanel
extends PanelContainer
## Asks whether the waiting visitor may move in. Opened by clicking them (Visits.candidate_clicked).

var _title: Label
var _text: Label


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
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 20)
	col.add_child(_title)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(330, 0)
	col.add_child(_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	var yes := Button.new()
	yes.text = "Welcome"
	yes.pressed.connect(func() -> void:
		Visits.accept_candidate()
		visible = false)
	row.add_child(yes)
	var no := Button.new()
	no.text = "Not now"
	no.pressed.connect(func() -> void:
		Visits.dismiss_candidate()
		visible = false)
	row.add_child(no)
	var later := Button.new()
	later.text = "Keep waiting"
	later.pressed.connect(func() -> void: visible = false)
	row.add_child(later)
	Visits.candidate_clicked.connect(_open)
	Visits.changed.connect(func() -> void:
		if visible and Visits.candidate_node == null:
			visible = false)


func _open(v: Person) -> void:
	_title.text = v.display_name
	_text.text = "%s came on the bus and would like to move in as a %s. Job: %s.\n%s\nResidents so far: %d of %d." \
		% [v.display_name, v.kind_label().to_lower(), Residents.job_summary(v.archetype),
		str(Residents.archetype(v.archetype).get("description", "")),
		Residents.people_count(), Tuning.MAX_RESIDENTS]
	visible = true
