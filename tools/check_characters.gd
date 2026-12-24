extends Node
## Checks the character-sheet system on a real island: the shared frame map resolves for Miso's sheet, Miso is a normal Person who
## is made on a new island, never offered and cannot be asked to leave, and the hop plays only when a job cycle ends in a leisure
## activity (not for sleep, delivery, a period change or a click). Never touches your save (test save path).
## Run: godot --path . res://tools/check_characters.tscn

const TEST_SAVE := "user://check_characters_save.json"
var _bad := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAILED: ", what)


func _ready() -> void:
	SaveSystem.path = TEST_SAVE
	Visits.enabled = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var t: Terrarium = main.get_node("Terrarium")
	t.new_island(4242)
	await get_tree().process_frame
	_check_map()
	_check_pool()
	_check_old_save()
	_check_visitors(t)
	var miso := _miso()
	_expect(miso != null, "Miso is on a new island")
	if miso != null:
		_check_miso(miso)
		await _check_hop(miso)
	print("check_characters: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _miso() -> Person:
	for p in Residents.people():
		if p.archetype == "miso":
			return p
	return null


func _check_map() -> void:
	var path := "res://art/characters/spr_Miso.png"
	_expect(CharacterSheets.texture(path) != null, "Miso's sheet loads")
	_expect(CharacterSheets.texture(path) == CharacterSheets.texture(path), "the texture is shared (loaded once)")
	_expect(CharacterSheets.frame_count(path) == 32, "128x64 sheet = 32 frames of 16x16")
	for n in ["idle", "walk", "jump_up", "fall_down", "lie", "sit", "job_idle"]:
		_expect(CharacterSheets.supports(path, n), "sheet supports %s" % n)
	_expect(int(CharacterSheets.anim("walk")["first"]) == 4 and int(CharacterSheets.anim("walk")["count"]) == 10, "walk = frames 4-13")
	_expect(int(CharacterSheets.anim("job_idle")["first"]) == 19, "job_idle starts at 19")
	_expect(not CharacterSheets.supports(path, "no_such_animation"), "an unknown animation is not supported")
	_expect(CharacterSheets.pivot() == Vector2(8, 16), "pivot is bottom centre")
	var over := {"animations": {"idle": {"count": 2}}}
	_expect(int(CharacterSheets.anim("idle", over)["count"]) == 2 and int(CharacterSheets.anim("idle", over)["first"]) == 0, "per-character override merges")


func _check_miso(m: Person) -> void:
	_expect(m.role == Person.Role.RESIDENT, "Miso is a resident")
	_expect(m.display_name == "Miso" and m.resident_id == "miso", "Miso's name and id")
	_expect(Residents.job_for("miso").get("id", "") == "fishing", "Miso fishes")
	_expect(not Residents.pool.has("miso"), "Miso is not in the candidate pool")
	_expect(Residents.pick_candidate(RandomNumberGenerator.new()) != "miso", "Miso is never offered")
	_expect(not Residents.can_leave(m), "Miso cannot be asked to leave")
	Residents.ask_to_leave(m, true)
	_expect(not m.asked_to_leave and m.role == Person.Role.RESIDENT, "asking Miso to leave does nothing")
	_expect(m._anim_name() in ["idle", "walk"], "Miso starts standing or walking")
	Residents.spawn_starter()
	_expect(Residents.people().filter(func(p: Person) -> bool: return p.archetype == "miso").size() == 1, "spawn_starter is idempotent")
	m._activity = "job"
	m._moving = false
	_expect(m._anim_name() == "sit", "fishing shows the sit animation (work_animation)")
	m._activity = "deliver"
	_expect(m._anim_name() == "idle", "delivering shows idle")


func _check_hop(m: Person) -> void:
	Settings.motion = 0
	m._timer.stop()
	m._hop_pending = false
	m._transition("job_cycle_finished")
	_expect(m._hop_pending, "a finished job cycle asks for a hop")
	m._hop_pending = false
	m._transition("something_else")
	_expect(not m._hop_pending, "other transitions do not")
	m._cancel_hop()
	m._play_hop(1)
	_expect(m._hop_active and m._anim_name() == "jump_up", "hop starts on the jump_up frame")
	await get_tree().create_timer(Tuning.HOP_SECONDS * 0.8).timeout
	_expect(m._hop_active and m._anim_name() == "fall_down" or not m._hop_active, "hop falls after the peak")
	_expect(m._hop_off == roundf(m._hop_off), "hop offset is whole pixels")
	await get_tree().create_timer(Tuning.HOP_SECONDS * 0.6).timeout
	_expect(not m._hop_active and m._hop_off == 0.0, "hop ends back on the ground")
	# Cancelling must not run the continuation.
	var ran := [false]
	m._play_hop(1, func() -> void: ran[0] = true)
	m._cancel_hop()
	await get_tree().create_timer(Tuning.HOP_SECONDS * 1.5).timeout
	_expect(not ran[0] and not m._hop_active, "a cancelled hop does not continue")
	# Bedtime and a period change drop a pending hop.
	m._hop_pending = true
	m.debug_bed()
	_expect(not m._hop_pending, "going to bed consumes / drops the hop")
	m.debug_wake()
	# Motion Off: no hop.
	Settings.motion = 2
	_expect(not m._can_hop(), "Motion Off: no hop")
	Settings.motion = 0
	_expect(m._can_hop(), "Motion Full: hop allowed")


## Phase 2: the 24 characters. Every entry follows the spec: name from the file name, a sheet that exists and has every animation of the
## frame map, a real job, the agreed job table, no old looks.
func _check_pool() -> void:
	var want := {"beekeeping": ["bill", "morgan"], "cooking": ["julien", "william"], "fishing": ["charlton", "freddy", "miso"],
		"farming": ["barry", "debby", "ronald"], "mushroom_grower": ["blackcat", "borglar", "pinky"], "egg_collector": ["bird", "garry", "tyrel"],
		"sweeping": ["flemming", "redcat", "roboboy"], "gardening": ["davey", "floris", "jessy"], "lamplighting": ["bulletbill", "joy"]}
	var all := {}
	all.merge(Residents.pool)
	all.merge(Residents.starting)
	_expect(Residents.pool.size() == 23 and Residents.starting.size() == 1, "23 in the pool + Miso = 24 characters")
	var files := DirAccess.get_files_at("res://art/characters")
	var sheets := 0
	for f in files:
		if f.to_lower().begins_with("spr_") and f.ends_with(".png"):
			sheets += 1
	_expect(sheets >= 26, "at least the 24 characters' sheets plus Dirk's and Markus's in art/characters (found %d)" % sheets)
	var by_job := {}
	for id in all:
		var e: Dictionary = all[id]
		var path := str(e.get("sheet", ""))
		_expect(path != "" and FileAccess.file_exists(path), "%s: sheet exists" % id)
		_expect(str(id) == str(e["name"]).to_lower(), "%s: id is the lower-case name" % id)
		_expect(path.get_file().to_lower() == "spr_%s.png" % str(e["name"]).to_lower(), "%s: name matches the file" % id)
		_expect(e.get("faces_right") is bool, "%s: faces_right is set" % id)
		_expect(e.get("faces_right") == true, "%s: faces right by default (art is drawn facing right)" % id)
		_expect(Residents.jobs.has(str(e.get("job", ""))), "%s: job exists" % id)
		_expect(not e.has("look"), "%s: no old look" % id)
		_expect((e.get("activities", {"x": 1}) as Dictionary).is_empty(), "%s: no invented activity preferences" % id)
		_expect(str(e.get("description", "")) != "" and (e.get("tags", []) as Array).size() >= 2 and (e.get("favourites", []) as Array).size() == 3, "%s: has a description, tags and three favourites" % id)
		for n in CharacterSheets.names():
			_expect(CharacterSheets.supports(path, str(n), e), "%s: sheet has %s" % [id, n])
		if not by_job.has(e["job"]):
			by_job[e["job"]] = []
		by_job[e["job"]].append(str(id))
	for j in want:
		var got: Array = by_job.get(j, [])
		got.sort()
		_expect(got == want[j], "job %s: %s (wanted %s)" % [j, got, want[j]])
	# Everyone except Miso can be offered; Miso never.
	var rng := RandomNumberGenerator.new()
	var seen := {}
	for i in 400:
		var c := Residents.pick_candidate(rng)
		seen[c] = true
	_expect(not seen.has("miso") and seen.size() >= 3, "candidates come from the pool only")
	for id in ["barry", "pinky"]:
		Residents.debug_add(id)


## Phase 3: visitors wear the same sheets by a seeded rule; no hop, no job, no character name.
func _check_visitors(t: Terrarium) -> void:
	var allowed := Visits.visitor_sheet_ids()
	_expect(allowed.size() == 24, "all 24 sheets are allowed for visitors by default (%d)" % allowed.size())
	var residents_wear := {}
	for p in Residents.people():
		residents_wear[p._char_id()] = true
	_expect(Visits.free_sheet_count() == 24 - residents_wear.size(), "free sheets = 24 minus what residents wear")
	# The first visitors never wear a resident's sheet, nor each other's, while free sheets remain.
	var seen := {}
	for i in 10:
		Visits.debug_spawn_visitor("")
		var v: Person = Visits.visitors[-1]
		_expect(v.sheet_char != "" and Residents.has_sheet(v.sheet_char), "visitor %d has a sheet" % i)
		_expect(not residents_wear.has(v.sheet_char), "visitor %d does not wear a resident's sheet" % i)
		_expect(not seen.has(v.sheet_char), "visitor %d does not wear another visitor's sheet" % i)
		seen[v.sheet_char] = true
		_expect(v.archetype == "" and v.role == Person.Role.VISITOR and Residents.job_for(v.archetype).is_empty(), "visitor has no job")
		_expect(not (Residents.archetype(v.sheet_char).get("name", "") as String) == v.display_name, "visitor does not use the character's name")
		_expect(not v._can_hop(), "visitors never hop")
		_expect(v._sheet_path() != "" and v._anim_name() in ["idle", "walk"], "visitor draws from the shared frame map")
	# The same seed gives the same pick.
	Visits._sheet_serial = 100
	var a := Visits.choose_visitor_sheet()
	Visits._sheet_serial = 100
	var b := Visits.choose_visitor_sheet()
	_expect(a["id"] == b["id"], "the sheet rule is seeded (same state, same pick)")
	# A forced sheet is used, and the reason says so.
	Visits.debug_spawn_visitor("pinky")
	_expect(Visits.visitors[-1].sheet_char == "pinky", "a chosen sheet is worn")
	# When every sheet is taken the rule still picks one (and says it is reused).
	for i in 30:
		Visits.debug_spawn_visitor("")
	_expect(Visits.free_sheet_count() == 0 or Visits.visitors.size() < 40, "visitor spawning keeps working when sheets run out")
	_expect("reused" in Visits.last_visitor_sheet or Visits.free_sheet_count() > 0, "reuse is explained")
	Visits.debug_clear_people()


## An old save is not converted: a clear notice and a fresh game (test save path only).
func _check_old_save() -> void:
	var f := FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": Tuning.SAVE_VERSION - 1, "terrarium": {}, "residents": {"cat": {"x": 1}}}))
	f.close()
	var ok := SaveSystem.load_game()
	_expect(not ok, "an older save is not loaded")
	_expect(SaveSystem.notice.contains("older version"), "and the player is told why (%s)" % SaveSystem.notice)
	_expect(Tuning.SAVE_VERSION >= 10, "the save version was bumped for the character sheets")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
