extends CanvasLayer
## A single compact dock under the terrarium (info, time, tools, light dial,
## species palette) plus the journal overlay. Built in code to keep the scene simple.
## Kept small on purpose: in desktop mode only the dock and the glass box are clickable.

signal move_pressed
signal quit_pressed

var terrarium: Terrarium

var _root: Control
var _dock: PanelContainer
var _grip: WindowGrip
var _dock_top := 0.0 # where the dock wants to hang (just under the rock tip), HUD px
var _clock: Label
var _speed_btn: Button
var _money_label: Label
var _info: Label
var _toast: Label
var _toast_tween: Tween
var _creature_row: HFlowContainer
var _lamp_slider: HSlider
var _tool_buttons := {}  # tool name -> Button
var _journal_panel: PanelContainer
var _journal_title: Label
var _journal_list: VBoxContainer
var _panels: Array[Control] = []
var _book_layer: CanvasLayer
var _debug_panel: DebugPanel
var _book: BookPanel
var _edit_btn: TextureButton  ## the mode icon in the corner while Remove or Move is on: click it to end the mode
## Told when the book opens or closes (the click-through shape follows it).
signal book_changed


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
	_build_panels()
	Journal.changed.connect(_on_journal_changed)
	Economy.money_changed.connect(_on_money_changed)
	TimeSystem.speed_changed.connect(_on_time_changed)
	_on_journal_changed()
	_on_money_changed()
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
	Settings.changed.connect(_fit_dock_later)
	_fit_dock_later()
	t.manual_placement_changed.connect(_apply_manual_visibility)
	# The dock hangs from a fixed spot just under the island so the click-through
	# mask can join it to the rock tip, whatever its height.
	_place_dock()
	t.layout_changed.connect(_place_dock)
	t.home_clicked.connect(open_home)
	t.building_clicked.connect(func(id: String) -> void: _book.open(id))
	_book.terrarium = t
	Hints.attach(t, _book)
	t.ui_outside_click = _on_outside_click
	t.edit_changed.connect(_on_edit_changed)
	t.placement_changed.connect(func(on: bool) -> void:  # placing: the book and the debug panel step out of the way
		if on:
			_book.close()
			_debug_panel.visible = false)
	Visits.candidate_clicked.connect(func(_v: Person) -> void:
		_book.open("main", "residents")
		_book.show_detail("cand"))
	_refresh_tool_buttons()
	_apply_manual_visibility()


## The HUD is laid out in real screen pixels (text and buttons stay as large and crisp as they
## are at any window size), while the game underneath is a small pixel canvas magnified by the
## whole-number window scale. This layer is therefore drawn 1/scale, and every position that
## crosses between the two (the dock, hit tests, the click-through shape)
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
	if _book.is_open() and _book.screen_rect().has_point(p):
		return true
	if _edit_btn != null and _edit_btn.visible and _to_canvas(_edit_btn.get_global_rect()).has_point(p):
		return true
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


func _on_money_changed(_money := 0) -> void:
	_money_label.text = Economy.money_text(Economy.money)


## Time state was loaded or the speed changed: refresh everything that mirrors it.
func _on_time_changed() -> void:
	_update_speed_label()
	_lamp_slider.set_value_no_signal(TimeSystem.lamp)
	_update_clock()


