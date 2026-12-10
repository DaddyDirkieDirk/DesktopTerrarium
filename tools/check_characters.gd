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
