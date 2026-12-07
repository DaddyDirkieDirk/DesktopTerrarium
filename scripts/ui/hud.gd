extends CanvasLayer
## A single compact dock under the terrarium (info, time, tools, light dial,
## species palette) plus the journal overlay. Built in code to keep the scene simple.
## Kept small on purpose: in desktop mode only the dock and the glass box are clickable.

signal move_pressed
signal quit_pressed

var terrarium: Terrarium

var _root: Control
var _dock: PanelContainer
var _clock: Label
var _speed_btn: Button
var _fish_label: Label
var _info: Label
var _toast: Label
var _toast_tween: Tween
var _plant_row: HBoxContainer
var _creature_row: HBoxContainer
var _lamp_slider: HSlider
var _tool_buttons := {}  # tool name -> Button
var _journal_panel: PanelContainer
var _journal_title: Label
var _journal_list: VBoxContainer
var _panels: Array[Control] = []


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	Settings.changed.connect(_apply_scale)
	_apply_scale()
	_build_dock()
	_build_toast()
	_build_journal()
	Journal.changed.connect(_on_journal_changed)
	Inventory.changed.connect(_on_inventory_changed)
	TimeSystem.speed_changed.connect(_on_time_changed)
	_on_journal_changed()
	_update_speed_label()

	# Every label change repaints the window, so the clock only ticks every couple of seconds.
	var clock_timer := Timer.new()
	clock_timer.wait_time = Tuning.CLOCK_TICK
	clock_timer.autostart = true
	clock_timer.timeout.connect(_update_clock)
	add_child(clock_timer)
	_update_clock()


func setup(t: Terrarium) -> void:
	terrarium = t
	t.ui_blocker = is_over_ui
	t.toast.connect(show_toast)
	t.hover_info.connect(func(s: String) -> void: _info.text = s)
	t.mode_changed.connect(_refresh_tool_buttons)
	t.manual_placement_changed.connect(_apply_manual_visibility)
	# The dock hangs from a fixed spot just under the island so the click-through
	# mask can join it to the rock tip, whatever its height.
	_place_dock()
	t.layout_changed.connect(_place_dock)
	_refresh_tool_buttons()
	_apply_manual_visibility()
	_build_windmill_panel()


## The HUD is laid out in real screen pixels (text and buttons stay as large and crisp as they
## are at any window size), while the game underneath is a small pixel canvas magnified by the
## whole-number window scale. This layer is therefore drawn 1/scale, and every position that
## crosses between the two (the dock, the windmill panel, hit tests, the click-through shape)
## is converted with `_k()`.
func _k() -> float:
	return float(Settings.effective_scale())


func _apply_scale() -> void:
	var k := _k()
	scale = Vector2.ONE / k
	_root.position = Vector2.ZERO
	_root.size = Tuning.WINDOW_SIZE * k
	if terrarium != null and _dock != null:
		_place_dock()


## A rectangle from HUD pixels to the game canvas (what the terrarium and window code use).
func _to_canvas(r: Rect2) -> Rect2:
	var k := _k()
	return Rect2(r.position / k, r.size / k)


func is_over_ui(p: Vector2) -> bool:
	for c in _panels:
		if c.visible and _to_canvas(c.get_global_rect()).has_point(p):
			return true
	return false


func dock_rect() -> Rect2:
	return _to_canvas(_dock.get_global_rect())


func is_journal_open() -> bool:
	return _journal_panel.visible


func show_toast(text: String, hold := 3.0) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(hold)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 1.0)


func _update_clock() -> void:
	_clock.text = TimeSystem.clock_text()


func _on_inventory_changed() -> void:
	_fish_label.text = "Fish: %d" % Inventory.get_amount("fish")
	if Inventory.get_amount("flour") > 0:
		_fish_label.text += "  Flour: %d" % Inventory.get_amount("flour")
	_refresh_mill()
	_rebuild_journal()