## Palette rows and the scoop only exist while manual placement is allowed.
func _apply_manual_visibility() -> void:
	var on := terrarium != null and terrarium.allow_manual_placement
	_creature_row.visible = on
	_tool_buttons["remove"].visible = on
	_fit_dock_later()


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_J:
		_journal_panel.visible = not _journal_panel.visible
	elif k.keycode == KEY_R:
		_book.toggle("main", "residents")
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
	_dock.resized.connect(_apply_dock_top)
	_dock.add_theme_stylebox_override("panel", _panel_box())
	_panels.append(_dock)
	# The resize grip sits on the dock's bottom-right corner (inside the clickable shape, above the dock's contents).
	_grip = WindowGrip.new()
	_root.add_child(_grip)
	_dock.item_rect_changed.connect(_place_grip)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_dock.add_child(col)

	_info = Label.new()
	_info.clip_text = true
	_info.custom_minimum_size = Vector2(0, 0)  # the dock sets its own width (see _fit_dock)
	col.add_child(_info)

	# System row: clock, speed, journal, save, move, quit.
	var sys := HFlowContainer.new()
	sys.add_theme_constant_override("h_separation", 8)
	sys.add_theme_constant_override("v_separation", 2)
	col.add_child(sys)
	_clock = Label.new()
	sys.add_child(_clock)
	_speed_btn = Button.new()
	_speed_btn.pressed.connect(TimeSystem.cycle_speed)
	sys.add_child(_speed_btn)
	var clock_btn := Button.new()
	clock_btn.tooltip_text = "How long a day lasts: 10 minutes to 1 hour of real time, or follow your computer's clock"
	var refresh_clock := func() -> void: clock_btn.text = Settings.clock_name()
	refresh_clock.call()
	clock_btn.pressed.connect(Settings.cycle_clock)
	Settings.changed.connect(refresh_clock)
	sys.add_child(clock_btn)
	_money_label = Label.new()
	_money_label.tooltip_text = "Money: earned when visitors buy from the shop, spent on upgrades"
	_money_label.mouse_filter = Control.MOUSE_FILTER_STOP
	sys.add_child(_money_label)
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
	var hints_btn := Button.new()
	hints_btn.tooltip_text = "Little one-time hints that point out what to do next. Click to turn them on or off"
	var refresh_hints := func() -> void: hints_btn.text = "Hints: " + ("On" if Settings.hints_enabled else "Off")
	refresh_hints.call()
	hints_btn.pressed.connect(func() -> void: Settings.set_hints_enabled(not Settings.hints_enabled))
	Settings.changed.connect(refresh_hints)
	sys.add_child(hints_btn)
	var replay_btn := Button.new()
	replay_btn.text = "Replay hints"
	replay_btn.tooltip_text = "Show the hints again from the start"
	replay_btn.pressed.connect(func() -> void:
		Settings.set_hints_enabled(true)
		Hints.replay())
	sys.add_child(replay_btn)
	var season_btn := Button.new()
	season_btn.tooltip_text = "Season: Auto follows your calendar, or pick one. Only changes how the island looks"
	var refresh_season := func() -> void: season_btn.text = "Season: " + Settings.season_name().capitalize()
	refresh_season.call()
	season_btn.pressed.connect(Settings.cycle_season)
	Settings.changed.connect(refresh_season)
	sys.add_child(season_btn)
	var hemi_btn := Button.new()
	hemi_btn.tooltip_text = "Which half of the world the seasons follow"
	var refresh_hemi := func() -> void: hemi_btn.text = "South" if Settings.hemisphere == 1 else "North"
	refresh_hemi.call()
	hemi_btn.pressed.connect(Settings.toggle_hemisphere)
	Settings.changed.connect(refresh_hemi)
	sys.add_child(hemi_btn)
	var weather_btn := Button.new()
	weather_btn.tooltip_text = "Rain, snow and cloudy days. Only changes how the island looks"
	var refresh_weather := func() -> void: weather_btn.text = "Weather: " + ("On" if Settings.weather_on else "Off")
	refresh_weather.call()
	weather_btn.pressed.connect(Settings.toggle_weather)
	Settings.changed.connect(refresh_weather)
	sys.add_child(weather_btn)
	var journal_btn := Button.new()
	journal_btn.text = "Journal (J)"
	journal_btn.pressed.connect(func() -> void: _journal_panel.visible = not _journal_panel.visible)
	sys.add_child(journal_btn)
	var residents_btn := Button.new()
	residents_btn.text = "Residents (R)"
	residents_btn.pressed.connect(func() -> void: _book.toggle("main", "residents"))
	sys.add_child(residents_btn)
	var save_btn := Button.new()
	save_btn.text = "Save"
	save_btn.pressed.connect(func() -> void:
		show_toast("Saved." if SaveSystem.save_game() else "Could not save."))
	sys.add_child(save_btn)
	var move_btn := Button.new()
	move_btn.text = "Move"
	move_btn.tooltip_text = "Hold and drag to move the terrarium around your desktop (or drag the island itself with the right mouse button)"
	move_btn.button_down.connect(move_pressed.emit)
	sys.add_child(move_btn)
	var quit_btn := Button.new()
	quit_btn.text = "Quit"
	quit_btn.pressed.connect(quit_pressed.emit)
	sys.add_child(quit_btn)

	# Tools row.
	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation", 8)
	tools.add_theme_constant_override("v_separation", 2)
	col.add_child(tools)
	var tl := Label.new()
	tl.text = "Tools:"
	tools.add_child(tl)
	# The watering can still works (it is the default tool) but has no button any more.
	for entry in [["remove", "Scoop"]]:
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
	_creature_row = _palette_row(col, "Critters")


func _palette_row(parent: Control, title: String) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 2)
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
	_journal_panel.visibility_changed.connect(func() -> void:
		var room := _root.size - Vector2(48, 48)
		_journal_panel.custom_minimum_size = Vector2(minf(560.0, room.x), minf(420.0, room.y)))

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
	for row in [_creature_row]:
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
		_creature_row.add_child(b)
	_fit_dock_later()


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
		title.text = "%s  (creature)" % sp.display_name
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


## The dock hangs from the rock tip, which moves whenever the island is laid out.
func _place_dock() -> void:
	_dock_top = terrarium.dock_top_y() * _k()
	_apply_dock_top()
	_fit_dock()


