extends Node
## Renders the game's built-in (code-drawn) look into the PNG sprite sheets under res://art/ and
## writes art/sprites.json and the templates. Run it from the project folder with a window (not
## --headless, it needs the renderer):
##
##     godot --path . res://tools/make_placeholders.tscn
##
## Re-running overwrites every placeholder PNG, so only run it to reset art you have not replaced.
## Frame sizes and pivots are measured from what is drawn, with a little headroom (more above
## plants and grass, for the wind sway). See ART_GUIDE.md.

const ROOT := "res://art/"
const VIEW := Vector2i(1400, 1000)
const ORIGIN := Vector2(700, 760)  # where a sprite's own (0, 0) lands in the render view
const PAD := 2
const SWAY_HEADROOM := 14  # extra empty rows above anything that sways

var _vp: SubViewport
var _manifest := {"version": 1, "sheets": {}}
var _tile_names := [
	"interior_0", "interior_1", "interior_2", "edge_se", "edge_sw", "edge_nw",
	"edge_ne", "corner_s", "corner_e", "corner_w", "corner_n", "strip_a",
	"strip_b", "peninsula_se", "peninsula_sw", "peninsula_nw", "peninsula_ne", "islet",
	"inner_s", "inner_e", "inner_w", "inner_n", "diag_s", "diag_n",
	"diag_e", "diag_w", "spare_0", "spare_1", "spare_2", "spare_3"]


## Small canvas item that runs a Callable in its _draw.
class Canvas extends Node2D:
	var fn := Callable()

	func _draw() -> void:
		if fn.is_valid():
			fn.call(self)


func _ready() -> void:
	await get_tree().process_frame
	Art.force_placeholders = true
	_vp = SubViewport.new()
	_vp.size = VIEW
	_vp.transparent_bg = true
	_vp.disable_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	for d in ["tiles", "plants", "grass", "cat", "creatures", "fish", "windmill", "ui", "effects", "icons", "templates"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROOT + d))

	await _tiles()
	await _grass()
	await _plants()
	await _cat()
	await _creatures()
	await _windmill()
	await _effects()
	await _ui_and_icons()
	_write_manifest()
	await _templates()
	Art.force_placeholders = false
	print("Placeholders written: %d sheets." % _manifest["sheets"].size())
	get_tree().quit()


# ------------------------------------------------------------------ rendering

## A transparent SubViewport hands back colours already multiplied by alpha (translucent pixels
## come out too dark). PNGs and the game's blending want straight alpha, so divide it back out.
func _straight(img: Image) -> void:
	var d := img.get_data()
	var i := 0
	var n := d.size()
	while i < n:
		var a := d[i + 3]
		if a > 0 and a < 255:
			d[i] = mini(255, (d[i] * 255 + a / 2) / a)
			d[i + 1] = mini(255, (d[i + 1] * 255 + a / 2) / a)
			d[i + 2] = mini(255, (d[i + 2] * 255 + a / 2) / a)
		i += 4
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, d)


func _save(img: Image, file: String) -> void:
	_straight(img)
	img.save_png(ProjectSettings.globalize_path(ROOT + file))


## Renders `node` with its origin at `at` and returns the whole view as an image.
func _snap(node: Node2D, at := ORIGIN) -> Image:
	node.position = at
	_vp.add_child(node)
	await get_tree().process_frame
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	_vp.remove_child(node)
	node.queue_free()
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return img


func _canvas(fn: Callable, at := ORIGIN) -> Image:
	var c := Canvas.new()
	c.fn = fn
	return await _snap(c, at)


## Union of the non-empty areas of `shots`, relative to ORIGIN (or `origin`).
func _union(shots: Array, origin := ORIGIN) -> Rect2i:
	var u := Rect2i()
	var first := true
	for img in shots:
		var r: Rect2i = (img as Image).get_used_rect()
		if r.size == Vector2i.ZERO:
			continue
		u = r if first else u.merge(r)
		first = false
	return Rect2i(u.position - Vector2i(origin), u.size)


