class_name HomePanel
extends PanelContainer
## The home building's panel: what stands now, the construction progress, and the choices for what to
## build next (each with its requirements and cost). A debug section (F10) skips time, completes the
## current build, sets any stage, grants fish and resets the building. Built in code like the rest of
## the HUD; the HUD gives it the panel style.

var _title: Label
var _desc: Label
var _status: Label
var _bar: ProgressBar
var _options: VBoxContainer
var _debug_box: VBoxContainer
var _stage_pick: OptionButton
var _debug_btn: Button
var _appeal_label: Label
var _economy_label: Label
var _shop_label: Label
var _residents_label: Label
var _visitor_pick: OptionButton
var _visitor_label: Label
var _sleep_pick: OptionButton
var _sleep_pick_key := ""


func setup(panel_style: StyleBox) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(430, 0)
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
	_debug_btn = Button.new()
	_debug_btn.text = "Debug (F10)"
	_debug_btn.toggle_mode = true
	_debug_btn.toggled.connect(func(on: bool) -> void: _debug_box.visible = on)
	head.add_child(_debug_btn)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func() -> void: visible = false)
	head.add_child(close)

	_desc = Label.new()
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.custom_minimum_size = Vector2.ZERO
	_desc.modulate = Color(1, 1, 1, 0.8)
	col.add_child(_desc)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2.ZERO
	col.add_child(_status)
	_bar = ProgressBar.new()
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.custom_minimum_size = Vector2(0, 18)
	col.add_child(_bar)
	_options = VBoxContainer.new()
	_options.add_theme_constant_override("separation", 6)
	col.add_child(_options)
	_build_debug(col)

	Home.changed.connect(_refresh)
	Economy.changed.connect(_refresh)
	Home.completed.connect(func(_id: String) -> void: _refresh())
	visibility_changed.connect(_refresh)
	# While open, the progress and the requirement counts refresh every few seconds.
	var t := Timer.new()
	t.wait_time = 2.0
	t.autostart = true
	t.timeout.connect(_refresh)
	add_child(t)
	_refresh()


