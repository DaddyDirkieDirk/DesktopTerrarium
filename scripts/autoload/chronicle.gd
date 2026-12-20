extends Node
## One event stream for the goals (milestones) and the logbook. Game code calls `note(event, n, ctx)` when something happens (a sale, a meal,
## a resident moving in ...). Event driven: nothing here runs per frame, and the day rolls over lazily the first time anything happens in a new day.
##  - Counters: a lifetime total, today's count and the best single day per event ("sale" = units sold, "meal", "earned" = coins ...).
##  - Goals (content/world/goals.json): the first few not-yet-done goals are open; one that is reached pays its reward and writes a log line.
##    Goals about live values (residents, appeal, stocked stalls) are re-checked when `recheck()` is called by the signals that change them.
##  - Logbook (content/ui/log.json): entries with random text variants turn events into lines on the day's page; see that file's readme.
## Saved under `chronicle` in the save (an optional key: an old save without it simply starts with empty counters).

signal goal_done(id: String)
signal changed

const GOALS_PATH := "res://content/world/goals.json"
const LOG_PATH := "res://content/ui/log.json"

var goals: Array = []  ## every goal, in file order
var open_slots := 3
var _log_cfg := {}

var total := {}  ## event -> lifetime count
var today := {}  ## event -> count in the current day
var best_day := {}  ## event -> the best single day so far
var streak := {}  ## event -> days in a row with at least one
var done := {}  ## goal id -> true
var titles: Array = []  ## earned titles, in order
var log: Array = []  ## [{day, text, goal}], oldest first

var _day := 0  ## the day `today` belongs to
var _line_counts := {}  ## log entry index -> lines written today
var _weather := ""
var _checking := false


func _ready() -> void:
	load_data()
	_day = TimeSystem.day_count
	_weather = Seasons.weather
	Shop.sale.connect(_on_sale)
	TimeSystem.event_fired.connect(func(e: String) -> void:
		if e == "midnight":
			_roll_day())
	Residents.changed.connect(recheck)
	Residents.appeal_changed.connect(func(_v: float) -> void: recheck())
	Kiosk.changed.connect(recheck)
	Home.completed.connect(func(stage: String) -> void:
		note("home_upgrade", 1, {"stage": str((Home.stages.get(stage, {}) as Dictionary).get("name", stage)).to_lower()}))
	Journal.discovered.connect(func(id: String) -> void:
		note("discovered", 1, {"species": Content.species[id].display_name.to_lower()}))
	Seasons.changed.connect(_on_weather)


func load_data(goals_path := GOALS_PATH, log_path := LOG_PATH) -> void:
	goals.clear()
	var g := _read_json(goals_path)
	open_slots = int(g.get("open_slots", 3))
	for e in g.get("goals", []):
		if e is Dictionary and str(e.get("id", "")) != "":
			goals.append(e)
	_log_cfg = _read_json(log_path)


static func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func reset() -> void:
	total.clear()
	today.clear()
	best_day.clear()
	streak.clear()
	done.clear()
	titles.clear()
	log.clear()
	_line_counts.clear()
	_day = TimeSystem.day_count
	changed.emit()


# ------------------------------------------------------------------ events

## Something happened: count it, write its log line if a template wants one, see whether a goal was reached.
func note(event: String, n := 1, ctx := {}) -> void:
	_roll_day()
	total[event] = int(total.get(event, 0)) + n
	today[event] = int(today.get(event, 0)) + n
	best_day[event] = maxi(int(best_day.get(event, 0)), int(today[event]))
	_write_line(event, ctx)
	recheck()
	changed.emit()


func _on_sale(units: int, money: int) -> void:
	note("sale", units)
	note("earned", money)


func _on_weather() -> void:
	if Seasons.weather != _weather:
		_weather = Seasons.weather
		note("weather", 0, {"weather": _weather})


