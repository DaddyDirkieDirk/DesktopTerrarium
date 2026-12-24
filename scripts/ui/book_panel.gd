class_name BookPanel
extends Control
## THE BOOK: the one small panel for everything the player decides. A fixed size in GAME pixels (content/ui/book.json), magnified
## by the window scale like the island, so it is pixel-perfect and fits at every scale. A bookmark per BUILT building down its
## left edge, a few pages per chapter turned with the arrows, the money (a placeholder spot) in the header.
##
## Cost while closed: nothing. The panel is NOT in the scene tree, no signal is connected, no timer runs. Everything updates from
## signals (coalesced into one repaint) while it is open; no _process anywhere. See ART_GUIDE.md (UI) and content/ui/book.json.

signal opened
signal closed

const TAB_W := 20  # the bookmark strip left of the panel, game px
const PAD := 8  # the 9-slice margin of the panel art
var _cw := 232  # width the page content may use: the panel minus padding and the scroll bar (set from the panel size)

var cfg := {}
var chapter := "main"
var page := 0
## Set by the HUD: add_child / remove_child target while opening and closing.
var host: CanvasLayer
## Set by the HUD: the Place button starts the placement mode here.
var terrarium: Terrarium

var _panel: NinePatchRect
var _title: Label
var _header: HBoxContainer
var _footer: HBoxContainer
var _tabs: Control
var _scroll: ScrollContainer
var _body: VBoxContainer
var _page_label: Label
var _left: TextureButton
var _right: TextureButton
var _pulse_on := false  ## a hint wants the way to the stall highlighted: the right arrow, then the Place button
var _pulse_tween: Tween
var _stall_place_btn: Button
var _upgrade_btn: Button  ## the Home page's Upgrade button (tests press it)
var _picker: UpgradePicker  ## the look window while it is open
var _money := MoneyDisplay.new()
var _refresh_timer: Timer  # coalesces signals into one repaint; also the slow tick for the construction bar
var _confirming := ""  # resident id whose "Ask to leave" waits for a second click
var _swap := ""  # "", "pick" (who moves out?), "confirm"
var _swap_leaver: Person
var _detail := ""  ## "" = the grid, "cand" = the waiting arrival's card, else a resident id: that resident's card


func _init() -> void:
	var f := FileAccess.get_file_as_string("res://content/ui/book.json")
	var parsed: Variant = JSON.parse_string(f)
	cfg = parsed if parsed is Dictionary else {}
	var ps: Array = cfg.get("panel", [176, 128])
	var panel_size := Vector2(float(ps[0]), float(ps[1]))
	_cw = int(panel_size.x) - 2 * (PAD - 2) - 4
	theme = BookTheme.make(int(cfg.get("font_size", 8)))
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	size = Vector2(TAB_W + panel_size.x, panel_size.y)
	custom_minimum_size = size
	position = ((Tuning.WINDOW_SIZE - size) * 0.5).floor()
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_tabs = Control.new()
	_tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tabs)
	_panel = NinePatchRect.new()
	_panel.texture = BookTheme.tex("book_panel")
	for side in ["left", "right", "top", "bottom"]:
		_panel.set("patch_margin_" + side, PAD)
	_panel.position = Vector2(TAB_W, 0)
	_panel.size = panel_size
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, PAD - 2)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	margin.add_child(col)

	_header = HBoxContainer.new()
	col.add_child(_header)
	_title = Label.new()
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.clip_text = true
	_header.add_child(_title)
	var mc: Dictionary = cfg.get("money", {})
	_money.configure(mc)
	var close_btn := Button.new()
	close_btn.text = "x"
	close_btn.custom_minimum_size = Vector2(10, 10)
	close_btn.pressed.connect(close)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.gui_input.connect(_on_scroll_input)  # drag with the left button on empty page space (the mouse wheel and the thin bar work as they are)
	col.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.custom_minimum_size = Vector2(_cw, 0)
	_scroll.add_child(_body)

	_footer = HBoxContainer.new()
	col.add_child(_footer)
	_left = _arrow("book_arrow_left", -1)
	_page_label = Label.new()
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right = _arrow("book_arrow_right", 1)
	_footer.add_child(_left)
	_footer.add_child(_page_label)
	_footer.add_child(_right)
	# The money component goes where the data says (header_right or footer_left); the close button ends the header.
	match str(mc.get("slot", "header_right")):
		"footer_left":
			_footer.add_child(_money)
			_footer.move_child(_money, 0)
		_:
			_header.add_child(_money)
	_header.add_child(close_btn)

	_refresh_timer = Timer.new()
	_refresh_timer.one_shot = true
	_refresh_timer.wait_time = 0.25
	_refresh_timer.timeout.connect(_rebuild)
	add_child(_refresh_timer)


func _arrow(tex_name: String, dir: int) -> TextureButton:
	var b := TextureButton.new()
	b.texture_normal = BookTheme.tex(tex_name)
	b.custom_minimum_size = Vector2(8, 8)
	b.pressed.connect(func() -> void: turn(dir))
	return b


# ------------------------------------------------------------------ open, close, chapters, pages

func is_open() -> bool:
	return is_inside_tree()


## The area the book occupies, in game pixels (for the click-through shape and for "is the mouse over the book").
func screen_rect() -> Rect2:
	return Rect2(position, size)


## The chapters that exist now: one per BUILT building, in build order. The main building is always there.
func chapters() -> Array[String]:
	var out: Array[String] = ["main"]
	for s in Kiosk.stalls:
		out.append(s.po.def_id)
	if Workshop.exists():
		out.append("workshop")
	if terrarium != null and terrarium.stand() != null:
		out.append("groundskeeper")
	if Restaurant.exists():
		out.append("restaurant")
	if Pets.house() != null:
		out.append(Pets.HOUSE)
	return out


func _pages() -> Array:
	return (cfg.get("chapters", {}).get(chapter, {}) as Dictionary).get("pages", [])


## Open the book on a chapter (and a page id, e.g. "residents"). Already open: just switch.
func open(chapter_id := "main", page_id := "") -> void:
	if not (cfg.get("chapters", {}) as Dictionary).has(chapter_id):
		chapter_id = "main"
	chapter = chapter_id
	page = 0
	var pages := _pages()
	for i in pages.size():
		if str(pages[i]["id"]) == page_id:
			page = i
	_detail = ""
	_swap = ""
	_confirming = ""
	if not is_inside_tree():
		if host == null:
			return
		host.add_child(self)
		_connect_signals(true)
		opened.emit()
		Hints.fire("book_open")
	_rebuild()