func _build_debug(col: VBoxContainer) -> void:
	_debug_box = VBoxContainer.new()
	_debug_box.visible = false
	_debug_box.add_theme_constant_override("separation", 4)
	col.add_child(_debug_box)
	_debug_box.add_child(HSeparator.new())
	var l := Label.new()
	l.text = "Debug: building"
	_debug_box.add_child(l)
	var skip := HBoxContainer.new()
	_debug_box.add_child(skip)
	for entry in [["+1 min", 60.0], ["+10 min", 600.0], ["+1 hour", 3600.0]]:
		var b := Button.new()
		b.text = entry[0]
		var secs: float = entry[1]
		b.pressed.connect(func() -> void: Home.debug_skip(secs))
		skip.add_child(b)
	var done := Button.new()
	done.text = "Complete now"
	done.pressed.connect(Home.debug_complete)
	skip.add_child(done)
	var row := HBoxContainer.new()
	_debug_box.add_child(row)
	_stage_pick = OptionButton.new()
	for id in Home.stages:
		_stage_pick.add_item("%s (%s)" % [Home.stages[id]["name"], id])
		_stage_pick.set_item_metadata(_stage_pick.item_count - 1, id)
	row.add_child(_stage_pick)
	var set_btn := Button.new()
	set_btn.text = "Set stage"
	set_btn.pressed.connect(func() -> void:
		if _stage_pick.selected >= 0:
			Home.debug_set_stage(str(_stage_pick.get_item_metadata(_stage_pick.selected))))
	row.add_child(set_btn)
	var row2 := HBoxContainer.new()
	_debug_box.add_child(row2)
	var reset := Button.new()
	reset.text = "Reset building"
	reset.pressed.connect(Home.debug_reset)
	row2.add_child(reset)
	var el := Label.new()
	el.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	el.text = "Debug: economy (stock and money)"
	_debug_box.add_child(el)
	_economy_label = Label.new()
	_economy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_economy_label.modulate = Color(1, 1, 1, 0.8)
	_debug_box.add_child(_economy_label)
	var erow := HBoxContainer.new()
	_debug_box.add_child(erow)
	var eco_buttons := [
		["+10 stock", func() -> void: Economy.debug_add_stock(10)],
		["-10 stock", func() -> void: Economy.debug_add_stock(-10)],
		["Fill store", func() -> void: Economy.debug_add_stock(Economy.capacity())],
		["Empty store", func() -> void: Economy.debug_add_stock(-Economy.stock)],
	]
	for entry in eco_buttons:
		var eb := Button.new()
		eb.text = entry[0]
		eb.pressed.connect(entry[1])
		erow.add_child(eb)
	var erow2 := HBoxContainer.new()
	_debug_box.add_child(erow2)
	var eco_buttons2 := [
		["+50 coins", func() -> void: Economy.add_money(50)],
		["-50 coins", func() -> void: Economy.add_money(-50)],
		["Cap +20", func() -> void: Economy.debug_set_cap_bonus(Economy.debug_cap_bonus + 20)],
		["Cap reset", func() -> void: Economy.debug_set_cap_bonus(0)],
	]
	for entry in eco_buttons2:
		var eb2 := Button.new()
		eb2.text = entry[0]
		eb2.pressed.connect(entry[1])
		erow2.add_child(eb2)
	var erow3 := HBoxContainer.new()
	_debug_box.add_child(erow3)
	var eco_buttons3 := [
		["Everyone carries +3", func() -> void: Residents.debug_give_carry(3)],
		["Deliver all now", func() -> void: Residents.debug_deliver_all()],
	]
	for entry in eco_buttons3:
		var eb3 := Button.new()
		eb3.text = entry[0]
		eb3.pressed.connect(entry[1])
		erow3.add_child(eb3)
	var orow := HBoxContainer.new()
	_debug_box.add_child(orow)
	for h in [1.0, 4.0, 12.0]:
		var ob := Button.new()
		ob.text = "Away %d h" % int(h)
		ob.tooltip_text = "Simulate offline production for this long (efficiency and the 8 h maximum apply). Only production: no sales, buses or construction."
		ob.pressed.connect(func() -> void:
			Residents.debug_offline(h)
			_refresh())
		orow.add_child(ob)
	_residents_label = Label.new()
	_residents_label.modulate = Color(1, 1, 1, 0.8)
	_residents_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_debug_box.add_child(_residents_label)
	Economy.stock_fill_changed.connect(func(_f: float, _l: int) -> void: _update_economy())
	Economy.stock_changed.connect(func(_s: int) -> void: _update_economy())  # keeps the flow line current
	_build_weed_debug()
	var vl := Label.new()
	vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vl.text = "Debug: bus and visitors"
	_debug_box.add_child(vl)
	var vrow := HBoxContainer.new()
	_debug_box.add_child(vrow)
	var bus_buttons := [
		["Morning bus", func() -> void: Visits.debug_call_bus(false)],
		["Bus with candidate", func() -> void: Visits.debug_call_bus(true)],
		["Evening bus", func() -> void: Visits.debug_call_bus(false, true)],
		["Jump to next bus", func() -> void: Visits.debug_skip_to_next_bus()],
		["Clear people", func() -> void: Visits.debug_clear_people()],
	]
	for entry in bus_buttons:
		var vb := Button.new()
		vb.text = entry[0]
		vb.pressed.connect(entry[1])
		vrow.add_child(vb)
	var always := Button.new()
	always.text = "Visitors always buy"
	always.toggle_mode = true
	always.tooltip_text = "Every visitor feels like buying (otherwise Tuning.purchase_chance of the island appeal)."
	always.toggled.connect(func(on: bool) -> void: Shop.debug_always_buy = on)
	vrow.add_child(always)
	# Visitor sheets: spawn a visitor wearing a chosen character's sheet (or by the rule), and see who wears what.
	var vsrow := HBoxContainer.new()
	_debug_box.add_child(vsrow)
	_visitor_pick = OptionButton.new()
	vsrow.add_child(_visitor_pick)
	var vs_btn := Button.new()
	vs_btn.text = "Spawn visitor with this sheet"
	vs_btn.pressed.connect(func() -> void:
		if _visitor_pick.selected >= 0:
			Visits.debug_spawn_visitor(str(_visitor_pick.get_item_metadata(_visitor_pick.selected))))
	vsrow.add_child(vs_btn)
	var vr_btn := Button.new()
	vr_btn.text = "Spawn visitor (by the rule)"
	vr_btn.pressed.connect(func() -> void: Visits.debug_spawn_visitor(""))
	vsrow.add_child(vr_btn)
	_visitor_label = Label.new()
	_visitor_label.modulate = Color(1, 1, 1, 0.8)
	_visitor_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_visitor_label.custom_minimum_size = Vector2.ZERO
	_debug_box.add_child(_visitor_label)
	_shop_label = Label.new()
	_shop_label.modulate = Color(1, 1, 1, 0.8)
	_shop_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shop_label.custom_minimum_size = Vector2.ZERO
	_debug_box.add_child(_shop_label)
	Shop.sale.connect(func(_u: int, _m: int) -> void: _update_shop())
	var rrow := HBoxContainer.new()
	_debug_box.add_child(rrow)
	var add_one := Button.new()
	add_one.text = "Add resident"
	add_one.pressed.connect(func() -> void: Residents.debug_add(""))
	rrow.add_child(add_one)
	var add_all := Button.new()
	add_all.text = "Add everyone in the pool"
	add_all.pressed.connect(_add_each_archetype)
	rrow.add_child(add_all)
	var frow := HBoxContainer.new()
	_debug_box.add_child(frow)
	var fl := Label.new()
	fl.text = "Campfires:"
	frow.add_child(fl)
	for entry in [["Idle", false], ["Cooking", true]]:
		var fb := Button.new()
		fb.text = entry[0]
		var on: bool = entry[1]
		fb.pressed.connect(func() -> void: Worksites.debug_set_campfire(on))
		frow.add_child(fb)
	var mrow := HBoxContainer.new()
	_debug_box.add_child(mrow)
	var ml := Label.new()
	ml.text = "Mushroom logs to stage:"
	mrow.add_child(ml)
	for st in 4:
		var mb := Button.new()
		mb.text = str(st)
		mb.pressed.connect(func() -> void: Worksites.debug_set_mushroom_stage(st))
		mrow.add_child(mb)
	var crow := HBoxContainer.new()
	_debug_box.add_child(crow)
	var cl := Label.new()
	cl.text = "Coop:"
	crow.add_child(cl)
	for entry in [["Lay eggs", Callable(Animals, "lay_eggs")], ["+ chicken", func() -> void: Animals.debug_add("chicken")],
			["- chicken", func() -> void: Animals.debug_remove("chicken")], ["Chickens to bed", Callable(Animals, "debug_bed_all")],
			["Chickens wake", Callable(Animals, "debug_wake_all")]]:
		var cb := Button.new()
		cb.text = entry[0]
		cb.pressed.connect(entry[1])
		crow.add_child(cb)
	var wrow := HBoxContainer.new()
	_debug_box.add_child(wrow)
	var wl := Label.new()
	wl.text = "Worksites / mask:"
	wrow.add_child(wl)
	for entry in [["Place missing worksites", func() -> void: Worksites.debug_place_all()],
			["Make everything ready", func() -> void: Worksites.debug_force_ready()],
			["Mask outline (F7)", func() -> void: get_tree().call_group("desktop_mode", "toggle_mask_debug")]]:
		var wb := Button.new()
		wb.text = entry[0]
		wb.pressed.connect(entry[1])
		wrow.add_child(wb)
	_appeal_label = Label.new()
	_appeal_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_appeal_label.modulate = Color(1, 1, 1, 0.8)
	_debug_box.add_child(_appeal_label)
	Residents.appeal_changed.connect(func(_v: float) -> void: _update_appeal())
	var tl := Label.new()
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl.text = "Debug: time of day"
	_debug_box.add_child(tl)
	var trow := HBoxContainer.new()
	_debug_box.add_child(trow)
	var hours := [["Dawn", 6.0], ["Noon", 12.0], ["Dusk", 18.0], ["Midnight", 0.0]]
	for entry in hours:
		var tb := Button.new()
		tb.text = entry[0]
		var h: float = entry[1]
		tb.pressed.connect(func() -> void: TimeSystem.debug_set_hour(h))
		trow.add_child(tb)
	var trow2 := HBoxContainer.new()
	_debug_box.add_child(trow2)
	var plus1 := Button.new()
	plus1.text = "+1 hour"
	plus1.pressed.connect(func() -> void: TimeSystem.debug_skip_hours(1.0))
	trow2.add_child(plus1)
	var plus6 := Button.new()
	plus6.text = "+6 hours"
	plus6.pressed.connect(func() -> void: TimeSystem.debug_skip_hours(6.0))
	trow2.add_child(plus6)
	var freeze := Button.new()
	freeze.text = "Freeze clock"
	freeze.toggle_mode = true
	freeze.toggled.connect(func(on: bool) -> void: TimeSystem.frozen = on)
	trow2.add_child(freeze)
	var srow := HBoxContainer.new()
	_debug_box.add_child(srow)
	_sleep_pick = OptionButton.new()
	srow.add_child(_sleep_pick)
	var lrow := HBoxContainer.new()
	_debug_box.add_child(lrow)
	for entry in [["Force leisure now (hops)", false], ["Everyone: leisure now", true]]:
		var lb := Button.new()
		lb.text = entry[0]
		lb.tooltip_text = "Ends the current work at once and starts a leisure activity, with the work-done hop (the picked resident, or everyone)."
		var all_of_them: bool = entry[1]
		lb.pressed.connect(func() -> void:
			if all_of_them:
				for pp in Residents.people():
					pp.debug_force_leisure()
			elif _sleep_pick.selected >= 0:
				var who := _sleep_pick.get_item_metadata(_sleep_pick.selected) as Person
				if who != null and is_instance_valid(who):
					who.debug_force_leisure())
		lrow.add_child(lb)
	for entry in [["Bed", false, false], ["Wake", false, true], ["All to bed", true, false], ["All wake", true, true]]:
		var sb := Button.new()
		sb.text = entry[0]
		var everyone: bool = entry[1]
		var wake: bool = entry[2]
		sb.pressed.connect(func() -> void:
			var who: Person = null
			if not everyone:
				if _sleep_pick.selected < 0:
					return
				who = _sleep_pick.get_item_metadata(_sleep_pick.selected) as Person
				if who == null or not is_instance_valid(who):
					return
			if wake:
				Residents.debug_wake(who)
			else:
				Residents.debug_bed(who))
		srow.add_child(sb)
	_debug_box.add_child(AnimationViewer.new())
	var note := Label.new()
	note.text = "(With the real clock on, the time snaps back to your computer's within a second.)"
	note.modulate = Color(1, 1, 1, 0.6)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2.ZERO
	_debug_box.add_child(note)