## Cuts every shot to one common frame (the union grown by PAD and `headroom` above), lays the
## frames out in a row and saves the PNG. Returns the sheet entry for sprites.json.
func _sheet(id: String, file: String, shots: Array, extra := {}, headroom := 0, union_override := Rect2i(),
		origin := ORIGIN) -> Dictionary:
	var u := union_override if union_override.size != Vector2i.ZERO else _union(shots, origin)
	var left := u.position.x - PAD
	var top := u.position.y - PAD - headroom
	var size := Vector2i(u.size.x + PAD * 2, u.size.y + PAD * 2 + headroom)
	var strip := Image.create(size.x * shots.size(), size.y, false, Image.FORMAT_RGBA8)
	for i in shots.size():
		var src: Image = shots[i]
		strip.blit_rect(src, Rect2i(Vector2i(origin) + Vector2i(left, top), size), Vector2i(i * size.x, 0))
	_save(strip, file)
	var entry := {"file": file, "frame": [size.x, size.y], "frames": shots.size(),
		"pivot": [-left, -top]}
	entry.merge(extra, true)
	_manifest["sheets"][id] = entry
	return entry


# ---------------------------------------------------------------------- tiles

func _tiles() -> void:
	var cols := 6
	var fw := int(Tuning.TILE.x)
	var fh := int(Tuning.TILE.y + Tuning.THICKNESS)
	var names := _tile_names
	var rows := ceili(float(names.size()) / cols)
	var atlas := Image.create(fw * cols, fh * rows, false, Image.FORMAT_RGBA8)
	for i in names.size():
		var piece: String = names[i]
		if piece.begins_with("spare") or piece == "interior_2":
			continue  # left blank: free slots for the artist
		var base := piece.trim_suffix("_0").trim_suffix("_1")
		var checker := 1 if piece == "interior_1" else 0
		# One render per cell, cut to exactly the cell, so a lip at a tile's tip cannot spill into
		# its neighbour in the atlas.
		var shot := await _canvas(func(ci: Canvas) -> void:
			IslandPlaceholder.draw_piece(ci, base, Vector2(fw * 0.5, Tuning.TILE.y * 0.5), checker, Vector2i(i, 0)),
			Vector2.ZERO)
		atlas.blit_rect(shot, Rect2i(0, 0, fw, fh), Vector2i((i % cols) * fw, (i / cols) * fh))
	_save(atlas, "tiles/tiles_atlas.png")
	_manifest["sheets"]["tiles.atlas"] = {"file": "tiles/tiles_atlas.png", "frame": [fw, fh],
		"frames": names.size(), "columns": cols, "pivot": [fw / 2, int(Tuning.TILE.y / 2)], "names": names}


# ---------------------------------------------------------------------- grass

func _grass() -> void:
	for spec in [["tuft", 4, "grass/tuft.png"], ["flower", 4, "grass/flower.png"], ["rock", 5, "grass/rock.png"]]:
		var kind: String = spec[0]
		var shots := []
		for v in spec[1]:
			var d := Decor.new()
			d.kind = kind
			d.variant = v
			d.material = null
			var shot := await _snap_with_material_cleared(d, ORIGIN - Decor.offset_for(kind, v))
			shots.append(shot)
		_sheet("grass." + kind, spec[2], shots, {"fps": 0, "loop": true}, 0 if kind == "rock" else SWAY_HEADROOM)


## Nodes that set a wind material in _ready: clear it before the first draw.
func _snap_with_material_cleared(n: CanvasItem, at: Vector2) -> Image:
	n.position = at
	_vp.add_child(n)
	n.material = null
	await get_tree().process_frame
	n.queue_redraw()
	await get_tree().process_frame
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	_vp.remove_child(n)
	n.queue_free()
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return img


# --------------------------------------------------------------------- plants

