extends Node
## Renders the game's built-in (code-drawn) look into the PNG sprite sheets under res://art/ and
## writes art/sprites.json and the templates. Run it from the project folder with a window (not
## --headless, it needs the renderer):
##
##     godot --path . res://tools/make_placeholders.tscn
##
## Re-running overwrites every placeholder PNG, so only run it to reset art you have not replaced.
## Frame sizes and pivots are measured from what is drawn, with a little headroom (more above
## weeds and grass, for the wind sway). See ART_GUIDE.md.

const ROOT := "res://art/"
const VIEW := Vector2i(1400, 1000)
const ORIGIN := Vector2(700, 760)  # where a sprite's own (0, 0) lands in the render view
const PAD := 1
## The code-drawn placeholders (cat, weeds, effects...) are written in "design pixels" for 88 px
## tiles. They are rendered inside a holder scaled by Tuning.TILE_SCALE (see _holder), so they come
## out at the current tile size. Tiles and icons are drawn natively, unscaled.
const SWAY_HEADROOM := 6  # extra empty rows above anything that sways (about 14 px at 88 px tiles)

## How much the code-drawn "design pixel" placeholders are scaled: Tuning.TILE_SCALE for things that follow the tiles
## (weeds, grass, critters), Tuning.FIXED_SCALE for things that kept their size when tiles went to 16 px (the cat,
## effects).
var _scale := Tuning.TILE_SCALE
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
	for d in ["tiles", "weeds", "grass", "cat", "creatures", "fish", "ui", "effects", "icons", "templates"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROOT + d))

	print("placeholders: _tiles ...")
	await _tiles()
	print("placeholders: _grass ...")
	await _grass()
	print("placeholders: _weeds ...")
	await _weeds()
	_scale = Tuning.FIXED_SCALE
	print("placeholders: _cat ...")
	await _cat()
	_scale = Tuning.TILE_SCALE
	print("placeholders: _creatures ...")
	await _creatures()
	_scale = Tuning.FIXED_SCALE
	print("placeholders: _effects ...")
	await _effects()
	_scale = Tuning.TILE_SCALE
	print("placeholders: _ui_and_icons ...")
	await _ui_and_icons()
	print("placeholders: writing the manifest and tables ...")
	_write_manifest()
	_write_size_table()
	print("placeholders: _templates ...")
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


## Puts `node` in the view with its origin at `at`. Scaled holders draw design-pixel code at the
## current tile size; the node's own position stays zero inside the holder.
func _holder(node: Node2D, at: Vector2, scaled: bool) -> Node2D:
	var h := Node2D.new()
	h.position = at
	h.scale = Vector2.ONE * (_scale if scaled else 1.0)
	node.position = Vector2.ZERO
	h.add_child(node)
	_vp.add_child(h)
	return h


## Renders `node` with its origin at `at` and returns the whole view as an image.
func _snap(node: Node2D, at := ORIGIN, scaled := true) -> Image:
	var h := _holder(node, at, scaled)
	await get_tree().process_frame
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	_vp.remove_child(h)
	h.queue_free()
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return img


func _canvas(fn: Callable, at := ORIGIN, scaled := true) -> Image:
	var c := Canvas.new()
	c.fn = fn
	return await _snap(c, at, scaled)


func _po2(n: int) -> int:
	var p := 1
	while p < n:
		p *= 2
	return p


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
	if first:  # nothing drawn at all: a 2x2 stub at the origin, never a huge canvas
		return Rect2i(-1, -1, 2, 2)
	return Rect2i(u.position - Vector2i(origin), u.size)