## The shop's queue and the sales so far.
func _update_shop() -> void:
	if _shop_label != null:
		_shop_label.text = Shop.debug_text()


## Stock, cap, fill level and money (the player only ever sees the money).
func _update_economy() -> void:
	if _economy_label != null:
		_economy_label.text = "Stock %d / %d %s (fill %d%%, level %d of %d)%s, money %s" % [Economy.stock, Economy.capacity(),
			Tuning.UNIT_NAME, roundi(Economy.fill() * 100.0), _fill_level(), Tuning.STOCK_LEVELS.size(),
			", jobs paused" if Economy.jobs_paused() else "", Economy.money_text(Economy.money)]
		_economy_label.text += "\n" + Economy.flow_text()


func _fill_level() -> int:
	var n := 0
	for t in Tuning.STOCK_LEVELS:
		if Economy.fill() >= t - 0.0001:
			n += 1
	return n


## The hidden island appeal and what it does to a visitor's chance to buy (Phase 4).
func _update_appeal() -> void:
	if _appeal_label != null:
		_appeal_label.text = "Island appeal %.2f (service workers on duty), buy chance %d%%" \
			% [Residents.appeal(), roundi(Tuning.purchase_chance(Residents.appeal()) * 100.0)]


var _weed_label: Label
var _weed_type_pick: OptionButton
var _weed_stage_pick: OptionButton
var _weed_timer: Timer