## Opens a card on the Residents page: "cand" = the waiting arrival, or a resident id.
func show_detail(what: String) -> void:
	_detail = what
	if is_inside_tree():
		_rebuild()


func close() -> void:
	if not is_inside_tree():
		return
	_connect_signals(false)
	_refresh_timer.stop()
	if is_instance_valid(_picker):
		_picker.queue_free()
		_picker = null
	host.remove_child(self)
	for c in _body.get_children():
		c.queue_free()
	closed.emit()


func toggle(chapter_id := "main", page_id := "") -> void:
	if is_open() and (page_id == "" or str(_pages()[page]["id"]) == page_id):
		close()
	else:
		open(chapter_id, page_id)


func turn(dir: int) -> void:
	var n := _pages().size()
	if n == 0:
		return
	page = clampi(page + dir, 0, n - 1)
	_swap = ""
	_confirming = ""
	_detail = ""
	_rebuild()


func _connect_signals(on: bool) -> void:
	for sig: Signal in [Home.changed, Economy.changed, Residents.changed, Visits.changed, Kiosk.changed, Restaurant.changed, Worksites.changed, Workshop.changed, Chronicle.changed, Pets.changed]:
		if on and not sig.is_connected(_soon):
			sig.connect(_soon)
		elif not on and sig.is_connected(_soon):
			sig.disconnect(_soon)


## Something the open page shows changed: repaint once, a quarter of a second from now (many signals, one rebuild).
func _soon() -> void:
	if is_inside_tree() and _refresh_timer.is_stopped():
		_refresh_timer.start(0.25)


func _unhandled_input(event: InputEvent) -> void:
	if not is_inside_tree():
		return
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ building the page

func _rebuild() -> void:
	if not is_inside_tree():
		return
	var keep := _scroll.scroll_vertical
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	_rebuild_tabs()
	var pages := _pages()
	var pid := str(pages[page]["id"]) if page < pages.size() else ""
	var cname := str((cfg["chapters"][chapter] as Dictionary).get("name", chapter))
	_title.text = "%s: %s" % [cname, str(pages[page]["name"]) if page < pages.size() else ""]
	_page_label.text = "%d / %d" % [page + 1, maxi(1, pages.size())]
	_left.disabled = page <= 0
	_right.disabled = page >= pages.size() - 1
	_left.modulate.a = 0.35 if _left.disabled else 1.0
	_right.modulate.a = 0.35 if _right.disabled else 1.0
	match pid:
		"home":
			_page_home()
		"residents":
			_page_residents()
		"stall":
			_page_stall()
		"workshop":
			_page_workshop()
		"ground":
			_page_ground()
		"restaurant":
			_page_restaurant()
		"pets":
			_page_pets()
		"goals":
			_page_goals()
		"log":
			_page_log()
	_restore_scroll.call_deferred(keep)
	_apply_pulse()
	# While the main building is under construction the progress bar needs a slow tick (the one timer, only while open).
	if Home.building != "" and pid == "home":
		_refresh_timer.start(2.0)


## Drag-to-scroll: pressing on empty page space and moving up or down scrolls the page. Event driven, nothing runs per frame.
func _on_scroll_input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_scroll.scroll_vertical -= int(mm.relative.y)


func _restore_scroll(v: int) -> void:
	if is_inside_tree():
		_scroll.scroll_vertical = v


func _rebuild_tabs() -> void:
	for c in _tabs.get_children():
		_tabs.remove_child(c)
		c.queue_free()
	var y := 6
	for id in chapters():
		var ch: Dictionary = cfg["chapters"][id]
		var b := TextureButton.new()
		b.texture_normal = BookTheme.tex("bookmark_tab")
		b.position = Vector2(0 if id == chapter else 2, y)
		b.size = Vector2(24, 16)
		b.modulate = Color.WHITE if id == chapter else Color(0.8, 0.8, 0.8)
		b.tooltip_text = str(ch.get("name", id))
		b.pressed.connect(func() -> void: open(id))
		var icon := TextureRect.new()
		icon.texture = BookTheme.tex(str(ch.get("icon", "")))
		icon.position = Vector2(1, 0)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(icon)
		_tabs.add_child(b)
		y += 18


# ------------------------------------------------------------------ little builders

