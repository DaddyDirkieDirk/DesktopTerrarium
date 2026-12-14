extends Node
## The home building: which stage stands, what is being built, and how far along it is.
##
## All stages come from res://content/building/home.json (see its _readme): ONE line of upgrades, each stage with name, description, the
## stage that follows it (`next`), its looks (visual choices, same stats), what the island must have first
## (`requires`: counts, play time since the last upgrade, special flags), what it costs in MONEY (`cost`), how long
## it takes (`build_hours`), its perks (`storage_cap`, `carry_bonus`) and which drawn layers it has.
##
## Construction time is REAL hours of play. It is fed by Terrarium's tick (which already clamps a tick
## to 5 s, so a sleeping laptop does not count), it is NOT scaled by the game-speed button, it keeps
## counting while the window is minimised, and it does not run while the game is closed (offline
## catch-up never calls advance()).

signal changed          # anything about the building changed (stage, construction, progress step)
signal completed(stage_id: String)

const PATH := "res://content/building/home.json"
const DEFAULT_CANVAS := Vector2(128, 128)

## stage id -> Dictionary (the JSON entry, with defaults filled in)
var stages := {}
var start_id := "tent"
## Art sheet the body is drawn from (home.json `sheet`); a future skin points this at another sheet with the same frame order.
var sheet_id := "home.main"
## Shared canvas of every stage, px. Set in the data file (default 128x128).
var canvas := DEFAULT_CANVAS
## Layout of the building's working tiles unless a stage says otherwise (see layout()).
var default_layout: Dictionary = Tuning.HOME_LAYOUT_DEFAULT

var stage := "tent"        # the stage that stands now
var building := ""         # stage under construction, "" when none
var building_look := ""    # the look picked for it (becomes the stage's look when it is finished)
var looks := {}            # stage id -> look id chosen when it was built (a stage not in here shows its first look)
var progress := 0.0        # play seconds spent on `building`
var since_upgrade := 0.0   # play seconds since the last construction finished (or the game began)
## Special flags set by events (set_flag): id -> true. Their descriptions come from the data file.
var flags := {}
var flag_labels := {}

## Returns {"weeds": n, "creatures": n}; the Terrarium sets this.
var counts_provider := Callable()

var _emit_acc := 0.0


func _ready() -> void:
	_load()
	stage = start_id


# ------------------------------------------------------------------ data

func _load() -> void:
	stages.clear()
	canvas = DEFAULT_CANVAS
	default_layout = Tuning.HOME_LAYOUT_DEFAULT
	flag_labels.clear()
	if not FileAccess.file_exists(PATH):
		push_warning("Home: %s not found; using one empty stage." % PATH)
		stages["tent"] = _fill("tent", {"name": "Tent"})
		return
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(PATH)) != OK or not json.data is Dictionary:
		push_warning("Home: %s is not valid JSON (line %d: %s)." % [PATH, json.get_error_line(), json.get_error_message()])
		stages["tent"] = _fill("tent", {"name": "Tent"})
		return
	var d: Dictionary = json.data
	var cv: Array = d.get("canvas", [])
	if cv.size() == 2 and float(cv[0]) > 0.0 and float(cv[1]) > 0.0:
		canvas = Vector2(float(cv[0]), float(cv[1]))
	default_layout = _merged_layout(Tuning.HOME_LAYOUT_DEFAULT, d.get("layout", {}), "layout")
	var fl: Dictionary = d.get("flags", {})
	for k in fl:
		flag_labels[str(k)] = str(fl[k])
	start_id = str(d.get("start", "tent"))
	sheet_id = str(d.get("sheet", sheet_id))
	var raw: Dictionary = d.get("stages", {})
	for id in raw:
		stages[str(id)] = _fill(str(id), raw[id])
	if stages.is_empty():
		stages["tent"] = _fill("tent", {"name": "Tent"})
	if not stages.has(start_id):
		start_id = str(stages.keys()[0])
	for id in stages:
		for n in stages[id]["next"]:
			if not stages.has(n):
				push_warning("Home: stage '%s' lists unknown next stage '%s'." % [id, n])