## Debug: weeds, litter and worksites (see also the F3 overlay: occupancy colours, tags, can_place reasons on hover).
func _build_weed_debug() -> void:
	var t := Label.new()
	t.text = "Debug: weeds, litter, worksites"
	_debug_box.add_child(t)
	_weed_label = Label.new()
	_weed_label.modulate = Color(1, 1, 1, 0.8)
	_debug_box.add_child(_weed_label)
	_weed_timer = Timer.new()
	_weed_timer.wait_time = 1.0
	_weed_timer.timeout.connect(_update_weed_label)
	add_child(_weed_timer)
	_debug_btn.toggled.connect(func(on: bool) -> void:
		if on:
			_weed_timer.start()
			_update_weed_label()
		else:
			_weed_timer.stop())
	var terr := func() -> Terrarium: return Worksites.terrarium
	var rows := [
		[["Force regrowth", func() -> void: terr.call().debug_regrow()],
		["Target -2", func() -> void: _bump_target(-2)],
		["Target +2", func() -> void: _bump_target(2)],
		["Target auto", func() -> void: terr.call().weed_target_override = -1]],
		[["Add litter", func() -> void: terr.call().debug_add_trash()],
		["Clear litter", func() -> void: terr.call().debug_clear_trash()],
		["Gardener/sweeper x10", func() -> void:
			Person.debug_service_speed = 1.0 if Person.debug_service_speed > 1.0 else 10.0]],
		[["Place plot", func() -> void: Worksites.debug_place("farm_plot")],
		["Place hive", func() -> void: Worksites.debug_place("beehive")],
		["Remove placed", func() -> void: Worksites.debug_remove_all()]],
		[["+3 farmers", func() -> void: for i in 3: Residents.debug_add("barry")],
		["+3 beekeepers", func() -> void: for i in 3: Residents.debug_add("bill")],
		["+gardener", func() -> void: Residents.debug_add("floris")],
		["+sweeper", func() -> void: Residents.debug_add("flemming")]],
		[["Claims overlay", func() -> void: terr.call().get_node("DebugOverlay").toggle_claims()],
		["Resident+visitor same tile", func() -> void: print(terr.call().debug_claim_conflict())],
		["Claim check on/off", func() -> void: terr.call().debug_claim_check(terr.call()._soft_check == null)],
		["Reset claim counters", func() -> void:
			terr.call().soft.shares = 0
			terr.call().soft.yields = 0]],
	]
	var type_row := HBoxContainer.new()
	_debug_box.add_child(type_row)
	_weed_type_pick = OptionButton.new()
	for id in Content.weed_ids():
		_weed_type_pick.add_item(str(Content.weed_types[id]["name"]))
		_weed_type_pick.set_item_metadata(_weed_type_pick.item_count - 1, id)
	type_row.add_child(_weed_type_pick)
	_weed_stage_pick = OptionButton.new()
	for s in Content.WEED_STAGES:
		_weed_stage_pick.add_item(str(s))
	type_row.add_child(_weed_stage_pick)
	var weed_actions := [
		["Spawn: click tile", func() -> void:
			terr.call().debug_arm_click(func(c: Vector2i) -> void:
				terr.call().debug_spawn_weed(_picked_weed_type(), _weed_stage_pick.selected, c)
				_update_weed_label())],
		["Spawn random", func() -> void:
			terr.call().debug_spawn_weed(_picked_weed_type(), _weed_stage_pick.selected, terr.call().debug_random_free_cell())],
		["Set stage: click weed", func() -> void:
			terr.call().debug_arm_click(func(c: Vector2i) -> void:
				terr.call().debug_set_weed_stage(c, _weed_stage_pick.selected)
				_update_weed_label())],
		["Grow step", func() -> void: terr.call().debug_grow_step()],
	]
	var arow := HBoxContainer.new()
	_debug_box.add_child(arow)
	for entry in weed_actions:
		var ab := Button.new()
		ab.text = entry[0]
		ab.pressed.connect(entry[1])
		ab.pressed.connect(_update_weed_label)
		arow.add_child(ab)
	for r in rows:
		var hb := HBoxContainer.new()
		_debug_box.add_child(hb)
		for entry in r:
			var b := Button.new()
			b.text = entry[0]
			b.pressed.connect(entry[1])
			b.pressed.connect(_update_weed_label)
			hb.add_child(b)