func _text(text: String, soft := false, color := Color.TRANSPARENT) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(_cw, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if soft:
		l.add_theme_color_override("font_color", BookTheme.INK_SOFT)
	if color != Color.TRANSPARENT:
		l.add_theme_color_override("font_color", color)
	_body.add_child(l)
	return l


## A row of icon + text pairs ([texture, "text", tooltip]), e.g. the store's stock per resource.
func _icon_row(items: Array, soft := false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	_body.add_child(row)
	for it in items:
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 1)
		pair.mouse_filter = Control.MOUSE_FILTER_PASS
		pair.tooltip_text = str(it[2]) if (it as Array).size() > 2 else ""
		if it[0] != null:
			var t := TextureRect.new()
			t.texture = it[0]
			t.stretch_mode = TextureRect.STRETCH_KEEP
			t.custom_minimum_size = Vector2(16, 16)
			t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			t.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pair.add_child(t)
		var l := Label.new()
		l.text = str(it[1])
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if soft:
			l.add_theme_color_override("font_color", BookTheme.INK_SOFT)
		pair.add_child(l)
		row.add_child(pair)
	return row


func _button(text: String, cb: Callable, parent: Node = null, disabled := false, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	b.tooltip_text = tip
	b.pressed.connect(cb)
	(parent if parent != null else _body).add_child(b)
	return b


func _gap(px := 3) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, px)
	_body.add_child(c)


static func _hours_text(seconds: float) -> String:
	var m := int(ceil(seconds / 60.0))
	if m >= 60:
		return "%d h %02d min" % [m / 60, m % 60]
	return "%d min" % m


# ------------------------------------------------------------------ page: Home

func _page_home() -> void:
	var cur := Home.current()
	_text(str(cur.get("name", "Home")))
	_text(str(cur.get("description", "")), true)
	_icon_row([[null, "Lives here %d/%d" % [Residents.main_building_count(), Home.resident_cap()], "Residents who live in the main building / its places"],
		[null, "Island %d/%d" % [Residents.resident_count(), Residents.resident_cap()], "All residents / all places (the main building and the other buildings; keepers not counted)"]], true)
	_text("Carry +%d each." % Home.carry_bonus(), true)
	var stock_items: Array = []
	for r in Content.resource_order:
		stock_items.append([Content.resource_icon(r), "%d/%d" % [Economy.stock_of(r), Economy.capacity()], "%s in the store (it holds %d of each)" % [Content.resource_name(r), Economy.capacity()]])
	_icon_row(stock_items)
	_building_list()
	_gap()
	if Home.building != "":
		var b := Home.stage_data(Home.building)
		_text("Building: %s - %s left (counts real play time)" % [b["name"], _hours_text(Home.remaining_seconds())])
		var bar := ProgressBar.new()
		bar.max_value = 1.0
		bar.step = 0.001
		bar.value = Home.fraction()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(_cw, 6)
		_body.add_child(bar)
	else:
		_text("Nothing is being built." if not Home.options().is_empty() else "Fully upgraded.")
	for id in Home.options():
		_gap(4)
		_option(id)


## The next upgrade: what it is, what it gives, what it needs, and ONE Upgrade button with its price. A level with several looks asks which one
## in a window first (see _open_picker); the looks never change what the building does.
func _option(id: String) -> void:
	var d := Home.stage_data(id)
	_text("Next: %s (%s)" % [d["name"], _hours_text(float(d["build_hours"]) * 3600.0)])
	var perk := Home.perk_text(id)
	_text(str(d["description"]) + ("\nGives: " + perk + "." if perk != "" else ""), true)
	for r in Home.requirement_status(id):
		_text(("[x] " if r["ok"] else "[ ] ") + Home.requirement_text(r), false, BookTheme.GOOD if r["ok"] else BookTheme.BAD)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	_body.add_child(row)
	_upgrade_btn = _button("Upgrade", func() -> void: _on_upgrade(id), row, not Home.can_start(id), "\n".join(Home.blockers(id)))
	_price(row, int(d["cost"]))


## The Upgrade button was pressed: pick a look first if there is a choice, else just start.
func _on_upgrade(id: String) -> void:
	if not Home.can_start(id):
		return
	if Home.needs_choice(id):
		_open_picker(id)
	else:
		Home.start(id)


## The look window over the whole book: the looks of the upgrade side by side. Choosing one pays and starts; Cancel changes nothing.
func _open_picker(id: String) -> void:
	if is_instance_valid(_picker):
		_picker.queue_free()
	var d := Home.stage_data(id)
	var looks := Home.looks_of(id)
	var sheet := Art.sheet(Home.sheet_id)
	var shown: Array = []
	var crop := Rect2i()
	var any := false
	if sheet != null and sheet.image != null:
		for l in looks:
			var used := sheet.image.get_region(Rect2i(sheet.region(int(l["frame"])))).get_used_rect()
			if used.size != Vector2i.ZERO:
				crop = used if not any else crop.merge(used)
				any = true
	for l in looks:
		var tex: Texture2D = null
		if sheet != null and any:
			var at := AtlasTexture.new()
			at.atlas = sheet.texture
			var fr := sheet.region(int(l["frame"]))
			at.region = Rect2(fr.position + Vector2(crop.position), Vector2(crop.size))
			tex = at
		shown.append({"id": l["id"], "name": l["name"], "texture": tex})
	_picker = UpgradePicker.new()
	_picker.setup("Upgrade to %s" % str(d["name"]), int(d["cost"]), shown)
	_picker.chosen.connect(func(look: String) -> void: Home.start(id, look))
	_panel.add_child(_picker)


# ------------------------------------------------------------------ page: Residents (and arrivals)

const RES_DIR := "res://art/ui/residents/"
const SLOT := 36  ## a resident's slot in the grid, game px: the 32x32 portrait (16x16 idle frame at zoom 2) inside a 2 px frame
const GRID_COLUMNS := 5  ## 5 x 2 slots hold the largest resident count (Tuning.MAX_RESIDENTS = 10): 188 x 74 px of the 232 x ~170 page


static func res_tex(name: String) -> Texture2D:
	var path := RES_DIR + name + ".png"
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


## The Goals page: the open goals with a progress bar and the reward, then the titles earned so far.
func _page_goals() -> void:
	var open := Chronicle.open_goals()
	if open.is_empty():
		_text("Every goal is done. Well played!", true)
	for gl in open:
		var p := Chronicle.progress(gl)
		var cur := mini(int(p[0]), int(p[1]))
		_text(str(gl.get("name", "")))
		_text(str(gl.get("desc", "")), true)
		var bar := ProgressBar.new()
		bar.min_value = 0
		bar.max_value = maxi(1, int(p[1]))
		bar.value = cur
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(_cw, 6)
		_body.add_child(bar)
		_text("%d / %d   Reward: %s" % [cur, int(p[1]), Chronicle.reward_text(gl)], true)
		_gap(4)
	_text("Done: %d of %d" % [Chronicle.done.size(), Chronicle.goals.size()], true)
	if not Chronicle.titles.is_empty():
		_text("Titles: %s" % ", ".join(PackedStringArray(Chronicle.titles)), false, BookTheme.GOOD)


## The Logbook page: the last days, newest first, one short line per thing worth noting.
func _page_log() -> void:
	var days := Chronicle.log_days()
	if days.is_empty():
		_text("Nothing written yet. Today's story starts here.", true)
	for d in days:
		_text("Day %d" % int(d["day"]), false, BookTheme.INK_SOFT)
		for line in d["lines"]:
			_text("- " + str(line))
		_gap(4)


## The Residents page: a grid of portraits (a free place is a silhouette, a waiting arrival has its own frame); a click opens the detail card in the same panel.
func _page_residents() -> void:
	var cand: Person = Visits.candidate_node
	if cand != null and not is_instance_valid(cand):
		cand = null
	if _detail == "cand" and cand == null:
		_detail = ""
	var shown: Person = null
	if _detail != "" and _detail != "cand":
		for m in Residents.members:
			if is_instance_valid(m) and (m as Person).resident_id == _detail:
				shown = m as Person
		if shown == null:
			_detail = ""
	if _detail == "cand":
		_detail_card(cand, true)
		return
	if shown != null:
		_detail_card(shown, false)
		return
	_residents_grid(cand)
	_work_objects_section()


func _residents_grid(cand: Person) -> void:
	var people: Array[Person] = []
	for m in Residents.members:
		if is_instance_valid(m) and m is Person and not Residents.is_building_resident((m as Person).archetype):
			people.append(m as Person)
	var top := HBoxContainer.new()
	_body.add_child(top)
	var n := Residents.resident_count()
	var cap := Residents.resident_cap()
	var t := _tiny("%d / %d" % [n, cap])
	t.tooltip_text = "Residents / places"
	top.add_child(t)
	_gap(2)
	var grid := GridContainer.new()
	grid.columns = GRID_COLUMNS
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	_body.add_child(grid)
	for p in people:
		_slot(grid, p, false)
	if cand != null:
		_slot(grid, cand, true)
	var total := maxi(cap, people.size() + (1 if cand != null else 0))
	for i in total - people.size() - (1 if cand != null else 0):
		var e := TextureRect.new()
		e.texture = res_tex("slot_empty")
		e.tooltip_text = "A free place"
		grid.add_child(e)


## One slot: frame, portrait, up to two badges (new arrival, needs a work object), and a flat button over it that opens the card.
func _slot(grid: Control, p: Person, waiting: bool) -> void:
	var root := Control.new()
	root.custom_minimum_size = Vector2(SLOT, SLOT)
	grid.add_child(root)
	var frame := TextureRect.new()
	frame.texture = res_tex("slot_candidate" if waiting else "slot_frame")
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(frame)
	var por := CharacterPortrait.new(2)
	por.show_person(p.archetype)
	por.position = Vector2(2, 2)
	root.add_child(por)
	var badges := []
	if waiting or Residents.is_new(p):
		badges.append("badge_new")
	if not waiting and not Worksites.owed(p.archetype).is_empty():
		badges.append("badge_work")
	for i in mini(2, badges.size()):
		var b := TextureRect.new()
		b.texture = res_tex(str(badges[i]))
		b.position = Vector2(2 if i == 0 else SLOT - 10, 2)
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(b)
	var btn := Button.new()
	btn.flat = true
	btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn.tooltip_text = "%s%s" % [p.display_name, " (waiting at the dock)" if waiting else ""]
	btn.pressed.connect(func() -> void:
		_detail = "cand" if waiting else p.resident_id
		if not waiting:
			Residents.mark_seen(p)
		_rebuild())
	root.add_child(btn)


func _back_row() -> void:
	var row := HBoxContainer.new()
	_body.add_child(row)
	_button("< Back", func() -> void:
		_detail = ""
		_swap = ""
		_confirming = ""
		_rebuild(), row)


## A resident's (or the arrival's) card inside the same panel: portrait, name, job, description, the three favourite activities, and the actions.
func _detail_card(p: Person, waiting: bool) -> void:
	_back_row()
	var row := HBoxContainer.new()
	_body.add_child(row)
	var portrait := CharacterPortrait.new(4)
	portrait.show_person(p.archetype)
	row.add_child(portrait)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var nm := Label.new()
	nm.text = p.display_name
	col.add_child(nm)
	var job := job_row(p.archetype)
	col.add_child(job)
	var fav := HBoxContainer.new()
	fav.add_theme_constant_override("separation", 2)
	col.add_child(fav)
	for aid in Residents.archetype(p.archetype).get("favourites", []):
		var tr := TextureRect.new()
		tr.texture = res_tex("act_" + str(aid))
		tr.tooltip_text = str(Residents.activity(str(aid)).get("name", aid))
		tr.mouse_filter = Control.MOUSE_FILTER_STOP
		fav.add_child(tr)
	if not waiting:
		var home := Residents.house_for(p)
		_text("Lives in the %s." % (str(Content.placeables[home.def_id].get("name", home.def_id)).to_lower() if home != null else "main building"), true)
	_text(str(Residents.archetype(p.archetype).get("description", "")), true)
	if waiting:
		_arrival_actions(p)
	else:
		_resident_actions(p)


## The job as an icon and a name.
func job_row(arch: String) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 3)
	var j := Residents.job_for(arch)
	var tr := TextureRect.new()
	tr.texture = res_tex("job_" + str(j.get("id", "none")))
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(tr)
	var l := Label.new()
	l.text = str(j.get("name", "No job"))
	l.add_theme_color_override("font_color", BookTheme.INK_SOFT)
	hb.add_child(l)
	hb.tooltip_text = Residents.job_summary(arch)
	hb.mouse_filter = Control.MOUSE_FILTER_PASS
	return hb