## A new day began: update the streaks and the best days, write the day's summary line (under the day that ended), start fresh counters.
func _roll_day() -> void:
	var d := TimeSystem.day_count
	if d == _day:
		return
	var ended := _day
	if int(today.get("sale", 0)) > 0:
		_day = ended  # the summary belongs to the day that ended
		_write_line("day_end", {"n": int(today.get("sale", 0)), "money": int(today.get("earned", 0))})
	for ev in ["sale", "meal", "earned"]:
		streak[ev] = int(streak.get(ev, 0)) + 1 if int(today.get(ev, 0)) > 0 and d == ended + 1 else 0
	today.clear()
	_line_counts.clear()
	_day = d
	_prune_log()


# ------------------------------------------------------------------ goals

## Is this goal one of the open ones right now? (not done, its `after` goals done, and among the first `open_slots`)
func open_goals() -> Array:
	var out: Array = []
	for gl in goals:
		if done.has(str(gl["id"])):
			continue
		var ok := true
		for a in gl.get("after", []):
			if not done.has(str(a)):
				ok = false
		if ok:
			out.append(gl)
			if out.size() >= open_slots:
				break
	return out


## [current, target] of a goal.
func progress(gl: Dictionary) -> Array:
	var w: Dictionary = gl.get("when", {})
	if w.has("counter"):
		var c := str(w["counter"])
		if w.has("day"):
			return [int(best_day.get(c, 0)), int(w["day"])]
		return [int(total.get(c, 0)), int(w.get("total", 1))]
	if w.has("stat"):
		return [int(floor(stat(str(w["stat"])))), int(w.get("min", 1))]
	if w.has("streak"):
		var s := str(w["streak"])
		return [int(streak.get(s, 0)) + (1 if int(today.get(s, 0)) > 0 else 0), int(w.get("days", 1))]
	return [0, 1]


## A live value some goals look at.
func stat(id: String) -> float:
	match id:
		"residents":
			return float(Residents.resident_count())
		"appeal":
			return Residents.appeal()
		"stalls_stocked":
			var n := 0
			for s in Kiosk.stalls:
				if s.stock > 0:
					n += 1
			return float(n)
	return 0.0


## Completes every open goal that is reached (a finished goal can open the next one, so it loops).
func recheck() -> void:
	if _checking:
		return
	_checking = true
	var again := true
	while again:
		again = false
		for gl in open_goals():
			var p := progress(gl)
			if p[0] >= p[1]:
				_complete(gl)
				again = true
				break
	_checking = false


func _complete(gl: Dictionary) -> void:
	var id := str(gl["id"])
	done[id] = true
	var r: Dictionary = gl.get("reward", {})
	if r.has("money"):
		Economy.add_money(int(r["money"]))
	if r.has("decoration"):
		Workshop.inv_add(str(r["decoration"]))
	if r.has("title") and not titles.has(str(r["title"])):
		titles.append(str(r["title"]))
	_write_line("goal_done", {"goal": str(gl.get("name", id)).to_lower()}, true)
	var t: Terrarium = SaveSystem.terrarium
	if t != null:
		t.toast.emit("Goal reached: %s" % str(gl.get("name", id)))
	goal_done.emit(id)
	changed.emit()


## The reward as a short text ("Bench", "50 coins", "Title: Cook").
func reward_text(gl: Dictionary) -> String:
	var r: Dictionary = gl.get("reward", {})
	var parts: PackedStringArray = []
	if r.has("money"):
		parts.append("%d coins" % int(r["money"]))
	if r.has("decoration"):
		parts.append(str(Content.placeable_def(str(r["decoration"])).get("name", r["decoration"])))
	if r.has("title"):
		parts.append("title %s" % str(r["title"]))
	return ", ".join(parts)


# ------------------------------------------------------------------ the logbook