## The dock is as wide as its widest row would be on one line, but never wider than the window: past that the rows wrap
## (they are flow containers), so nothing is cut off at the sides at small window scales.
func _fit_dock() -> void:
	if _dock == null or _root == null:
		return
	var want := 320.0
	for row in _dock.get_child(0).get_children():
		if row is FlowContainer and row.visible:
			var sep := float(row.get_theme_constant("h_separation"))
			var w := 0.0
			var n := 0
			for c in row.get_children():
				if c is Control and c.visible:
					w += c.get_combined_minimum_size().x
					n += 1
			want = maxf(want, w + sep * maxf(n - 1, 0))
	var pad := _dock.get_theme_stylebox("panel").get_minimum_size().x
	var avail := _root.size.x - 8.0
	var w := minf(want + pad, avail)
	_dock.custom_minimum_size.x = w
	_dock.anchor_left = 0.5  # centred on the window: explicit offsets, not the grow direction
	_dock.anchor_right = 0.5
	_dock.offset_left = -w * 0.5
	_dock.offset_right = w * 0.5


func _fit_dock_later() -> void:
	_fit_dock.call_deferred()



# ---------------------------------------------------------------- home building panel

func _build_panels() -> void:
	_debug_panel = DebugPanel.new()
	_root.add_child(_debug_panel)
	_debug_panel.setup(_panel_box())
	PanelFit.wrap(_debug_panel, 430)
	_panels.append(_debug_panel)
	# The book lives in its own layer at game-pixel scale (NOT the real-pixel HUD): it is magnified like the island, so it is
	# pixel-perfect at every window scale. It is only in the tree while open.
	_book_layer = CanvasLayer.new()
	_book_layer.layer = 6
	add_child(_book_layer)
	_book = BookPanel.new()
	_book.host = _book_layer
	_book.opened.connect(func() -> void: book_changed.emit())
	_book.closed.connect(func() -> void: book_changed.emit())
	Home.completed.connect(func(id: String) -> void:
		show_toast("%s is finished!" % Home.stage_data(id).get("name", id), 5.0))


## True while a big panel is open (the whole window is then clickable, not only the island).
func is_modal_open() -> bool:
	return _journal_panel.visible or _debug_panel.visible or (terrarium != null and terrarium.placement != null and terrarium.placement.active) \
		or (terrarium != null and terrarium.paint != null and terrarium.paint.active) \
		or (terrarium != null and terrarium.edit != null and terrarium.edit.active())


## Remove or Move started or ended: the book steps aside and a small icon of the mode shows in the bottom-left corner (click it to end the mode).
func _on_edit_changed(on: bool) -> void:
	if on:
		_book.close()
		_debug_panel.visible = false
		if _edit_btn == null:
			_edit_btn = TextureButton.new()
			_edit_btn.ignore_texture_size = true
			_edit_btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
			_edit_btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			_edit_btn.pressed.connect(func() -> void: terrarium.edit.stop())
			_root.add_child(_edit_btn)
		var icon := "res://art/ui/icon_%s.png" % terrarium.edit.mode
		_edit_btn.texture_normal = load(icon) as Texture2D if ResourceLoader.exists(icon) else null
		_edit_btn.tooltip_text = "End %s mode (Esc or right-click)" % terrarium.edit.mode
		var k := _k()
		_edit_btn.size = Vector2(16, 16) * k
		_edit_btn.position = Vector2(4.0 * k, _root.size.y - 20.0 * k)
		_edit_btn.visible = true
	elif _edit_btn != null:
		_edit_btn.visible = false


func open_home() -> void:
	_book.open("main", "home")


## The book's area in game pixels while it is open (empty otherwise): part of the click-through shape.
func book_rect() -> Rect2:
	return _book.screen_rect() if _book.is_open() else Rect2()


## A click on the island while the book is open closes it (the click itself still counts, so another building opens its own chapter).
func _on_outside_click() -> void:
	if _book.is_open():
		_book.close()


## Hangs the dock under the rock tip, but never lower than the window allows: in a small window it moves up over the island
## rather than off the bottom (where its buttons, including the window-size one, could no longer be reached).
func _place_grip() -> void:
	if _grip != null and _dock != null:
		_grip.position = (_dock.position + _dock.size - _grip.size - Vector2(3, 3)).round()


func _apply_dock_top() -> void:
	if _dock == null or _root == null or terrarium == null:
		return
	var top := maxf(0.0, minf(_dock_top, _root.size.y - _dock.size.y - 2.0))
	if is_equal_approx(_dock.offset_top, top) and is_equal_approx(_dock.offset_bottom, top):
		return
	_dock.offset_top = top
	_dock.offset_bottom = top
	terrarium.hull_changed()  # the click-through shape follows the dock