## Cuts every shot to one common frame (the union grown by PAD and `headroom` above), lays the
## frames out in a row and saves the PNG. Returns the sheet entry for sprites.json.
func _sheet(id: String, file: String, shots: Array, extra := {}, headroom := 0, union_override := Rect2i(),
		origin := ORIGIN, footprint := Vector2i.ZERO, min_canvas := Vector2i.ZERO) -> Dictionary:
	var u := union_override if union_override.size != Vector2i.ZERO else _union(shots, origin)
	# Canvas rules: power-of-two width and height; the pivot (the object's position, the centre of
	# its footprint) sits at the horizontal middle; the bottom of the footprint is the bottom of the
	# canvas (art that hangs lower pushes the canvas down); everything taller grows upwards.
	var foot_below := ceili(footprint.y * Tuning.TILE.y * 0.5) if footprint.x > 0 else 0
	var half := maxi(-u.position.x + PAD, u.end.x + PAD)
	var top_ext := -u.position.y + PAD + headroom
	var bottom_ext := maxi(u.end.y + PAD, foot_below)
	var w := maxi(maxi(16, min_canvas.x), _po2(half * 2))
	var h := maxi(maxi(16, min_canvas.y), _po2(top_ext + bottom_ext))
	var pivot := Vector2i(w / 2, h - bottom_ext)
	var n := shots.size()
	var cols := _po2(mini(n, 4))
	var rows := _po2(ceili(float(n) / cols))
	var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
	for i in n:
		var src: Image = shots[i]
		sheet.blit_rect(src, Rect2i(Vector2i(origin) - pivot, Vector2i(w, h)),
			Vector2i((i % cols) * w, (i / cols) * h))
	_save(sheet, file)
	var entry := {"file": file, "frame": [w, h], "frames": n, "columns": cols,
		"pivot": [pivot.x, pivot.y]}
	if footprint.x > 0:
		entry["footprint"] = [footprint.x, footprint.y]
		entry["anchor"] = [pivot.x, pivot.y + foot_below]
	entry.merge(extra, true)
	_manifest["sheets"][id] = entry
	return entry


# ---------------------------------------------------------------------- tiles

func _tiles() -> void:
	var cols := 8  # 8 x 4 cells of 32x32 = a 256x128 sheet; 30 pieces + 2 spare slots
	var fw := _po2(ceili(Tuning.TILE.x))
	var fh := _po2(ceili(Tuning.TILE.y + Tuning.THICKNESS))  # diamond + cliff band, padded to a power of two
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
			Vector2.ZERO, false)
		atlas.blit_rect(shot, Rect2i(0, 0, fw, fh), Vector2i((i % cols) * fw, (i / cols) * fh))
	_save(atlas, "tiles/tiles_atlas.png")
	# Footprint 1x1: the diamond. Anchor = its bottom point (the y-sort line); the cliff band hangs below it.
	_manifest["sheets"]["tiles.atlas"] = {"file": "tiles/tiles_atlas.png", "frame": [fw, fh],
		"frames": names.size(), "columns": cols, "pivot": [fw / 2, int(Tuning.TILE.y / 2)], "names": names,
		"footprint": [1, 1], "anchor": [fw / 2, int(Tuning.TILE.y)]}


# ---------------------------------------------------------------------- grass

func _grass() -> void:
	for spec in [["flower", 4, "grass/flower.png"], ["rock", 5, "grass/rock.png"]]:
		var kind: String = spec[0]
		var shots := []
		for v in spec[1]:
			var d := Decor.new()
			d.kind = kind
			d.variant = v
			d.material = null
			var shot := await _snap_with_material_cleared(d, ORIGIN)
			shots.append(shot)
		_sheet("grass." + kind, spec[2], shots, {"fps": 0, "loop": true}, 0 if kind == "rock" else SWAY_HEADROOM,
			Rect2i(), ORIGIN, Vector2i(1, 1))


## Nodes that set a wind material in _ready: clear it before the first draw.
func _snap_with_material_cleared(n: CanvasItem, at: Vector2) -> Image:
	var h := _holder(n as Node2D, at, true)
	n.material = null
	await get_tree().process_frame
	n.queue_redraw()
	await get_tree().process_frame
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	_vp.remove_child(h)
	h.queue_free()
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return img


# --------------------------------------------------------------------- weeds

func _weeds() -> void:
	for sp in Content.sorted_species():
		if sp.kind != SpeciesData.Kind.WEED:
			continue
		var shots := []
		if sp.art_variants > 1:
			# One frame per LOOK (all fully grown), not per growth stage.
			for v in sp.art_variants:
				var w := Weed.new()
				w.species = sp
				w.growth = 3.0
				w.variant = v
				w.bare = true
				shots.append(await _snap_with_material_cleared(w, ORIGIN - Weed.tuft_offset(v)))
			_sheet("weeds." + sp.id, "weeds/%s.png" % sp.id, shots, {"columns": 4, "fps": 0, "loop": true},
				SWAY_HEADROOM, Rect2i(), ORIGIN, Vector2i(1, 1))
			continue
		for growth in [0.7, 1.5, 2.5, 3.0]:
			var p := Weed.new()
			p.species = sp
			p.growth = growth
			p.wilt = 0.0
			p.bare = true
			shots.append(await _snap_with_material_cleared(p, ORIGIN))
		_sheet("weeds." + sp.id, "weeds/%s.png" % sp.id, shots,
			{"columns": 4, "fps": 0, "loop": true, "names": ["seed", "sprout", "mature", "flowering"]}, SWAY_HEADROOM, Rect2i(), ORIGIN, Vector2i(1, 1))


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
			{"fps": entry[2], "loop": entry[3]}, 0, union, ORIGIN, Vector2i(1, 1))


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
			{"columns": 4, "fps": 0, "loop": true, "names": ["rest", "move_a", "move_b", "sleep"]}, 0, Rect2i(), ORIGIN, Vector2i(1, 1))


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
		ci.draw_line(Vector2(-5.0, 0), Vector2(5.0, 0), col, 3.0)
		ci.draw_line(Vector2(0, -5.0), Vector2(0, 5.0), col, 3.0))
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
		Vector2.ZERO, false)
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
		Vector2.ZERO, false)
	_icon("fish", fish_icon)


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