## Writes at most one line for `event`: the matching entries compete by weight, each limited per day. `keep` lines survive pruning.
func _write_line(event: String, ctx: Dictionary, keep := false) -> void:
	var entries: Array = _log_cfg.get("entries", [])
	var fields := ctx.duplicate()
	fields["n"] = int(ctx.get("n", today.get(event, 0)))
	var candidates: Array[int] = []
	var weight_sum := 0.0
	for i in entries.size():
		var e: Dictionary = entries[i]
		if str(e.get("event", "")) != event:
			continue
		var cap := int(e.get("max_per_day", _log_cfg.get("entry_max_per_day", 1)))
		if int(_line_counts.get(i, 0)) >= cap:
			continue
		var ok := true
		for k in (e.get("when", {}) as Dictionary):
			if str(ctx.get(k, "")) != str(e["when"][k]):
				ok = false
		if ok:
			candidates.append(i)
			weight_sum += float(e.get("weight", 1.0))
	if candidates.is_empty():
		return
	var roll := randf() * weight_sum
	var pick := candidates[0]
	for i in candidates:
		roll -= float(entries[i].get("weight", 1.0))
		if roll <= 0.0:
			pick = i
			break
	var variants: Array = entries[pick].get("text", [])
	if variants.is_empty():
		return
	var text := str(variants[randi() % variants.size()])
	for k in fields:
		text = text.replace("{%s}" % k, str(fields[k]))
	_line_counts[pick] = int(_line_counts.get(pick, 0)) + 1
	log.append({"day": _day, "text": text, "goal": keep})
	_prune_log()


## Keeps the last `keep_days` days and `max_per_day` lines each (the oldest non-goal line of a full day goes first).
func _prune_log() -> void:
	var keep_days := int(_log_cfg.get("keep_days", 7))
	var cap := int(_log_cfg.get("max_per_day", 6))
	log = log.filter(func(l: Dictionary) -> bool: return int(l["day"]) > _day - keep_days)
	var per_day := {}
	for l in log:
		per_day[int(l["day"])] = int(per_day.get(int(l["day"]), 0)) + 1
	for d in per_day:
		while per_day[d] > cap:
			var idx := -1
			for i in log.size():
				if int(log[i]["day"]) == d and not bool(log[i]["goal"]):
					idx = i
					break
			if idx < 0:
				break
			log.remove_at(idx)
			per_day[d] -= 1


## The log as pages: [{day, lines: [text]}], newest day first, newest line first.
func log_days() -> Array:
	var out: Array = []
	for i in range(log.size() - 1, -1, -1):
		var l: Dictionary = log[i]
		if out.is_empty() or int(out[-1]["day"]) != int(l["day"]):
			out.append({"day": int(l["day"]), "lines": []})
		out[-1]["lines"].append(str(l["text"]))
	return out


# ------------------------------------------------------------------ save

func get_state() -> Dictionary:
	return {"total": total.duplicate(), "today": today.duplicate(), "best_day": best_day.duplicate(), "streak": streak.duplicate(),
		"done": done.keys(), "titles": titles.duplicate(), "log": log.duplicate(true), "day": _day}


func set_state(d: Dictionary) -> void:
	reset()
	for k in (d.get("total", {}) as Dictionary):
		total[str(k)] = int(d["total"][k])
	for k in (d.get("today", {}) as Dictionary):
		today[str(k)] = int(d["today"][k])
	for k in (d.get("best_day", {}) as Dictionary):
		best_day[str(k)] = int(d["best_day"][k])
	for k in (d.get("streak", {}) as Dictionary):
		streak[str(k)] = int(d["streak"][k])
	for id in d.get("done", []):
		done[str(id)] = true
	for t in d.get("titles", []):
		titles.append(str(t))
	for l in d.get("log", []):
		if l is Dictionary:
			log.append({"day": int(l.get("day", 0)), "text": str(l.get("text", "")), "goal": bool(l.get("goal", false))})
	_day = int(d.get("day", TimeSystem.day_count))
	changed.emit()