func _plants() -> void:
	for sp in Content.sorted_species():
		if sp.kind != SpeciesData.Kind.PLANT:
			continue
		var shots := []
		for growth in [0.7, 1.5, 2.5, 3.0]:
			var p := Plant.new()
			p.species = sp
			p.growth = growth
			p.wilt = 0.0
			p.bare = true
			shots.append(await _snap_with_material_cleared(p, ORIGIN))
		_sheet("plants." + sp.id, "plants/%s.png" % sp.id, shots,
			{"columns": 4, "fps": 0, "loop": true, "names": ["seed", "sprout", "mature", "flowering"]}, SWAY_HEADROOM)


# ------------------------------------------------------------------------ cat

func _cat() -> void:
	# Every cat sheet shares one frame size and pivot, so the artist can swap poses freely.
	var plan := [
		["idle", [[0.0, 1.0]], 0.0, true],
		["walk", [[0.0, 1.0], [0.1745, 1.0], [0.349, 1.0], [0.5236, 1.0]], 6.0, true],
		["sit", [[0.0, 1.0]], 0.0, true],
		["fish", [[0.0, 1.0]], 0.0, true],
		["nap", [[0.0, 1.0]], 0.0, true],
		["react", [[0.0, 0.88], [0.0, 0.62], [0.0, 0.38], [0.0, 0.12]], 4.0 / Tuning.CAT_REACT_SECONDS, false],
	]
	var all := {}
	var union := Rect2i()
	var first := true
	for entry in plan:
		var shots := []
		for fr in entry[1]:
			var c := Cat.new()
			c.bare = true
			c._anim = entry[0]
			c._t = fr[0]
			c._react_t = fr[1]
			c.facing = 1.0
			shots.append(await _snap(c))
		all[entry[0]] = shots
		var u := _union(shots)
		union = u if first else union.merge(u)
		first = false
	for entry in plan:
		_sheet("cat." + entry[0], "cat/%s.png" % entry[0], all[entry[0]],
			{"fps": entry[2], "loop": entry[3]}, 0, union)


# ------------------------------------------------------------------ creatures

func _creatures() -> void:
	for sp in Content.sorted_species():
		if sp.kind != SpeciesData.Kind.CREATURE:
			continue
		var shots := []
		# rest, move_a, move_b, sleep (hopping is added by the game in code).
		for spec in [[0.0, false, true], [0.0, true, true], [PI / 14.0, true, true], [0.0, false, false]]:
			var cr := Creature.new()
			cr.species = sp
			cr.bare = true
			cr.bare_awake = spec[2]
			cr._t = spec[0]
			cr._moving = spec[1]
			cr._facing = 1.0
			shots.append(await _snap(cr))
		_sheet("creatures." + sp.id, "creatures/%s.png" % sp.id, shots,
			{"columns": 4, "fps": 0, "loop": true, "names": ["rest", "move_a", "move_b", "sleep"]})


# ------------------------------------------------------------------- windmill

func _windmill() -> void:
	var tiers := Content.sorted_windmill_tiers()
	var ground: Image = await _snap_windmill(0, "ground", 0.0)
	_sheet("windmill.ground", "windmill/ground.png", [ground], {"fps": 0})
	for t in tiers.size():
		var d: WindmillTierData = tiers[t]
		var tower: Image = await _snap_windmill(t, "tower", 0.0)
		_sheet("windmill.tower_%d" % t, "windmill/tower_%d.png" % t, [tower], {"fps": 0})
		# Sails: square frames centred on the hub, covering one blade's turn (the sails look the
		# same after 1/blade_count of a full turn). A broken tier is one fixed frame.
		var hub := Vector2(0, 0)
		var count := 1 if d.damage > 0.5 else 12
		var sym := maxi(1, d.blade_count)
		var shots := []
		for i in count:
			var angle := TAU / sym * float(i) / float(count)
			shots.append(await _snap_windmill(t, "sails", angle, true))
		var half := ceili((d.blade_length + 9.0) * Tuning.WINDMILL_SCALE) + PAD
		var size := half * 2
		var strip := Image.create(size * shots.size(), size, false, Image.FORMAT_RGBA8)
		for i in shots.size():
			strip.blit_rect(shots[i], Rect2i(Vector2i(ORIGIN) - Vector2i(half, half), Vector2i(size, size)),
				Vector2i(i * size, 0))
		_save(strip, "windmill/sails_%d.png" % t)
		_manifest["sheets"]["windmill.sails_%d" % t] = {"file": "windmill/sails_%d.png" % t,
			"frame": [size, size], "frames": shots.size(), "pivot": [half, half], "fps": 0,
			"symmetry": sym}


