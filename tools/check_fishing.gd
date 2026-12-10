extends Node
## Checks the merged fishing job on a real island: every spot is tagged and claimable once, preferences are soft,
## claims are released, and job_for gives the right numbers per kind of spot. Never touches your save (it uses a
## test save path). Run: godot --path . res://tools/check_fishing.tscn

const TEST_SAVE := "user://check_fishing_save.json"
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
	for seed_value in [4242, 7, 123]:
		t.new_island(seed_value)
		_check(t)
	print("check_fishing: %d failures" % _bad)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	get_tree().quit(1 if _bad > 0 else 0)


func _cyc(job: Dictionary, lo: int, hi: int) -> bool:
	var c: Array = job["cycle"]
	return int(c[0]) == lo and int(c[1]) == hi


func _check(t: Terrarium) -> void:
	var m := t.map
	var from := m.entrance
	var cliffs := 0
	var docks := 0
	for s in m.fishing_spots:
		_expect(m.occ.has_tag(s["cell"], Occupancy.Tag.FISHING_SPOT), "every spot tile is tagged")
		if s["kind"] == "cliff":  # a person's body (about 4 px each side of the feet) stays on land, facing either way
			for dx in [-4.0, 4.0]:
				_expect(m.land_at((s["pos"] as Vector2) + Vector2(dx, 0)), "cliff spot: body on land (x%+.0f)" % dx)
		if s["kind"] == "cliff":
			cliffs += 1
		else:
			docks += 1
	_expect(cliffs >= 2 and docks >= 1, "island has cliff (%d) and dock (%d) spots" % [cliffs, docks])
	# A dock-preferring fisher gets a dock spot, a cliff-preferring one a cliff spot, and nobody gets a claimed one.
	var a := t.claim_fishing_spot(1, "dock", from)
	var b := t.claim_fishing_spot(2, "cliff", from)
	_expect(not a.is_empty() and a["kind"] == "dock", "dock preference gets a dock spot")
	_expect(not b.is_empty() and b["kind"] == "cliff", "cliff preference gets a cliff spot")
	_expect(a["cell"] != b["cell"], "two fishers never share a spot")
	var seen := {a["cell"]: true, b["cell"]: true}
	# Everyone else takes what is left; after the last spot the answer is "none", with no duplicates.
	var owner := 10
	while true:
		var s := t.claim_fishing_spot(owner, "any", from)
		if s.is_empty():
			break
		_expect(not seen.has(s["cell"]), "no spot is handed out twice")
		seen[s["cell"]] = true
		owner += 1
	_expect(seen.size() <= m.fishing_spots.size(), "claims never exceed the spots")
	# Soft preference: with every dock spot taken, a dock-lover still gets a (cliff) spot once one is released.
	t.release_fishing_spot(b, 2)
	var c := t.claim_fishing_spot(99, "dock", from)
	_expect(not c.is_empty() and c["cell"] == b["cell"], "preference falls back to any free spot")
	for o in range(10, owner):
		for s in m.fishing_spots:
			m.occ.release(s["cell"], o)
	m.occ.release(a["cell"], 1)
	m.occ.release(c["cell"], 99)
	_expect(not t.claim_fishing_spot(5, "any", from).is_empty(), "released spots can be claimed again")
	for s in m.fishing_spots:
		m.occ.release(s["cell"], 5)
	# The numbers per kind of spot.
	var pip := Residents.job_for("charlton")
	_expect(pip["id"] == "fishing" and _cyc(pip, 20, 45) and int(pip["yield"]) == 2, "charlton: dock numbers")
	var pip_cliff := Residents.job_for("charlton", "cliff")
	_expect(_cyc(pip_cliff, 5, 14) and int(pip_cliff["yield"]) == 1, "charlton at a cliff: cliff numbers")
	var miso := Residents.job_for("miso")
	_expect(int(miso["yield"]) == 1 and _cyc(miso, 5, 14), "miso: cliff numbers")
	_expect(not Residents.jobs.has("dock_fishing"), "dock_fishing is gone")