func _resident_actions(p: Person) -> void:
	_gap(3)
	var owed := Worksites.owed(p.archetype)
	var br := HBoxContainer.new()
	_body.add_child(br)
	if not owed.is_empty() and not Workshop.exists():
		_text("Needs a work object. Build the workshop so Markus can set it up.", true)
		owed = []
	for def_id in owed:
		var d: Dictionary = Worksites.defs[def_id]
		_button("Place %s" % str(d.get("name", def_id)).to_lower(), func() -> void: _place_work(str(def_id), p.archetype), br, terrarium == null)
		_button("Auto", func() -> void: _auto_place_work(str(def_id), p.archetype), br, terrarium == null, "Auto place")
	var br2 := HBoxContainer.new()
	_body.add_child(br2)
	_button("Find", func() -> void:
		if is_instance_valid(p):
			p.react(), br2, false, "Shows where they are")
	if Residents.can_leave(p):
		if p.asked_to_leave:
			_button("Stay", func() -> void: Residents.cancel_leave(p), br2, false, "Leaving on the evening bus. Click to let them stay.")
		elif _confirming == p.resident_id:
			_button("Sure?", func() -> void:
				_confirming = ""
				Residents.ask_to_leave(p), br2, false, "They will move out when the evening bus arrives.")
		else:
			_button("Ask to leave", func() -> void:
				_confirming = p.resident_id
				_rebuild(), br2)


