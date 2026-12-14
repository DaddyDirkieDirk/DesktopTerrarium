class_name UpgradePicker
extends Control
## The window that pops up when a building is upgraded and the new level has more than one LOOK: the looks side by side, a click on one confirms the
## upgrade with it (the caller pays and starts the work), Cancel closes it and nothing is paid. Looks are visual only. It knows nothing about
## which building it is for, so every upgradable building can use it: give it a title, the price, and the looks as [{id, name, texture}].
## It is a child of the book (inside its rectangle), so the click-through shape needs no change, and it frees itself when it is done.

signal chosen(look_id: String)
signal cancelled


## Builds the window over its parent's whole area. `looks`: [{id, name, texture}], `texture` being the preview (a Texture2D, shown at game size).
func setup(title: String, cost: int, looks: Array) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.1, 0.07, 0.04, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", BookTheme.box("book_panel", 6))
	centre.add_child(box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	box.add_child(col)
	var t := Label.new()
	t.text = title
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(t)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(row)
	for l in looks:
		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 1)
		row.add_child(card)
		var pic := TextureRect.new()
		pic.texture = l.get("texture")
		pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if pic.texture != null:
			pic.custom_minimum_size = pic.texture.get_size()
		card.add_child(pic)
		var name_label := Label.new()
		name_label.text = str(l.get("name", ""))
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.add_theme_font_size_override("font_size", 10)
		card.add_child(name_label)
		var pick := Button.new()
		pick.text = "Choose"
		var id := str(l["id"])
		pick.pressed.connect(func() -> void:
			chosen.emit(id)
			queue_free())
		card.add_child(pick)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 4)
	col.add_child(foot)
	var price := Label.new()
	price.text = "Cost: " + (Economy.money_text(cost) if cost > 0 else "free")
	price.add_theme_font_size_override("font_size", 10)
	foot.add_child(price)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(func() -> void:
		cancelled.emit()
		queue_free())
	foot.add_child(cancel)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		cancelled.emit()
		queue_free()
		get_viewport().set_input_as_handled()