## Time state was loaded or the speed changed: refresh everything that mirrors it.
func _on_time_changed() -> void:
	_update_speed_label()
	_lamp_slider.set_value_no_signal(TimeSystem.lamp)
	_update_clock()


## Palette rows and the scoop only exist while manual placement is allowed.
func _apply_manual_visibility() -> void:
	var on := terrarium != null and terrarium.allow_manual_placement
	_plant_row.visible = on
	_creature_row.visible = on
	_tool_buttons["remove"].visible = on


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_J:
		_journal_panel.visible = not _journal_panel.visible
	elif k.keycode == KEY_ESCAPE and _journal_panel.visible:
		_journal_panel.visible = false


# ------------------------------------------------------------------ building

func _build_dock() -> void:
	_dock = PanelContainer.new()
	_root.add_child(_dock)
	_dock.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_dock.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dock.grow_vertical = Control.GROW_DIRECTION_END
	_dock.offset_top = 0.0
	_dock.offset_bottom = 0.0
	_dock.add_theme_stylebox_override("panel", _panel_box())
	_panels.append(_dock)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_dock.add_child(col)

	_info = Label.new()
	_info.clip_text = true
	_info.custom_minimum_size = Vector2(560, 0)
	col.add_child(_info)

	# System row: clock, speed, journal, save, move, quit.
	var sys := HBoxContainer.new()
	sys.add_theme_constant_override("separation", 8)
	col.add_child(sys)
	_clock = Label.new()
	sys.add_child(_clock)
	_speed_btn = Button.new()
	_speed_btn.pressed.connect(TimeSystem.cycle_speed)
	sys.add_child(_speed_btn)
	_fish_label = Label.new()
	_fish_label.tooltip_text = "Fish the cat has caught"
	_fish_label.mouse_filter = Control.MOUSE_FILTER_STOP
	sys.add_child(_fish_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sys.add_child(spacer)
	var motion_btn := Button.new()
	motion_btn.tooltip_text = "Wind and grass animation: Full, Calm (gentler, fewer frames) or Off (still, uses the least power)"
	var refresh_motion := func() -> void: motion_btn.text = "Motion: " + Settings.motion_name()
	refresh_motion.call()
	motion_btn.pressed.connect(Settings.cycle_motion)
	Settings.changed.connect(refresh_motion)
	sys.add_child(motion_btn)
	var scale_btn := Button.new()
	scale_btn.tooltip_text = "Window size in whole-number multiples, so pixel art stays crisp"
	var refresh_scale := func() -> void: scale_btn.text = "Window: %dx" % Settings.effective_scale()
	refresh_scale.call()
	scale_btn.pressed.connect(Settings.cycle_window_scale)
	Settings.changed.connect(refresh_scale)
	sys.add_child(scale_btn)
	var journal_btn := Button.new()
	journal_btn.text = "Journal (J)"
	journal_btn.pressed.connect(func() -> void: _journal_panel.visible = not _journal_panel.visible)
	sys.add_child(journal_btn)
	var save_btn := Button.new()
	save_btn.text = "Save"
	save_btn.pressed.connect(func() -> void:
		show_toast("Saved." if SaveSystem.save_game() else "Could not save."))
	sys.add_child(save_btn)
	var move_btn := Button.new()
	move_btn.text = "Move"
	move_btn.tooltip_text = "Hold and drag to move the terrarium around your desktop"
	move_btn.button_down.connect(move_pressed.emit)
	sys.add_child(move_btn)
	var quit_btn := Button.new()
	quit_btn.text = "Quit"
	quit_btn.pressed.connect(quit_pressed.emit)
	sys.add_child(quit_btn)

	# Tools row.
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 8)
	col.add_child(tools)
	var tl := Label.new()
	tl.text = "Tools:"
	tools.add_child(tl)
	for entry in [["water", "Watering can"], ["remove", "Scoop"]]:
		var b := Button.new()
		b.text = entry[1]
		b.toggle_mode = true
		var tool_name: String = entry[0]
		b.pressed.connect(func() -> void: terrarium.set_tool(tool_name))
		tools.add_child(b)
		_tool_buttons[tool_name] = b
	tools.add_child(VSeparator.new())
	var ll := Label.new()
	ll.text = "Light dial:"
	tools.add_child(ll)
	_lamp_slider = HSlider.new()
	_lamp_slider.min_value = 0.0
	_lamp_slider.max_value = 1.0
	_lamp_slider.step = 0.01
	_lamp_slider.value = TimeSystem.lamp
	_lamp_slider.custom_minimum_size = Vector2(180, 0)
	_lamp_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lamp_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_lamp_slider.value_changed.connect(func(v: float) -> void: TimeSystem.lamp = v)
	tools.add_child(_lamp_slider)

	# Palette rows.
	_plant_row = _palette_row(col, "Plants")
	_creature_row = _palette_row(col, "Critters")