func _fill(id: String, e: Dictionary) -> Dictionary:
	var layers: Array = e.get("layers", [{"id": "body"}])
	var next: Array = []
	for n in e.get("next", []):
		next.append(str(n))
	return {
		"id": id,
		"name": str(e.get("name", id.capitalize())),
		"description": str(e.get("description", "")),
		"requires": e.get("requires", {}),
		"cost": maxi(0, int(e.get("cost", 0))),
		"storage_cap": clampi(int(e.get("storage_cap", Tuning.STORAGE_CAP_DEFAULT)), 1, Tuning.STOCK_HARD_MAX),
		"carry_bonus": clampi(int(e.get("carry_bonus", 0)), 0, Tuning.CARRY_HARD_MAX),
		"resident_cap": clampi(int(e.get("resident_cap", 2)), 1, Tuning.MAX_RESIDENTS),
		"build_hours": maxf(0.0, float(e.get("build_hours", 0.0))),
		"next": next,
		"layers": layers,
		"looks": _fill_looks(e.get("looks", [])),
		"layout": _merged_layout(default_layout, e.get("layout", {}), id),
	}


## The looks of a stage: [{id, name, frame}], at least one. A stage without any gets a single look on frame 0.
func _fill_looks(raw: Array) -> Array:
	var out: Array = []
	for l in raw:
		if l is Dictionary and str(l.get("id", "")) != "":
			out.append({"id": str(l["id"]), "name": str(l.get("name", l["id"])), "frame": maxi(0, int(l.get("frame", 0)))})
	if out.is_empty():
		out.append({"id": "a", "name": "", "frame": 0})
	return out


## `over` laid over `base`, checked against the plot's geometry; a bad layout falls back to `base` with a warning.
## The door is a footprint cell on the south-east (+x) wall, the counter one on the south-west (+y) wall; the
## serving spot and the waiting spots are in the row along the +y face; the delivery point is in the column
## along the +x face. All offsets are from the plot's smallest-x, smallest-y corner.
func _merged_layout(base: Dictionary, over: Dictionary, label: String) -> Dictionary:
	var out := base.duplicate(true)
	for k in over:
		out[k] = over[k]
	var w := Tuning.HOME_PLOT_W
	var dd := Tuning.HOME_PLOT_D
	var ok := true
	var seen := {}
	if ok:
		var door: Array = out.get("door", [])
		var delivery: Array = out.get("delivery", [])
		ok = door.size() == 2 and int(door[0]) == w - 1 and int(door[1]) >= 0 and int(door[1]) < dd
		ok = ok and delivery.size() == 2 and int(delivery[0]) == w and int(delivery[1]) >= 0 and int(delivery[1]) < dd
	if not ok:
		push_warning("Home: the layout of '%s' is not valid (see the readme in home.json); using the default." % label)
		return base.duplicate(true)
	return out


## The working tiles of the stage that stands now: {"door", "counter", "serving", "waiting": [...],
## "delivery"}, each an offset [dx, dy] from the plot origin (IslandMap.set_layout turns them into cells).
func layout() -> Dictionary:
	return current().get("layout", default_layout)


func stage_data(id: String) -> Dictionary:
	return stages.get(id, {})


func current() -> Dictionary:
	return stage_data(stage)


## The stages the player may start building now (empty while something is under construction).
func options() -> Array[String]:
	var out: Array[String] = []
	if building != "":
		return out
	for n in current().get("next", []):
		if stages.has(n):
			out.append(n)
	return out


## Canvas px of the footprint's bottom point below the pivot (4x4 tiles of 32x16: 32 px).
func foot_below() -> float:
	return float(Tuning.HOME_PLOT_W + Tuning.HOME_PLOT_D) * Tuning.TILE.y * 0.25


# ------------------------------------------------------------------ looks (visual choices; never change the stats)

## The looks a stage offers (see home.json). More than one: the player picks when upgrading.
func looks_of(id: String) -> Array:
	return stage_data(id).get("looks", [{"id": "a", "name": "", "frame": 0}])


## True if upgrading to `id` asks the player to pick a look.
func needs_choice(id: String) -> bool:
	return looks_of(id).size() > 1


## The look stage `id` shows: the one chosen when it was built, else its first.
func look_of(id: String) -> Dictionary:
	var all := looks_of(id)
	for l in all:
		if str(l["id"]) == str(looks.get(id, "")):
			return l
	return all[0]


## The frame of the sheet the building shows now.
func look_frame() -> int:
	return int(look_of(stage)["frame"])


var _art_rect := Rect2()
var _art_rect_valid := false


func _forget_art_rect() -> void:
	_art_rect_valid = false


