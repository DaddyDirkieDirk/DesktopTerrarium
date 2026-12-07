extends Node
## The home building: which stage stands, what is being built, and how far along it is.
##
## All stages come from res://content/building/home.json (see its _readme): name, description, the
## stages it can grow into (`next`, so the tree can branch), what the island must have first
## (`requires`), what it costs (`cost`), how long it takes (`build_hours`) and which drawn layers it has.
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
## Shared canvas of every stage, px. Set in the data file (default 128x128).
var canvas := DEFAULT_CANVAS

var stage := "tent"        # the stage that stands now
var building := ""         # stage under construction, "" when none
var progress := 0.0        # play seconds spent on `building`

## Returns {"plants": n, "creatures": n}; the Terrarium sets this. Fish caught comes from Inventory.
var counts_provider := Callable()

var _emit_acc := 0.0


func _ready() -> void:
	_load()
	stage = start_id


# ------------------------------------------------------------------ data

func _load() -> void:
	stages.clear()
	canvas = DEFAULT_CANVAS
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
	start_id = str(d.get("start", "tent"))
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
		"cost": e.get("cost", {}),
		"build_hours": maxf(0.0, float(e.get("build_hours", 0.0))),
		"next": next,
		"layers": layers,
	}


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


# ------------------------------------------------------------------ requirements

func _count(key: String) -> int:
	match key:
		"fish_caught":
			var n := 0
			for id in Inventory.caught:
				n += int(Inventory.caught[id])
			return n
		"plants", "creatures":
			if counts_provider.is_valid():
				return int((counts_provider.call() as Dictionary).get(key, 0))
	return 0


## [{key, have, need, ok}] for one stage's requirements.
func requirement_status(id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var req: Dictionary = stage_data(id).get("requires", {})
	for key in req:
		var need := int(req[key])
		var have := _count(str(key))
		out.append({"key": str(key), "have": have, "need": need, "ok": have >= need})
	return out


func requirements_met(id: String) -> bool:
	for r in requirement_status(id):
		if not r["ok"]:
			return false
	return true


func can_start(id: String) -> bool:
	return building == "" and options().has(id) and requirements_met(id) \
		and Inventory.can_afford(stage_data(id).get("cost", {}))


static func requirement_text(r: Dictionary) -> String:
	var label: String = {"plants": "plants", "creatures": "critters", "fish_caught": "fish caught"}.get(r["key"], r["key"])
	return "%d / %d %s" % [mini(r["have"], r["need"]), r["need"], label]


static func cost_text(cost: Dictionary) -> String:
	var parts := PackedStringArray()
	for id in cost:
		parts.append("%d %s" % [int(cost[id]), str(id)])
	return ", ".join(parts) if not parts.is_empty() else "free"


# ------------------------------------------------------------------ construction

## Pays and starts building `id`. False if it is not allowed right now.
func start(id: String) -> bool:
	if not can_start(id):
		return false
	Inventory.spend(stage_data(id).get("cost", {}))
	building = id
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
	if building == "" or seconds <= 0.0:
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
	building = ""
	progress = 0.0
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
	debug_set_stage(start_id)


# ------------------------------------------------------------------ saving

func get_state() -> Dictionary:
	return {"stage": stage, "building": building, "progress": progress}


func set_state(d: Dictionary) -> void:
	stage = str(d.get("stage", start_id))
	if not stages.has(stage):
		stage = start_id
	building = str(d.get("building", ""))
	if building != "" and not stages.has(building):
		building = ""
	progress = maxf(0.0, float(d.get("progress", 0.0)))
	changed.emit()