func _picked_weed_type() -> String:
	return str(_weed_type_pick.get_item_metadata(_weed_type_pick.selected)) if _weed_type_pick.item_count > 0 else ""


func _bump_target(delta: int) -> void:
	var tt: Terrarium = Worksites.terrarium
	tt.weed_target_override = maxi(0, tt.weed_target() + delta)


func _update_weed_label() -> void:
	var tt: Terrarium = Worksites.terrarium
	if tt == null or _weed_label == null:
		return
	_weed_label.text = "Weeds %d / target %d%s   Litter %d / %d   Worksites %d" % [tt.weeds.size(), tt.weed_target(),
		" (set)" if tt.weed_target_override >= 0 else "", tt.trash.size(), tt.trash_cap(), Worksites.instances.size()]
	var per_type := []
	var counts := tt.weed_counts()
	for id in counts:
		per_type.append("%s %d/%d/%d" % [id, counts[id][0], counts[id][1], counts[id][2]])
	_weed_label.text += "\nper type (small/medium/large): " + ", ".join(per_type)
	_weed_label.text += "\n" + tt.soft.debug_text()


func _add_each_archetype() -> void:
	for id in Residents.pool:
		Residents.debug_add(str(id))


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_F10:
		visible = true
		_debug_btn.button_pressed = not _debug_btn.button_pressed
	elif k.keycode == KEY_ESCAPE and visible:
		visible = false