## Where the building's pixels are, relative to the building's position (the footprint's middle): the union of the opaque pixels of
## every frame of its sheet, so the click area and the click-through shape follow the art, not the (mostly empty) canvas, and do not change when
## a look does. Without art (the code-drawn placeholder) it is the canvas standing on the footprint.
func art_rect() -> Rect2:
	if not Art.reloaded.is_connected(_forget_art_rect):
		Art.reloaded.connect(_forget_art_rect)  # (Art is loaded after Home, so this cannot be done in _ready)
	if _art_rect_valid:
		return _art_rect
	var s := Art.sheet(sheet_id)
	var out := Rect2(Vector2(-canvas.x * 0.5, foot_below() - canvas.y), canvas)
	if s != null and s.image != null:
		var union := Rect2i()
		var any := false
		for i in s.count:
			var used := s.image.get_region(Rect2i(s.region(i))).get_used_rect()
			if used.size == Vector2i.ZERO:
				continue
			union = used if not any else union.merge(used)
			any = true
		if any:
			var k := float(s.scale)
			out = Rect2((Vector2(union.position) - s.pivot) * k, Vector2(union.size) * k)
	_art_rect = out
	_art_rect_valid = true
	return out


# ------------------------------------------------------------------ requirements

func _count(key: String) -> int:
	match key:
		"residents":
			return Residents.resident_count()
		"weeds", "creatures":
			if counts_provider.is_valid():
				return int((counts_provider.call() as Dictionary).get(key, 0))
	return 0


## One entry per requirement of a stage: {key, label, have, need, ok}. `have`/`need` are numbers for counts and for
## hours since the last upgrade; each flag is its own entry (need 1, have 0 or 1).
func requirement_status(id: String) -> Array[Dictionary]:
	return status_of(stage_data(id).get("requires", {}))