## Templates are drawn 1:1 with the real canvas (one template pixel = one art pixel), so they can be
## dropped in as a bottom layer in any pixel editor. No text is drawn on them (it would not fit);
## ART_GUIDE.md has the legend. Colours: white border = canvas, orange diamond = footprint on the
## grid, green line = sort line (bottom of the footprint), magenta cross = pivot (the object's
## position), blue band = empty rows kept free for wind sway.
func _templates() -> void:
	var sheets: Dictionary = _manifest["sheets"]
	await _tile_template()
	await _object_template("weed", sheets["weeds.fern"], true)
	await _object_template("grass", sheets["weeds.tuft"], true)
	await _object_template("cat", sheets["cat.idle"], false)
	await _object_template("creature", sheets["creatures.frog"], false)
	# The home building: one shared canvas for every stage (size from content/building/home.json).
	var hc := Home.canvas
	await _object_template("home", {"frame": [int(hc.x), int(hc.y)],
		"pivot": [int(hc.x) / 2, int(hc.y) - int(Home.foot_below())],
		"footprint": [Tuning.HOME_PLOT_W, Tuning.HOME_PLOT_D],
		"anchor": [int(hc.x) / 2, int(hc.y) - int(Home.foot_below())]}, false)
	# The dock: PIER_W x PIER_D platform, one 64x64 canvas, pivot at the platform centre.
	var dw := Tuning.PIER_W
	var dd := Tuning.PIER_D
	var tx := Tuning.TILE.x * 0.5
	var ty := Tuning.TILE.y * 0.5
	var dpv := Vector2(32, 32)
	var corners := PackedVector2Array()
	for uv in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
		var u: float = uv.x * dw * 0.5
		var v: float = uv.y * dd * 0.5
		corners.append(dpv + Vector2((u - v) * tx, (u + v) * ty))
	await _object_template("dock", {"frame": [64, 64], "pivot": [32, 32], "poly": corners}, false)
	# The bus (hovers by the dock; pivot = middle of its underside) and a visitor/resident (2 frames: stand, walk).
	await _object_template("bus", {"frame": [64, 32], "pivot": [32, 26]}, false)
	await _object_template("visitor", {"frame": [16, 32], "pivot": [8, 28]}, false)
	# Old file names from the 88 px layout.
	for old in ["plant", "cat"]:
		var p := ProjectSettings.globalize_path(ROOT + "templates/%s_pivot_template.png" % old)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func _diamond(c: Vector2, half_w: float, half_h: float) -> PackedVector2Array:
	return PackedVector2Array([c + Vector2(0, -half_h), c + Vector2(half_w, 0), c + Vector2(0, half_h),
		c + Vector2(-half_w, 0), c + Vector2(0, -half_h)])