## Renders one windmill part. For "sails" the hub is placed at ORIGIN.
func _snap_windmill(tier: int, part: String, angle: float, at_hub := false) -> Image:
	var w := Windmill.new()
	w.part = part
	w._angle = angle
	w.tier = tier
	_vp.add_child(w)
	w.tiers = Content.sorted_windmill_tiers()
	w.set_process(false)
	w._gust_timer.stop()
	w.position = ORIGIN - (w.hub_offset() if at_hub else Vector2.ZERO)
	w.queue_redraw()
	await get_tree().process_frame
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	_vp.remove_child(w)
	w.queue_free()
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return img


# -------------------------------------------------------------------- effects

func _effects() -> void:
	var heart := await _canvas(func(ci: Canvas) -> void:
		var col := Color(1.0, 0.45, 0.55)
		ci.draw_circle(Vector2(-3, 0), 3.5, col)
		ci.draw_circle(Vector2(3, 0), 3.5, col)
		ci.draw_colored_polygon(PackedVector2Array([Vector2(-6.5, 1.0), Vector2(6.5, 1.0), Vector2(0, 9.0)]), col))
	_sheet("effects.heart", "effects/heart.png", [heart], {"fps": 0})
	var sparkle := await _canvas(func(ci: Canvas) -> void:
		var col := Color(1.0, 0.95, 0.6)
		ci.draw_line(Vector2(-3.5, 0), Vector2(3.5, 0), col, 1.5)
		ci.draw_line(Vector2(0, -3.5), Vector2(0, 3.5), col, 1.5))
	_sheet("effects.sparkle", "effects/sparkle.png", [sparkle], {"fps": 0})
	var drop := await _canvas(func(ci: Canvas) -> void:
		ci.draw_circle(Vector2.ZERO, 2.5, Color(0.4, 0.7, 1.0)))
	_sheet("effects.drop", "effects/drop.png", [drop], {"fps": 0})
	var cloud := await _canvas(func(ci: Canvas) -> void:
		IslandPlaceholder.draw_cloud(ci, Vector2.ZERO, 1.0))
	_sheet("effects.cloud", "effects/cloud.png", [cloud], {"fps": 0})
	var fish := await _canvas(func(ci: Canvas) -> void:
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.55))
		ci.draw_circle(Vector2.ZERO, 8.0, Color.WHITE)
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		ci.draw_colored_polygon(PackedVector2Array([Vector2(-6, 0), Vector2(-14, -5), Vector2(-14, 5)]), Color.WHITE)
		ci.draw_circle(Vector2(4, -1), 1.3, Color(0.1, 0.1, 0.12)))
	_sheet("fish.pop", "fish/pop.png", [fish], {"fps": 0})


# ---------------------------------------------------------------- ui and icons