## The waiting arrival: Invite and Decline (and, when the island is full, who moves out).
func _arrival_actions(cand: Person) -> void:
	var full := Residents.is_full()
	var note := Worksites.no_space_note(cand.archetype)
	if note != "":
		_text(note, true)
	if _swap == "pick":
		_text("Who should move out?", false, BookTheme.BAD)
		for p in Residents.people():
			if Residents.can_leave(p):
				_button("%s the %s" % [p.display_name, p.kind_label().to_lower()], func() -> void:
					_swap = "confirm"
					_swap_leaver = p
					_rebuild())
		_button("Back", func() -> void:
			_swap = ""
			_rebuild())
	elif _swap == "confirm" and is_instance_valid(_swap_leaver):
		_text("%s will leave right away and %s moves in. Sure?" % [_swap_leaver.display_name, cand.display_name], false, BookTheme.BAD)
		var yn := HBoxContainer.new()
		_body.add_child(yn)
		_button("Yes, swap", func() -> void:
			if is_instance_valid(_swap_leaver) and Visits.accept_candidate(_swap_leaver):
				_swap = ""
				_detail = ""
			_rebuild(), yn)
		_button("Back", func() -> void:
			_swap = "pick"
			_rebuild(), yn)
	else:
		var br := HBoxContainer.new()
		_body.add_child(br)
		_button("Invite (someone moves out)" if full else "Invite", func() -> void:
			if full:
				_swap = "pick"
				_rebuild()
			else:
				_detail = ""
				Visits.accept_candidate(), br)
		_button("Decline", func() -> void:
			_detail = ""
			Visits.dismiss_candidate(), br)


## Work objects the residents are waiting for (each with Place and Auto place), and the spare ones that stay on the island.
func _work_objects_section() -> void:
	var owed := Worksites.owed_all()
	var spares := Worksites.spares()
	if owed.is_empty() and spares.is_empty():
		return
	_gap(6)
	_text("Work objects", false, BookTheme.GOOD)
	for e in owed:
		var def_id := str(e["def_id"])
		var oname := str(Worksites.defs[def_id].get("name", def_id))
		_gap(2)
		_text("%s needs a %s" % [Residents.entry_name(str(e["archetype"])), oname.to_lower()])
		if not Workshop.exists():
			continue
		var row := HBoxContainer.new()
		_body.add_child(row)
		_button("Place", func() -> void: _place_work(def_id, str(e["archetype"])), row, terrarium == null)
		_button("Auto place", func() -> void: _auto_place_work(def_id, str(e["archetype"])), row, terrarium == null)
	if not spares.is_empty():
		_gap(3)
		var names := PackedStringArray()
		for ws in spares:
			names.append(str(ws.def.get("name", ws.id)).to_lower())
		_text("Spare, waiting for someone who needs one: %s." % ", ".join(names), true)


func _place_work(def_id: String, arch: String) -> void:
	if terrarium != null and terrarium.placement != null:
		close()
		terrarium.placement.start_worksite(def_id, arch)


func _auto_place_work(def_id: String, arch: String) -> void:
	if terrarium == null:
		return
	if Workshop.exists():
		var s := Worksites.suggest(def_id)
		if s.is_empty():
			terrarium.toast.emit("No room on the island for it.")
		else:
			Workshop.queue_worksite(def_id, arch, s["tile"], int(s["o"]))
			SaveSystem.save_game()
		_soon()
		return
	var ws := Worksites.place(def_id, arch)
	if ws == null:
		terrarium.toast.emit("No room on the island for it.")
	else:
		terrarium.hull_changed()
		SaveSystem.save_game()
	_soon()


# ------------------------------------------------------------------ building list (on the Home page)