## The tile atlas as a blank template: the 1x1 footprint diamond outlined in every cell, the cliff
## band below it shaded, the pivot marked, and a faint 8 px grid. Cell order is in ART_GUIDE.md.
func _tile_template() -> void:
	var cols := 8
	var fw := _po2(ceili(Tuning.TILE.x))
	var fh := _po2(ceili(Tuning.TILE.y + Tuning.THICKNESS))
	var names := _tile_names
	var rows := ceili(float(names.size()) / cols)
	var img := await _canvas(func(ci: Canvas) -> void:
		for i in names.size():
			var o := Vector2((i % cols) * fw, (i / cols) * fh)
			var c := o + Vector2(fw * 0.5, Tuning.TILE.y * 0.5)
			ci.draw_rect(Rect2(o, Vector2(fw, fh)), Color(0.2, 0.2, 0.24))
			ci.draw_rect(Rect2(o + Vector2(0, Tuning.TILE.y), Vector2(fw, Tuning.THICKNESS)), Color(0.35, 0.26, 0.2, 0.6))
			for gx in range(8, fw, 8):
				ci.draw_rect(Rect2(o + Vector2(gx, 0), Vector2(1, fh)), Color(1, 1, 1, 0.06))
			for gy in range(8, fh, 8):
				ci.draw_rect(Rect2(o + Vector2(0, gy), Vector2(fw, 1)), Color(1, 1, 1, 0.06))
			var poly := IslandMap.piece_polygon(names[i], c)
			var closed := poly.duplicate()
			closed.append(poly[0])
			ci.draw_polyline(closed, Color(1.0, 0.6, 0.1, 0.95), 1.0)
			ci.draw_rect(Rect2(o + Vector2(0, Tuning.TILE.y), Vector2(fw, 1)), Color(0.3, 1.0, 0.4, 0.8))
			ci.draw_rect(Rect2(c - Vector2(1, 0), Vector2(3, 1)), Color(1, 0.3, 0.9))
			ci.draw_rect(Rect2(c - Vector2(0, 1), Vector2(1, 3)), Color(1, 0.3, 0.9))
			ci.draw_rect(Rect2(o, Vector2(fw, fh)), Color(1, 1, 1, 0.5), false, 1.0),
		Vector2.ZERO, false)
	var out := Image.create(fw * cols, fh * rows, false, Image.FORMAT_RGBA8)
	out.blit_rect(img, Rect2i(0, 0, fw * cols, fh * rows), Vector2i.ZERO)
	out.save_png(ProjectSettings.globalize_path(ROOT + "templates/tile_atlas_template.png"))


## One empty canvas of `entry`'s size with its footprint, sort line, pivot and canvas bounds marked.
func _object_template(name: String, entry: Dictionary, sways: bool) -> void:
	var fw: int = entry["frame"][0]
	var fh: int = entry["frame"][1]
	var pv := Vector2(float(entry["pivot"][0]), float(entry["pivot"][1]))
	var fp: Array = entry.get("footprint", [])
	var an: Array = entry.get("anchor", [])
	var poly: PackedVector2Array = entry.get("poly", PackedVector2Array())
	var img := await _canvas(func(ci: Canvas) -> void:
		ci.draw_rect(Rect2(0, 0, fw, fh), Color(0.2, 0.2, 0.24))
		for gx in range(8, fw, 8):
			ci.draw_rect(Rect2(gx, 0, 1, fh), Color(1, 1, 1, 0.06))
		for gy in range(8, fh, 8):
			ci.draw_rect(Rect2(0, gy, fw, 1), Color(1, 1, 1, 0.06))
		if sways:
			ci.draw_rect(Rect2(0, 0, fw, SWAY_HEADROOM), Color(0.3, 0.6, 1.0, 0.22))
		if poly.size() > 0:
			ci.draw_polyline(poly, Color(1.0, 0.6, 0.1, 0.95), 1.0)
		elif fp.size() == 2:
			ci.draw_polyline(_diamond(pv, fp[0] * Tuning.TILE.x * 0.5, fp[1] * Tuning.TILE.y * 0.5),
				Color(1.0, 0.6, 0.1, 0.95), 1.0)
		if an.size() == 2:
			ci.draw_rect(Rect2(0, float(an[1]) - 1.0, fw, 1), Color(0.3, 1.0, 0.4, 0.9))
		ci.draw_rect(Rect2(pv.x - 2, pv.y, 5, 1), Color(1, 0.3, 0.9))
		ci.draw_rect(Rect2(pv.x, pv.y - 2, 1, 5), Color(1, 0.3, 0.9))
		ci.draw_rect(Rect2(0, 0, fw, fh), Color(1, 1, 1, 0.6), false, 1.0),
		Vector2.ZERO, false)
	var out := Image.create(fw, fh, false, Image.FORMAT_RGBA8)
	out.blit_rect(img, Rect2i(0, 0, fw, fh), Vector2i.ZERO)
	out.save_png(ProjectSettings.globalize_path(ROOT + "templates/%s_template.png" % name))