## The same for any requirement dictionary (a stage's `requires`, a pool entry's `arrival`).
func status_of(req: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key in req:
		var k := str(key)
		match k:
			"flags":
				for f in req[key]:
					var fid := str(f)
					var has := flags.has(fid)
					out.append({"key": "flag", "label": str(flag_labels.get(fid, fid)),
						"have": 1 if has else 0, "need": 1, "ok": has})
			"hours_since_upgrade":
				var need_h := float(req[key])
				var have_h := since_upgrade / 3600.0
				out.append({"key": k, "label": "", "have": have_h, "need": need_h, "ok": have_h >= need_h})
			_:
				var need := int(req[key])
				var have := _count(k)
				out.append({"key": k, "label": "", "have": have, "need": need, "ok": have >= need})
	return out


func requirements_met(id: String) -> bool:
	for r in requirement_status(id):
		if not r["ok"]:
			return false
	return true


func can_start(id: String) -> bool:
	return building == "" and options().has(id) and requirements_met(id) \
		and Economy.can_afford(int(stage_data(id)["cost"]))


## Why `id` cannot be started right now: one line per unmet requirement, plus missing money. Empty when it can.
func blockers(id: String) -> Array[String]:
	var out: Array[String] = []
	if building != "":
		out.append("Something is already being built.")
	for r in requirement_status(id):
		if not r["ok"]:
			out.append(requirement_text(r))
	var cost := int(stage_data(id).get("cost", 0))
	if not Economy.can_afford(cost):
		out.append("Needs %s (you have %s)." % [Economy.money_text(cost), Economy.money_text(Economy.money)])
	return out


## What `id` gives over the stage that stands now, e.g. "Store holds 40 (+20), carry +1". Empty if nothing.
func perk_text(id: String) -> String:
	var d := stage_data(id)
	var cur := current()
	var parts: Array[String] = []
	var cap := int(d.get("storage_cap", 0))
	var cur_cap := int(cur.get("storage_cap", 0))
	if cap != cur_cap:
		parts.append("store holds %d (%+d)" % [cap, cap - cur_cap])
	var rc := int(d.get("resident_cap", 0)) - int(cur.get("resident_cap", 0))
	if rc != 0:
		parts.append("room for %d more" % rc if rc > 0 else "room for %d fewer" % -rc)
	var cb := int(d.get("carry_bonus", 0)) - int(cur.get("carry_bonus", 0))
	if cb != 0:
		parts.append("carry %+d" % cb)
	return ", ".join(parts).capitalize() if not parts.is_empty() else ""


## True when every requirement in `req` holds (an empty one always does).
func meets(req: Dictionary) -> bool:
	for r in status_of(req):
		if not r["ok"]:
			return false
	return true


## How many residents (the cat included) the current stage houses.
func resident_cap() -> int:
	return int(current().get("resident_cap", 2))


## Extra units every resident can carry from the current stage.
func carry_bonus() -> int:
	return int(current().get("carry_bonus", 0))


func flag_set(id: String) -> bool:
	return flags.has(id)


## Sets a special flag (see `flags` in home.json). Safe to call repeatedly.
func set_flag(id: String) -> void:
	if flags.has(id):
		return
	flags[id] = true
	changed.emit()


func requirement_text(r: Dictionary) -> String:
	match r["key"]:
		"flag":
			return str(r["label"])
		"hours_since_upgrade":
			return "%.2f / %.2f h since the last upgrade" % [minf(r["have"], r["need"]), r["need"]]
	var label: String = {"weeds": "weeds", "creatures": "critters", "residents": "residents"}.get(r["key"], r["key"])
	return "%d / %d %s" % [mini(r["have"], r["need"]), r["need"], label]


func cost_text(cost: int) -> String:
	return Economy.money_text(cost) if cost > 0 else "free"


# ------------------------------------------------------------------ construction

## Pays and starts the upgrade to `id` with the look `look` (empty: the first). False if it is not allowed right now or the look is not one of the stage's.
func start(id: String, look := "") -> bool:
	if not can_start(id):
		return false
	var pick := look if look != "" else str(looks_of(id)[0]["id"])
	if not looks_of(id).any(func(l: Dictionary) -> bool: return str(l["id"]) == pick):
		return false
	Economy.spend(int(stage_data(id)["cost"]))
	building = id
	building_look = pick
	progress = 0.0
	changed.emit()
	if total_seconds() <= 0.0:
		_complete()
	return true


func total_seconds() -> float:
	return float(stage_data(building).get("build_hours", 0.0)) * 3600.0 if building != "" else 0.0


func remaining_seconds() -> float:
	return maxf(0.0, total_seconds() - progress)


func fraction() -> float:
	var t := total_seconds()
	return clampf(progress / t, 0.0, 1.0) if t > 0.0 else 0.0


## Adds real play seconds. Called by the Terrarium tick only.
func advance(seconds: float) -> void:
	if seconds <= 0.0:
		return
	if building == "":
		since_upgrade += seconds
		return
	progress += seconds
	if progress >= total_seconds():
		_complete()
		return
	# Progress bars only need to move now and then; do not repaint the window every tick.
	_emit_acc += seconds
	if _emit_acc >= 5.0:
		_emit_acc = 0.0
		changed.emit()


func _complete() -> void:
	var done := building
	stage = done
	looks[done] = building_look if building_look != "" else str(looks_of(done)[0]["id"])
	building_look = ""
	building = ""
	progress = 0.0
	since_upgrade = 0.0
	completed.emit(done)
	changed.emit()


# ------------------------------------------------------------------ debug (the debug panel)

func debug_skip(seconds: float) -> void:
	advance(seconds)
	changed.emit()


func debug_complete() -> void:
	if building != "":
		_complete()


func debug_set_stage(id: String) -> void:
	if stages.has(id):
		stage = id
		building = ""
		progress = 0.0
		changed.emit()


func debug_reset() -> void:
	looks.clear()
	flags.clear()
	since_upgrade = 0.0
	debug_set_stage(start_id)


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	return {"stage": stage, "building": building, "building_look": building_look, "looks": looks.duplicate(),
		"progress": progress, "since_upgrade": since_upgrade, "flags": flags.keys()}


## Stages of the old two-path tree and where they went in the single line: [stage now, look now].
const LEGACY_STAGES := {"fishing_hut": ["cabin", "b"], "workshop": ["cottage", "b"], "lighthouse": ["cottage", "b"]}


func set_state(d: Dictionary) -> void:
	looks.clear()
	for k in (d.get("looks", {}) as Dictionary):
		looks[str(k)] = str(d["looks"][k])
	var saved_stage := str(d.get("stage", start_id))
	stage = _migrated(saved_stage)
	if LEGACY_STAGES.has(saved_stage):
		looks[stage] = str(LEGACY_STAGES[saved_stage][1])
	if not stages.has(stage):
		stage = start_id
	building = _migrated(str(d.get("building", "")))
	if building != "" and not stages.has(building):
		building = ""
	building_look = str(d.get("building_look", ""))
	if LEGACY_STAGES.has(str(d.get("building", ""))):
		building_look = str(LEGACY_STAGES[str(d["building"])][1])
	progress = maxf(0.0, float(d.get("progress", 0.0)))
	since_upgrade = maxf(0.0, float(d.get("since_upgrade", 0.0)))
	flags.clear()
	for f in d.get("flags", []):
		flags[str(f)] = true
	changed.emit()


## An old save's stage id in today's line (the old branches became the B looks); other ids stay.
func _migrated(id: String) -> String:
	if LEGACY_STAGES.has(id):
		var m: Array = LEGACY_STAGES[id]
		return str(m[0])
	return id