func _ui_and_icons() -> void:
	var panel := await _canvas(func(ci: Canvas) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.1, 0.12, 0.16, 0.92)
		sb.set_corner_radius_all(10)
		ci.draw_style_box(sb, Rect2(0, 0, 32, 32)),
		Vector2.ZERO)
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.blit_rect(panel, Rect2i(0, 0, 32, 32), Vector2i.ZERO)
	_save(img, "ui/panel.png")
	_manifest["sheets"]["ui.panel"] = {"file": "ui/panel.png", "frame": [32, 32], "frames": 1,
		"pivot": [0, 0], "margin": 12}
	var fish_icon := await _canvas(func(ci: Canvas) -> void:
		var col := Color(0.55, 0.8, 1.0)
		ci.draw_set_transform(Vector2(7, 8), 0.0, Vector2(1.0, 0.6))
		ci.draw_circle(Vector2.ZERO, 6.0, col)
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		ci.draw_colored_polygon(PackedVector2Array([Vector2(11, 8), Vector2(15.5, 4), Vector2(15.5, 12)]), col)
		ci.draw_circle(Vector2(4, 7), 1.0, Color(0.1, 0.1, 0.12)),
		Vector2.ZERO)
	_icon("fish", fish_icon)
	var flour_icon := await _canvas(func(ci: Canvas) -> void:
		ci.draw_colored_polygon(PackedVector2Array([Vector2(3, 6), Vector2(13, 6), Vector2(14, 14), Vector2(2, 14)]), Color(0.95, 0.9, 0.78))
		ci.draw_polyline(PackedVector2Array([Vector2(4, 6), Vector2(8, 2), Vector2(12, 6)]), Color(0.7, 0.62, 0.45), 1.5)
		ci.draw_rect(Rect2(5, 9, 6, 2), Color(0.8, 0.7, 0.5)),
		Vector2.ZERO)
	_icon("flour", flour_icon)


func _icon(name: String, shot: Image) -> void:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.blit_rect(shot, Rect2i(0, 0, 16, 16), Vector2i.ZERO)
	_save(img, "icons/%s.png" % name)
	_manifest["sheets"]["icons." + name] = {"file": "icons/%s.png" % name, "frame": [16, 16],
		"frames": 1, "pivot": [0, 0]}


# ------------------------------------------------------------------ the files

func _write_manifest() -> void:
	# One sheet per line, keys sorted: easy to read and to edit by hand.
	var ids: Array = _manifest["sheets"].keys()
	ids.sort()
	var lines := PackedStringArray()
	for id in ids:
		var e: Dictionary = _manifest["sheets"][id]
		var keys: Array = e.keys()
		keys.sort()
		var parts := PackedStringArray()
		for k in keys:
			parts.append("%s: %s" % [JSON.stringify(k), JSON.stringify(e[k])])
		lines.append("\t\t%s: {%s}" % [JSON.stringify(id), ", ".join(parts)])
	var f := FileAccess.open(ProjectSettings.globalize_path(ROOT + "sprites.json"), FileAccess.WRITE)
	f.store_string("{\n\t\"version\": 1,\n\t\"sheets\": {\n" + ",\n".join(lines) + "\n\t}\n}\n")
	f.close()


func _templates() -> void:
	var sheets: Dictionary = _manifest["sheets"]
	await _tile_template()
	await _pivot_template("plant", sheets["plants.fern"], "Plant: base of the stem sits on the pivot.\nLeave empty rows at the top: it sways there.")
	await _pivot_template("cat", sheets["cat.idle"], "Cat: feet on the pivot, facing right\n(the game mirrors it for left).")
	await _pivot_template("windmill", sheets["windmill.tower_2"], "Windmill tower: middle of the base on the pivot.\nSails are a separate sheet, centred on the hub.")