func _palette_row(parent: Control, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var l := Label.new()
	l.text = title
	l.custom_minimum_size = Vector2(56, 0)
	l.modulate = Color(1, 1, 1, 0.7)
	row.add_child(l)
	return row


func _build_toast() -> void:
	_toast = Label.new()
	_root.add_child(_toast)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_toast.offset_top = 20
	_toast.offset_bottom = 54
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.add_theme_font_size_override("font_size", 20)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_toast.add_theme_constant_override("outline_size", 6)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.modulate.a = 0.0


func _build_journal() -> void:
	_journal_panel = PanelContainer.new()
	_root.add_child(_journal_panel)
	_journal_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_journal_panel.custom_minimum_size = Vector2(560, 420)
	_journal_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_journal_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_journal_panel.visible = false
	_journal_panel.add_theme_stylebox_override("panel", _panel_box())
	_panels.append(_journal_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_journal_panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	_journal_title = Label.new()
	_journal_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_journal_title.add_theme_font_size_override("font_size", 20)
	head.add_child(_journal_title)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func() -> void: _journal_panel.visible = false)
	head.add_child(close)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_journal_list = VBoxContainer.new()
	_journal_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_journal_list.add_theme_constant_override("separation", 10)
	scroll.add_child(_journal_list)


# ------------------------------------------------------------------ refreshing

func _on_journal_changed() -> void:
	_rebuild_palette()
	_rebuild_journal()


func _update_speed_label() -> void:
	_speed_btn.text = "Speed x%d" % int(TimeSystem.speed())


func _refresh_tool_buttons() -> void:
	if terrarium == null:
		return
	for tool_name in _tool_buttons:
		_tool_buttons[tool_name].set_pressed_no_signal(
			terrarium.held == null and terrarium.tool == tool_name)


func _rebuild_palette() -> void:
	# Keep the first child (the row title), rebuild the buttons after it.
	for row in [_plant_row, _creature_row]:
		for i in range(row.get_child_count() - 1, 0, -1):
			row.get_child(i).queue_free()
	for sp in Content.sorted_species():
		if not Journal.is_discovered(sp.id):
			continue
		var b := Button.new()
		b.text = sp.display_name
		b.tooltip_text = sp.description
		b.custom_minimum_size = Vector2(92, 32)
		var base := sp.color.darkened(0.3)
		b.add_theme_stylebox_override("normal", _box(base))
		b.add_theme_stylebox_override("hover", _box(base.lightened(0.15)))
		b.add_theme_stylebox_override("pressed", _box(base.lightened(0.3)))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		for key in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(key, Color.WHITE)
		b.button_down.connect(func() -> void: terrarium.begin_place(sp))
		var row := _plant_row if sp.kind == SpeciesData.Kind.PLANT else _creature_row
		row.add_child(b)


func _box(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _rebuild_journal() -> void:
	for c in _journal_list.get_children():
		c.queue_free()
	var all := Content.sorted_species()
	_journal_title.text = "Journal - %d / %d discovered" % [Journal.count(), all.size()]
	for sp in all:
		_journal_list.add_child(_journal_entry(sp))
	_journal_list.add_child(_journal_heading("Fish caught"))
	for fd in Content.sorted_fish():
		_journal_list.add_child(_fish_entry(fd))


func _journal_entry(sp: SpeciesData) -> Control:
	var found := Journal.is_discovered(sp.id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var swatch := ColorRect.new()
	swatch.custom_minimum_size = Vector2(36, 36)
	swatch.color = sp.color if found else Color(0.25, 0.25, 0.3)
	row.add_child(swatch)

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(box)
	var title := Label.new()
	if found:
		var kind := "plant" if sp.kind == SpeciesData.Kind.PLANT else "creature"
		title.text = "%s  (%s)" % [sp.display_name, kind]
	else:
		title.text = "???"
	box.add_child(title)
	var desc := Label.new()
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(440, 0)
	desc.modulate = Color(1, 1, 1, 0.75)
	desc.text = sp.description if found else "Hint: " + sp.hint
	box.add_child(desc)
	return row


## The dock and panel background: the "ui.panel" nine-patch from art/ui/ if there is one.
func _panel_box() -> StyleBox:
	var sh := Art.sheet("ui.panel")
	if sh != null:
		var tb := StyleBoxTexture.new()
		tb.texture = sh.texture
		tb.texture_margin_left = sh.margin
		tb.texture_margin_right = sh.margin
		tb.texture_margin_top = sh.margin
		tb.texture_margin_bottom = sh.margin
		tb.content_margin_left = 14
		tb.content_margin_right = 14
		tb.content_margin_top = 8
		tb.content_margin_bottom = 8
		return tb
	return _flat_panel_box()


func _flat_panel_box() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.12, 0.16, 0.92)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _journal_heading(text: String) -> Control:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", Color(0.75, 0.9, 1.0))
	l.custom_minimum_size = Vector2(0, 34)
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return l


## A catch-log row: swatch, name and rarity, how many caught; "???" until the first catch.
func _fish_entry(fd: FishData) -> Control:
	var n := int(Inventory.caught.get(fd.id, 0))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var swatch := ColorRect.new()
	swatch.custom_minimum_size = Vector2(36, 20)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.color = fd.color if n > 0 else Color(0.25, 0.25, 0.3)
	row.add_child(swatch)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(box)
	var title := Label.new()
	title.text = "%s  (%s) x%d" % [fd.display_name, fd.rarity_name(), n] if n > 0 else "???"
	box.add_child(title)
	if n > 0:
		var desc := Label.new()
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(440, 0)
		desc.modulate = Color(1, 1, 1, 0.75)
		desc.text = fd.description
		box.add_child(desc)
	return row


# ---------------------------------------------------------------- windmill panel

var _mill_panel: PanelContainer
var _mill_title: Label
var _mill_info: Label
var _mill_cost: Label
var _mill_button: Button


func _build_windmill_panel() -> void:
	_mill_panel = PanelContainer.new()
	_root.add_child(_mill_panel)
	# Inside the island's outline, so the clickable window shape already covers it.
	_mill_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)


	_mill_panel.custom_minimum_size = Vector2(250, 0)
	_mill_panel.grow_horizontal = Control.GROW_DIRECTION_END
	_mill_panel.visible = false
	_mill_panel.add_theme_stylebox_override("panel", _panel_box())
	_panels.append(_mill_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_mill_panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	_mill_title = Label.new()
	_mill_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mill_title.add_theme_font_size_override("font_size", 16)
	head.add_child(_mill_title)
	var close := Button.new()
	close.text = "x"
	close.pressed.connect(func() -> void: _mill_panel.visible = false)
	head.add_child(close)
	_mill_info = Label.new()
	_mill_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mill_info.custom_minimum_size = Vector2(230, 0)
	col.add_child(_mill_info)
	_mill_cost = Label.new()
	_mill_cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mill_cost.custom_minimum_size = Vector2(230, 0)
	col.add_child(_mill_cost)
	_mill_button = Button.new()
	_mill_button.pressed.connect(_on_mill_button)
	col.add_child(_mill_button)
	terrarium.windmill_clicked.connect(func() -> void:
		_mill_panel.visible = not _mill_panel.visible
		_refresh_mill())
	terrarium.windmill.tier_changed.connect(_refresh_mill)
	_refresh_mill()
	_place_mill_panel()


func _on_mill_button() -> void:
	var m := terrarium.windmill
	if m.upgrade():
		show_toast("%s!" % m.data().display_name, 3.0)


func _effect_text(d: WindmillTierData) -> String:
	var parts: Array[String] = []
	if d.growth_mult > 1.0:
		parts.append("plants grow %d%% faster" % roundi((d.growth_mult - 1.0) * 100.0))
	if d.flour_per_minute > 0.0:
		parts.append("%s flour per minute" % String.num(d.flour_per_minute, 1))
	return ", ".join(parts) if not parts.is_empty() else "no effect yet"


func _cost_text(costs: Dictionary) -> String:
	var parts: Array[String] = []
	for id in costs:
		parts.append("%d %s (have %d)" % [int(costs[id]), str(id), Inventory.get_amount(str(id))])
	return ", ".join(parts)


func _refresh_mill() -> void:
	if _mill_panel == null or not _mill_panel.visible:
		return
	var m := terrarium.windmill
	var d := m.data()
	var n := m.next_data()
	_mill_title.text = d.display_name
	_mill_info.tooltip_text = d.description
	_mill_info.mouse_filter = Control.MOUSE_FILTER_STOP
	_mill_info.text = "Now: %s." % _effect_text(d)
	if n == null:
		_mill_cost.text = "Fully upgraded."
		_mill_button.visible = false
	else:
		_mill_button.visible = true
		_mill_cost.text = "Next: %s (%s)
Cost: %s" % [n.display_name, _effect_text(n), _cost_text(n.cost)]
		_mill_button.text = "Repair" if m.is_broken() else "Upgrade"
		_mill_button.disabled = not m.can_upgrade()


## The dock hangs from the rock tip, which moves whenever the island is laid out.
func _place_dock() -> void:
	_dock.offset_top = terrarium.dock_top_y() * _k()
	_dock.offset_bottom = terrarium.dock_top_y() * _k()
	_place_mill_panel()


## Puts the windmill panel on the island, beside the windmill, inside the visible outline.
func _place_mill_panel() -> void:
	if _mill_panel == null or terrarium.windmill == null or terrarium.mask_polygon().is_empty():
		return
	var size := Vector2(258, 200)
	var k := _k()
	var hull := PackedVector2Array()
	for p in terrarium.mask_polygon():
		hull.append(terrarium.to_global(p) * k)
	var mill := terrarium.to_global(terrarium.windmill.position) * k
	# The avoid box below was measured on the original 88 px tiles; the windmill is smaller now.
	var s := terrarium.scale.x * k * Tuning.TILE_SCALE
	var avoid := Rect2(mill + Vector2(-110, -250) * s, Vector2(220, 300) * s)
	var best := Vector2(170, 170)
	var best_d := INF
	var b := Rect2(hull[0], Vector2.ZERO)
	for p in hull:
		b = b.expand(p)
	var x := b.position.x
	while x <= b.end.x - size.x:
		var y := b.position.y
		while y <= b.end.y - size.y:
			var r := Rect2(Vector2(x, y), size)
			var inside := true
			for corner in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
				if not Geometry2D.is_point_in_polygon(corner, hull):
					inside = false
					break
			if inside and not r.intersects(avoid):
				var d := (r.get_center() - mill).length()
				if d < best_d:
					best_d = d
					best = r.position
			y += 16.0
		x += 16.0
	_mill_panel.offset_left = best.x
	_mill_panel.offset_top = best.y