## Rewrites the size table inside ART_GUIDE.md (between the "sizes:start" and "sizes:end" markers)
## from the sheets just generated, so the guide always matches sprites.json.
func _write_size_table() -> void:
	var path := ProjectSettings.globalize_path("res://ART_GUIDE.md")
	if not FileAccess.file_exists(path):
		return
	var text := FileAccess.get_file_as_string(path)
	var a := text.find("<!-- sizes:start -->")
	var b := text.find("<!-- sizes:end -->")
	if a < 0 or b < a:
		return
	var t := Tuning.TILE_SIZE
	var rows := PackedStringArray([
		"| Sheet id | Sheet px | Canvas px (one frame) | Canvas in tiles | Frames | Footprint (tiles / px) | Pivot | Sort line y | Speed |",
		"|---|---|---|---|---|---|---|---|---|"])
	# Hand-drawn art (art/sprites_custom.json) replaces the generated entry of the same id in the table.
	var sheets: Dictionary = _manifest["sheets"].duplicate()
	var cpath := ProjectSettings.globalize_path("res://art/sprites_custom.json")
	if FileAccess.file_exists(cpath):
		var cj := JSON.new()
		if cj.parse(FileAccess.get_file_as_string(cpath)) == OK and cj.data is Dictionary \
				and cj.data.get("sheets") is Dictionary:
			for cid in cj.data["sheets"]:
				sheets[cid] = cj.data["sheets"][cid]
	var ids: Array = sheets.keys()
	ids.sort()
	for id in ids:
		var e: Dictionary = _manifest["sheets"][id]
		var fr: Array = e["frame"]
		var n := int(e.get("frames", 1))
		var cols := maxi(1, int(e.get("columns", n)))
		var sheet_w: int = int(fr[0]) * cols
		var sheet_h: int = int(fr[1]) * ceili(float(int(e.get("start", 0)) + n) / cols)
		var fp: Array = e.get("footprint", [])
		var foot := "-"
		if fp.size() == 2:
			foot = "%dx%d / %dx%d" % [fp[0], fp[1], int(fp[0]) * t, int(fp[1]) * t / 2]
		var an: Array = e.get("anchor", [])
		var fps := float(e.get("fps", 0))
		var drawn := "  (drawn %dx)" % int(e["scale"]) if int(e.get("scale", 1)) > 1 else ""
		rows.append("| `%s` | %dx%d | %dx%d%s | %.2gx%.2g | %d | %s | (%d, %d) | %s | %s |" % [
			id, sheet_w, sheet_h, fr[0], fr[1], drawn, float(fr[0]) * int(e.get("scale", 1)) / t, float(fr[1]) * int(e.get("scale", 1)) / t, n, foot,
			e["pivot"][0], e["pivot"][1], str(an[1]) if an.size() == 2 else "-",
			("%g fps" % fps) if fps > 0.0 else "-"])
	# Art that is drawn by hand and has no generated sheet yet (marked with a dagger): the home building
	# stages and their layers, the bus and the people. Sizes come from the data and the same rules.
	var hc := Home.canvas
	var hpy := int(hc.y) - int(Home.foot_below())
	var hfoot := "%dx%d / %dx%d" % [Tuning.HOME_PLOT_W, Tuning.HOME_PLOT_D,
		(Tuning.HOME_PLOT_W + Tuning.HOME_PLOT_D) * t / 2, (Tuning.HOME_PLOT_W + Tuning.HOME_PLOT_D) * t / 4]
	var hsize := "%dx%d" % [int(hc.x), int(hc.y)]
	var tiles := "%.2gx%.2g" % [hc.x / t, hc.y / t]
	var stage_ids: Array = Home.stages.keys()
	stage_ids.sort()
	for sid in stage_ids:
		rows.append("| `home.%s` † | %s | %s | %s | 1 | %s | (%d, %d) | %d | - |" % [
			sid, hsize, hsize, tiles, hfoot, int(hc.x) / 2, hpy, hpy])
		for l in Home.stages[sid]["layers"]:
			var lid := str(l.get("id", "body"))
			if lid == "body":
				continue
			var anim: bool = l.get("animated", false)
			rows.append("| `home.%s.%s` † | %s | %s | %s | %s | %s | (%d, %d) | %d | %s |" % [
				sid, lid, hsize if not anim else "%dx%d" % [int(hc.x) * 4, int(hc.y)], hsize, tiles,
				"4 (suggested)" if anim else "1", hfoot, int(hc.x) / 2, hpy, hpy,
				("%g fps" % float(l.get("fps", 2.0))) if anim else "-"])
	rows.append("| `home.construction` † | %s | %s | %s | 1 | %s | (%d, %d) | %d | - |" % [
		hsize, hsize, tiles, hfoot, int(hc.x) / 2, hpy, hpy])
	rows.append("| `bus.body` † | 64x32 | 64x32 | 2x1 | 1 | - | (32, 26) | - | - |")
	rows.append("| `visitors.walker` † | 32x32 | 16x32 | 0.5x1 | 2 (stand, walk) | - | (8, 28) | - | - |")
	rows.append("")
	rows.append("† Not generated yet: drawn in code until real art exists. Sizes are what the game expects. The home sort line is the pivot line (see DESIGN.md, Drawing order).")
	var out := text.substr(0, a) + "<!-- sizes:start -->\n" + "\n".join(rows) + "\n" + text.substr(b)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(out)
	f.close()