## One row per building: icon and name, then its price, a lock (tooltip says why) or a tick when built. Clicking a free row starts placement.
func _building_list() -> void:
	_gap(4)
	_text("Buildings", false, BookTheme.GOOD)
	_stall_place_btn = null
	for entry in cfg.get("build_list", []):
		var id := str(entry["id"])
		var built := (Kiosk.is_stall_id(id) and Kiosk.by_id(id) != null) or (id == "workshop" and Workshop.exists()) \
			or (terrarium != null and bool((Content.placeables.get(id, {}) as Dictionary).get("unique", false)) and terrarium.is_placed(id))
		var need := str(Content.placeables.get(id, {}).get("unlock_resource", ""))
		var unlocked := need == "" or Residents.has_resource_job(need)
		var enabled := bool(entry.get("enabled", false)) and terrarium != null and unlocked
		var why := str(entry.get("requires", "")) if unlocked else "a resident who makes %s" % Content.resource_name(need)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		_body.add_child(row)
		var b := Button.new()
		b.icon = Content.resource_icon(str(Content.placeables.get(id, {}).get("resource", ""))) if Kiosk.is_stall_id(id) else item_icon(id)
		b.text = str(entry.get("name", id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = built or not enabled
		b.tooltip_text = "Built." if built else (str(entry.get("note", "")) if enabled else ("Needs: " + why if why != "" else "Not available yet."))
		b.pressed.connect(func() -> void: _place(id))
		row.add_child(b)
		if id == "market_stall":
			_stall_place_btn = b
		var mark := TextureRect.new()
		mark.custom_minimum_size = Vector2(8, 8)
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if built:
			mark.texture = load("res://art/ui/icon_tick.png") as Texture2D
			mark.tooltip_text = "Built."
			row.add_child(mark)
		elif not bool(entry.get("enabled", false)) or not unlocked:
			mark.texture = load("res://art/ui/icon_lock.png") as Texture2D
			mark.tooltip_text = ("Needs: " + why) if why != "" else "Not available yet."
			mark.mouse_filter = Control.MOUSE_FILTER_PASS
			row.add_child(mark)
			_price(row, int(entry.get("cost", 0)))
		else:
			_price(row, int(entry.get("cost", 0)))


func _place_from_inventory(id: String) -> void:
	if terrarium != null and terrarium.placement != null:
		close()
		terrarium.placement.start(id, {"inventory": true})


func _place(id: String) -> void:
	Hints.target_clicked("book_build")
	if terrarium != null and terrarium.placement != null:
		close()
		terrarium.placement.start(id)


# ------------------------------------------------------------------ page: Stall

func _page_stall() -> void:
	var s := Kiosk.by_id(chapter)
	if s == null:
		_text("There is no market stall.", true)
		return
	var arch := s.keeper.archetype if s.keeper != null and is_instance_valid(s.keeper) else str(s.data().get("staff", "dirk"))
	var row := HBoxContainer.new()
	_body.add_child(row)
	var portrait := CharacterPortrait.new(1)
	portrait.show_person(arch)
	row.add_child(portrait)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var name_label := Label.new()
	name_label.text = Residents.entry_name(arch)
	col.add_child(name_label)
	var status := Label.new()
	status.text = s.state_text()
	status.add_theme_color_override("font_color", BookTheme.INK_SOFT)
	col.add_child(status)
	_gap(4)
	var res := s.resource()
	_icon_row([[Content.resource_icon(res), "Shelf: %d of %d" % [s.stock, s.cap()], "On the shelf"]])
	_icon_row([[Content.resource_icon(res), "Store: %d" % Economy.stock_of(res), "In the store"]], true)
	_icon_row([[Content.coin_icon(), "%d each" % Content.resource_price(res), "Price of one"]])
	_icon_row([[Content.coin_icon(), "Earned today: %d" % s.earned_today_value(), "Coins earned today"]])
	_residents_row(s.po)
	_gap(3)
	_placed_upgrade(s.po)
	_text(str(Residents.archetype(arch).get("description", "")), true)


# ------------------------------------------------------------------ page: Ground (the Groundskeeper's stand)

func _page_ground() -> void:
	if terrarium == null or terrarium.stand() == null:
		_text("There is no Groundskeeper's stand.", true)
		return
	var arch := Groundskeeper.keeper.archetype if Groundskeeper.keeper != null and is_instance_valid(Groundskeeper.keeper) else "gunther"
	var hrow := HBoxContainer.new()
	_body.add_child(hrow)
	var portrait := CharacterPortrait.new(1)
	portrait.show_person(arch)
	hrow.add_child(portrait)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(col)
	var name_label := Label.new()
	name_label.text = Residents.entry_name(arch)
	col.add_child(name_label)
	var status := Label.new()
	status.text = Groundskeeper.state_text()
	status.add_theme_color_override("font_color", BookTheme.INK_SOFT)
	col.add_child(status)
	_residents_row(terrarium.stand())
	_gap(3)
	if Groundskeeper.has_orders():
		_text("%d tile(s) waiting to be laid." % Groundskeeper.orders.size(), true)
	_text("Pick a ground, then click or drag over the island to order it; the Groundskeeper lays each tile. Each costs the price shown.", true)
	_gap(3)
	for id in terrarium.paint.offered():
		var e: Dictionary = Content.ground_types[id]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		_body.add_child(row)
		var b := Button.new()
		b.text = str(e.get("name", id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "Weeds cannot grow here." if not bool(e.get("weeds", true)) else "Weeds can grow here."
		b.pressed.connect(func() -> void: _start_paint(id))
		row.add_child(b)
		_price(row, int(e.get("cost", 0)))
	_gap(3)
	_placed_upgrade(terrarium.stand())


func _start_paint(id: String) -> void:
	if terrarium != null and terrarium.paint != null:
		close()
		terrarium.paint.start(id)


# ------------------------------------------------------------------ page: Restaurant

func _page_restaurant() -> void:
	if not Restaurant.exists():
		_text("There is no restaurant.", true)
		return
	var arch := Restaurant.keeper.archetype if Restaurant.keeper != null and is_instance_valid(Restaurant.keeper) else str(Restaurant.data().get("staff", "francis"))
	var row := HBoxContainer.new()
	_body.add_child(row)
	var portrait := CharacterPortrait.new(1)
	portrait.show_person(arch)
	row.add_child(portrait)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var name_label := Label.new()
	name_label.text = Residents.entry_name(arch)
	col.add_child(name_label)
	var status := Label.new()
	status.text = Restaurant.state_text()
	status.add_theme_color_override("font_color", BookTheme.INK_SOFT)
	col.add_child(status)
	_gap(4)
	_text("Pantry", false, BookTheme.GOOD)
	var cells := []
	for res in Content.resource_order:
		cells.append([Content.resource_icon(str(res)), "%d/%d" % [Restaurant.stock_of(str(res)), Restaurant.cap()], "%s in the pantry" % Content.resource_name(str(res))])
	_icon_row(cells)
	var store := []
	for res in Content.resource_order:
		store.append([Content.resource_icon(str(res)), str(Economy.stock_of(str(res))), "%s in the store" % Content.resource_name(str(res))])
	_icon_row(store, true)
	_gap(3)
	_text("Meals", false, BookTheme.GOOD)
	var order: Array = Content.resource_order
	var combos: Array = []
	for i in order.size():
		combos.append([order[i]])
	for i in order.size():
		for j in range(i + 1, order.size()):
			combos.append([order[i], order[j]])
	combos.append(order.duplicate())
	for combo in combos:
		var items := []
		for k in (combo as Array).size():
			if k > 0:
				items.append([null, "+"])
			items.append([Content.resource_icon(str(combo[k])), "", Content.resource_name(str(combo[k]))])
		items.append([Content.coin_icon(), "= %d" % Restaurant.meal_price(combo), "Price of this meal"])
		_icon_row(items)
	_gap(3)
	_icon_row([[Content.coin_icon(), "Earned today: %d" % Restaurant.earned_today_value(), "Coins earned today"]])
	_residents_row(Restaurant.po)
	_gap(3)
	_placed_upgrade(Restaurant.po)
	_text(str(Residents.archetype(arch).get("description", "")), true)


# ------------------------------------------------------------------ page: Animal house

var _pet_buttons := {}  ## pet id -> its Adopt button (tests press it)


func _page_pets() -> void:
	_pet_buttons.clear()
	if Pets.house() == null:
		_text("There is no animal house.", true)
		return
	_text("Give a pet a home. One of each.", true)
	for kind in Pets.kinds():
		_gap(3)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_body.add_child(row)
		var label := Label.new()
		label.text = Pets.pet_name(kind)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		if Pets.owned.has(kind):
			var mark := TextureRect.new()
			mark.texture = load("res://art/ui/icon_tick.png") as Texture2D
			mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			mark.tooltip_text = "Lives here."
			row.add_child(mark)
		else:
			var id: String = kind
			_pet_buttons[id] = _button("Adopt", func() -> void: Pets.buy(id), row, not Pets.can_buy(id),
				"" if Economy.can_afford(Pets.cost(id)) else "Not enough money")
			_price(row, Pets.cost(kind))
		_text(str((Animals.def(kind).get("pet", {}) as Dictionary).get("note", "")), true)


# ------------------------------------------------------------------ page: Workshop (the one page of the workshop chapter)

const ICON_DIR := "res://art/ui/icons/"
const CELL_W := 30  ## width of one decoration cell: a 16 px icon with its price under it (7 fit a 232 px page)


## The 16x16 icon of a placeable or work object (`art/ui/icons/icon_<id>.png`; a placeholder tile when none is drawn yet).
static func item_icon(id: String) -> Texture2D:
	var path := ICON_DIR + "icon_%s.png" % id
	if not ResourceLoader.exists(path):
		path = ICON_DIR + "icon_unknown.png"
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


## A price: the coin and the number, or the small word "free".
func _price(parent: Node, cost: int) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 1)
	if cost <= 0:
		var l := _tiny("free")
		hb.add_child(l)
	else:
		var coin := TextureRect.new()
		coin.texture = load("res://art/ui/coin.png") as Texture2D
		coin.custom_minimum_size = Vector2(8, 8)
		coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(coin)
		hb.add_child(_tiny(str(cost)))
	parent.add_child(hb)
	return hb


func _tiny(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", BookTheme.INK_SOFT)
	return l


## An icon button, 16x16 art with a little room around it.
func _icon_button(tex: Texture2D, tip: String, cb: Callable, parent: Node) -> Button:
	var b := Button.new()
	b.icon = tex
	b.flat = true
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(22, 22)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _page_workshop() -> void:
	if not Workshop.exists():
		_text("There is no workshop.", true)
		return
	var top := HBoxContainer.new()
	_body.add_child(top)
	_edit_buttons(top)
	var st := _tiny(Workshop.state_text())
	st.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(st)
	_residents_row(Workshop.building)
	_gap(2)
	_workshop_upgrade()
	_decoration_grid()
	_work_object_rows()
	_order_icons()


## The workshop's Upgrade row (same button, price and look window as the main building; the looks are only pictures, what a level unlocks is decided later).
func _workshop_upgrade() -> void:
	_placed_upgrade(Workshop.building)


## The Upgrade row of a placed building that has `upgrades` (the workshop, the stalls).
func _placed_upgrade(po: PlacedObject) -> void:
	var nx := po.next_upgrade()
	if nx.is_empty():
		return
	_text("Next: %s" % str(nx["name"]))
	var gains := upgrade_gains(po)
	if gains != "":
		_text(gains, true, BookTheme.GOOD)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	_body.add_child(row)
	var cost := int(nx["cost"])
	var afford: bool = Economy.can_afford(cost)
	_upgrade_btn = _button("Upgrade", func() -> void: _on_upgrade_placed(po), row, not afford, "" if afford else "Not enough money")
	_price(row, cost)
	_gap(2)


## What the next level of a placed building gives, as one line ("" at the top): more places to live, a bigger shelf, a faster keeper.
static func upgrade_gains(po: PlacedObject) -> String:
	var nx := po.next_upgrade()
	if nx.is_empty():
		return ""
	var parts: PackedStringArray = []
	var spots := int(po.stat("spots", 0))
	if nx.has("spots") and int(nx["spots"]) > spots:
		parts.append("+%d place%s to live" % [int(nx["spots"]) - spots, "" if int(nx["spots"]) - spots == 1 else "s"])
	var d: Dictionary = Content.placeables.get(po.def_id, {})
	var new_seats := 0
	for s in d.get("seats", []):
		if int((s as Dictionary).get("level", 0)) == po.level + 1:
			new_seats += 1
	if new_seats > 0:
		parts.append("+%d seat%s" % [new_seats, "" if new_seats == 1 else "s"])
	if nx.has("stock_cap") and int(nx["stock_cap"]) != int(po.stat("stock_cap", 0)):
		parts.append("%s %d" % ["pantry" if str(d.get("kind", "")) == "restaurant" else "shelf", int(nx["stock_cap"])])
	if d.has("staff") and bool(d.get("faster_keeper", true)):
		parts.append("works %d%% faster" % roundi(Tuning.KEEPER_SPEED_PER_LEVEL * 100.0))
	var line := ", ".join(parts)
	return line.left(1).to_upper() + line.substr(1)


## "Residents 1/2" and a small portrait of each, keeper first: who lives in this building (see Residents.occupants).
func _residents_row(po: PlacedObject) -> void:
	if po == null or terrarium == null:
		return
	var spots := terrarium.building_spots(po)
	if spots <= 0:
		return
	var who := Residents.occupants(po)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	_body.add_child(row)
	var t := _tiny("Residents %d/%d" % [who.size(), spots])
	t.tooltip_text = "Who lives here, the keeper included / places. %s" % (
		"They sleep here." if str(Content.placeables.get(po.def_id, {}).get("sleeps", "home")) == "here" else "They sleep in the main building.")
	t.mouse_filter = Control.MOUSE_FILTER_STOP
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(t)
	for q in who:
		var por := CharacterPortrait.new(1)
		por.show_person(q.archetype)
		por.tooltip_text = q.display_name
		por.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(por)


func _on_upgrade_placed(po: PlacedObject) -> void:
	var nx := po.next_upgrade()
	var cost := int(nx.get("cost", 0))
	if nx.is_empty() or not Economy.can_afford(cost):
		return
	var looks: Array = nx["looks"]
	if looks.size() <= 1:
		_buy_placed_upgrade(po, str(looks[0]["id"]) if looks.size() == 1 else "", cost)
		return
	if is_instance_valid(_picker):
		_picker.queue_free()
	var shown: Array = []
	var atlas := PlacedObject.atlas_texture(Content.placeables[po.def_id].get("art", {}))
	for l in looks:
		var at := AtlasTexture.new()
		at.atlas = atlas
		at.region = po.frame_rect(int(l["frame"]))
		shown.append({"id": l["id"], "name": l["name"], "texture": at})
	_picker = UpgradePicker.new()
	_picker.setup("Upgrade to %s" % str(nx["name"]), cost, shown)
	_picker.chosen.connect(func(look_id: String) -> void: _buy_placed_upgrade(po, look_id, cost))
	_panel.add_child(_picker)


func _buy_placed_upgrade(po: PlacedObject, look_id: String, cost: int) -> void:
	if Economy.spend(cost):
		po.apply_upgrade(look_id)
		Seats.register(po)  # chairs that come with the new level
		if terrarium != null:
			terrarium.objects_changed.emit()
		var st := Kiosk.stall_of(po)
		if st != null:
			st.refresh_overlay()  # the shelf layer comes from the upgraded row of the sheet
		SaveSystem.save_game()


## Decorations: icon with the price under it. A click places one at once (from the inventory when one is in stock, else an order Markus builds). Unaffordable ones are dim.
func _decoration_grid() -> void:
	var ids := Workshop.catalogue()
	if ids.is_empty():
		return
	_text("Decorations", false, BookTheme.GOOD)
	var grid := GridContainer.new()
	grid.columns = maxi(1, _cw / CELL_W)
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	_body.add_child(grid)
	for id in ids:
		var e: Dictionary = Content.placeables[id]
		var cost := int(e.get("cost", 0))
		var have := Workshop.inv_count(id)
		var can := have > 0 or Economy.can_afford(cost)
		var cell := VBoxContainer.new()
		cell.custom_minimum_size = Vector2(CELL_W, 0)
		cell.add_theme_constant_override("separation", 0)
		cell.modulate.a = 1.0 if can else 0.4
		grid.add_child(cell)
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(CELL_W, 22)
		cell.add_child(holder)
		var b := _icon_button(item_icon(str(id)), str(e.get("name", id)), func() -> void: _choose_decoration(str(id)), holder)
		b.position = Vector2((CELL_W - 22) * 0.5, 0)
		if have > 0:  # bought but not placed: a count badge
			var badge := _tiny(str(have))
			badge.add_theme_color_override("font_color", BookTheme.GOOD)
			badge.position = Vector2(CELL_W - 10, 8)
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			holder.add_child(badge)
		_price(cell, 0 if have > 0 else cost)


func _choose_decoration(id: String) -> void:
	if terrarium == null:
		return
	if Workshop.inv_count(id) > 0:
		_place_from_inventory(id)
	elif Economy.can_afford(int(Content.placeables[id].get("cost", 0))):
		_place(id)
	else:
		terrarium.toast.emit("Not enough money.")


## Work objects: one row per object: icon, name, price, and a small Auto place icon. Rows are the ones residents are waiting for (a click places it) and the spare
## ones already standing (a click moves it). Work objects are free unless the data gives a `cost`.
func _work_object_rows() -> void:
	var owed := Worksites.owed_all()
	var spares := Worksites.spares()
	if owed.is_empty() and spares.is_empty():
		return
	_gap(3)
	_text("Work objects", false, BookTheme.GOOD)
	for e in owed:
		var def_id := str(e["def_id"])
		var arch := str(e["archetype"])
		var d: Dictionary = Worksites.defs[def_id]
		var row := HBoxContainer.new()
		_body.add_child(row)
		var b := Button.new()
		b.icon = item_icon(def_id)
		b.text = str(d.get("name", def_id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.flat = true
		b.tooltip_text = "For %s. Click to place it." % Residents.entry_name(arch)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = terrarium == null
		b.pressed.connect(func() -> void: _place_work(def_id, arch))
		row.add_child(b)
		_price(row, int(d.get("cost", 0)))
		_icon_button(load(ICON_DIR + "icon_auto.png") as Texture2D, "Auto place", func() -> void: _auto_place_work(def_id, arch), row).disabled = terrarium == null
	for ws in spares:
		var row := HBoxContainer.new()
		_body.add_child(row)
		var b := Button.new()
		b.icon = item_icon(ws.id)
		b.text = str(ws.def.get("name", ws.id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.flat = true
		b.modulate.a = 0.7
		b.tooltip_text = "Spare, waiting for someone who needs one. Click to move it."
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = terrarium == null or Workshop.targeted(ws)
		b.pressed.connect(func() -> void:
			if terrarium != null and Worksites.is_live(ws):
				close()
				terrarium.placement.start_worksite(ws.id, "", {"move": ws, "deferred": true}))
		row.add_child(b)


## Orders waiting for Markus: one icon each, click to cancel.
func _order_icons() -> void:
	if Workshop.jobs.is_empty():
		return
	_gap(3)
	_text("Orders", false, BookTheme.GOOD)
	var fl := HFlowContainer.new()
	_body.add_child(fl)
	for j in Workshop.jobs.duplicate():
		var tip := "Cancel: %s%s" % [Workshop.job_name(j), " (move)" if str(j["kind"]) == "move" else ""]
		_icon_button(item_icon(str(j["id"])), tip, func() -> void: Workshop.cancel_job(j), fl)


## The two edit buttons: Remove (trash) and Move (hand). Each closes the book and starts its mode (EditMode).
func _edit_buttons(parent: Node) -> void:
	for m in [["remove", "Remove: take decorations and work objects away", "icon_remove"], ["move", "Move: pick things up and put them somewhere else", "icon_move"]]:
		var mode: String = m[0]
		var path := "res://art/ui/%s.png" % m[2]
		var cb := func() -> void:
			if terrarium != null and terrarium.edit != null:
				close()
				terrarium.edit.start(mode)
		if ResourceLoader.exists(path):
			_icon_button(load(path) as Texture2D, m[1], cb, parent).disabled = terrarium == null
		else:
			_button(mode.capitalize(), cb, parent, terrarium == null, m[1])


## Onboarding hint: pulse the stall row of the building list on the Home page.
func set_pulse(on: bool) -> void:
	_pulse_on = on
	_apply_pulse()


func _apply_pulse() -> void:
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_pulse_tween = null
	if _right != null:
		_right.self_modulate = Color.WHITE
		_right.scale = Vector2.ONE
	if not _pulse_on or not is_inside_tree():
		return
	var pages := _pages()
	var on_home := page < pages.size() and str(pages[page]["id"]) == "home"
	var target: CanvasItem = _stall_place_btn if on_home else null
	if target == null or not is_instance_valid(target):
		return
	if Settings.motion == Tuning.MOTION_LEVELS.size() - 1:
		target.self_modulate = Color(2.2, 1.8, 0.7)
		return
	_pulse_tween = target.create_tween().set_loops()
	if target == _right:  # the arrow is tiny: it grows a little as well
		_right.pivot_offset = _right.size * 0.5
		_pulse_tween.set_parallel(true)
		_pulse_tween.tween_property(_right, "scale", Vector2(1.5, 1.5), 0.7)
		_pulse_tween.tween_property(_right, "self_modulate", Color(2.2, 1.8, 0.7), 0.7)
		_pulse_tween.chain().tween_property(_right, "scale", Vector2.ONE, 0.7)
		_pulse_tween.parallel().tween_property(_right, "self_modulate", Color.WHITE, 0.7)
		return
	_pulse_tween.tween_property(target, "self_modulate", Color(2.2, 1.8, 0.7), 0.7)
	_pulse_tween.tween_property(target, "self_modulate", Color.WHITE, 0.7)