func toggle() -> void:
	visible = not visible


static func _hours_text(seconds: float) -> String:
	var m := int(ceil(seconds / 60.0))
	if m >= 60:
		return "%d h %02d min" % [m / 60, m % 60]
	return "%d min" % m


## The debug drop-down of residents for "Bed" / "Wake"; rebuilt only when the people change.
func _update_sleep_pick() -> void:
	if _sleep_pick == null:
		return
	var key := ""
	for p in Residents.people():
		key += p.resident_id + ","
	if key == _sleep_pick_key:
		return
	_sleep_pick_key = key
	_sleep_pick.clear()
	for p in Residents.people():
		_sleep_pick.add_item(p.display_name)
		_sleep_pick.set_item_metadata(_sleep_pick.item_count - 1, p)


func _refresh() -> void:
	if not visible:
		return
	_update_appeal()
	_update_economy()
	if _residents_label != null:
		_residents_label.text = Residents.debug_text() + "\nLast offer - " + Visits.last_offer
	_update_sleep_pick()
	_update_visitor_sheets()
	_update_shop()
	var cur := Home.current()
	_title.text = str(cur.get("name", "Home"))
	var perks := "Houses %d (you have %d). Store holds %d, carry +%d each." % [Home.resident_cap(), Residents.members.size(), int(cur.get("storage_cap", 0)), Home.carry_bonus()]
	_desc.text = (str(cur.get("description", "")) + "\n" + perks).strip_edges()
	if Home.building != "":
		var b := Home.stage_data(Home.building)
		_status.text = "Building: %s - %s left (counts real play time)" % [b["name"], _hours_text(Home.remaining_seconds())]
		_bar.visible = true
		_bar.value = Home.fraction()
	else:
		_bar.visible = false
		_status.text = "Nothing is being built." if not Home.options().is_empty() else "Fully built. Nothing more to add here yet."
	for c in _options.get_children():
		c.queue_free()
	for id in Home.options():
		_options.add_child(_option_row(id))


func _option_row(id: String) -> Control:
	var d := Home.stage_data(id)
	var box := VBoxContainer.new()
	var name_l := Label.new()
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.text = "%s - %s (you have %s), %s" % [d["name"], Home.cost_text(int(d["cost"])), Economy.money_text(Economy.money), _hours_text(float(d["build_hours"]) * 3600.0)]
	box.add_child(name_l)
	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size = Vector2.ZERO
	info.modulate = Color(1, 1, 1, 0.7)
	var perk := Home.perk_text(id)
	info.text = d["description"] + ("\nGives: " + perk + "." if perk != "" else "")
	box.add_child(info)
	var reqs := PackedStringArray()
	for r in Home.requirement_status(id):
		reqs.append(("[x] " if r["ok"] else "[ ] ") + Home.requirement_text(r))
	if not Economy.can_afford(int(d["cost"])):
		reqs.append("[ ] need %s" % Home.cost_text(int(d["cost"])))
	if not reqs.is_empty():
		var rl := Label.new()
		rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rl.text = "   ".join(reqs)
		box.add_child(rl)
	var btn := Button.new()
	btn.text = "Build"
	btn.disabled = not Home.can_start(id)
	if btn.disabled:
		btn.tooltip_text = "\n".join(Home.blockers(id))
	btn.pressed.connect(func() -> void: Home.start(id))
	box.add_child(btn)
	return box


## The visitor-sheet drop-down (filled once from residents.json) and the free-sheet text.
func _update_visitor_sheets() -> void:
	if _visitor_pick == null:
		return
	if _visitor_pick.item_count == 0:
		for id in Visits.visitor_sheet_ids():
			_visitor_pick.add_item(str(Residents.archetype(id).get("name", id)))
			_visitor_pick.set_item_metadata(_visitor_pick.item_count - 1, id)
	_visitor_label.text = Visits.debug_sheet_text()