## The tile atlas as a blank template: every cell labelled, the 88x44 diamond outlined, the cliff
## band below it shaded, and a faint pixel grid.
func _tile_template() -> void:
	var cols := 6
	var fw := int(Tuning.TILE.x)
	var fh := int(Tuning.TILE.y + Tuning.THICKNESS)
	var names := _tile_names
	var rows := ceili(float(names.size()) / cols)
	var img := await _canvas(func(ci: Canvas) -> void:
		var font := ThemeDB.fallback_font
		for i in names.size():
			var o := Vector2((i % cols) * fw, (i / cols) * fh)
			ci.draw_rect(Rect2(o, Vector2(fw, fh)), Color(0.12, 0.12, 0.14))
			ci.draw_rect(Rect2(o + Vector2(0, Tuning.TILE.y), Vector2(fw, Tuning.THICKNESS)), Color(0.22, 0.17, 0.14, 0.6))
			for gx in range(0, fw, 8):
				ci.draw_line(o + Vector2(gx, 0), o + Vector2(gx, fh), Color(1, 1, 1, 0.05), 1.0)
			for gy in range(0, fh, 8):
				ci.draw_line(o + Vector2(0, gy), o + Vector2(fw, gy), Color(1, 1, 1, 0.05), 1.0)
			var poly := IslandMap.piece_polygon(names[i], o + Vector2(fw * 0.5, Tuning.TILE.y * 0.5))
			var closed := poly.duplicate()
			closed.append(poly[0])
			ci.draw_polyline(closed, Color(0.5, 0.9, 0.5, 0.9), 1.0)
			ci.draw_rect(Rect2(o, Vector2(fw, fh)), Color(1, 1, 1, 0.25), false, 1.0)
			ci.draw_circle(o + Vector2(fw * 0.5, Tuning.TILE.y * 0.5), 1.5, Color(1, 0.3, 0.9))
			ci.draw_string(font, o + Vector2(3, fh - 3), names[i], HORIZONTAL_ALIGNMENT_LEFT, fw - 4, 9, Color(1, 1, 1, 0.85)),
		Vector2.ZERO)
	var out := Image.create(fw * cols, fh * rows, false, Image.FORMAT_RGBA8)
	out.blit_rect(img, Rect2i(0, 0, fw * cols, fh * rows), Vector2i.ZERO)
	out.save_png(ProjectSettings.globalize_path(ROOT + "templates/tile_atlas_template.png"))


## An empty frame of `entry`'s size with the pivot marked, the ground line and the headroom band.
func _pivot_template(name: String, entry: Dictionary, note: String) -> void:
	var fw: int = entry["frame"][0]
	var fh: int = entry["frame"][1]
	var pv := Vector2(float(entry["pivot"][0]), float(entry["pivot"][1]))
	var margin := 70
	var img := await _canvas(func(ci: Canvas) -> void:
		ci.draw_rect(Rect2(Vector2.ZERO, Vector2(fw + 4, fh + margin)), Color(0.12, 0.12, 0.14))
		ci.draw_rect(Rect2(2, 2, fw, fh), Color(0.2, 0.2, 0.24))
		for gx in range(0, fw, 8):
			ci.draw_line(Vector2(2 + gx, 2), Vector2(2 + gx, 2 + fh), Color(1, 1, 1, 0.05), 1.0)
		for gy in range(0, fh, 8):
			ci.draw_line(Vector2(2, 2 + gy), Vector2(2 + fw, 2 + gy), Color(1, 1, 1, 0.05), 1.0)
		ci.draw_rect(Rect2(2, 2, fw, SWAY_HEADROOM), Color(0.3, 0.6, 1.0, 0.18))
		ci.draw_line(Vector2(2, 2 + pv.y), Vector2(2 + fw, 2 + pv.y), Color(0.3, 1.0, 0.4, 0.9), 1.0)
		ci.draw_line(Vector2(2 + pv.x, 2), Vector2(2 + pv.x, 2 + fh), Color(1, 0.3, 0.9, 0.5), 1.0)
		ci.draw_circle(Vector2(2 + pv.x, 2 + pv.y), 2.5, Color(1, 0.3, 0.9))
		ci.draw_rect(Rect2(2, 2, fw, fh), Color(1, 1, 1, 0.4), false, 1.0)
		var font := ThemeDB.fallback_font
		var lines := (note + "\n%dx%d, pivot (%d, %d)\nblue band = headroom, green line = ground" % [fw, fh, pv.x, pv.y]).split("\n")
		for i in lines.size():
			ci.draw_string(font, Vector2(4, fh + 16 + i * 12), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.9)),
		Vector2.ZERO)
	var w := maxi(fw + 4, 330)
	var out := Image.create(w, fh + margin, false, Image.FORMAT_RGBA8)
	out.blit_rect(img, Rect2i(0, 0, w, fh + margin), Vector2i.ZERO)
	out.save_png(ProjectSettings.globalize_path(ROOT + "templates/%s_pivot_template.png" % name))
