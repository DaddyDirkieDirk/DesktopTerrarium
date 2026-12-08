extends Node
## Generates many islands and checks every rule of the two plots. Run: godot --path . res://tools/check_generation.tscn
## (F6 in the editor). Touches no save file. Prints a summary and any failing seed; quits when done.

const SEEDS := 500


func _ready() -> void:
	var bad := 0
	var fallbacks := 0
	var fallback := IslandPlots.fallback_mask()
	for s in SEEDS:
		var mask := IslandShape.generate(s)
		if mask == fallback:
			fallbacks += 1
		var errors := _check(mask, s)
		if not errors.is_empty():
			bad += 1
			print("seed %d FAILED: %s" % [s, ", ".join(errors)])
	# Saved islands from before the plots: a plain blob must be repaired, not rejected.
	for s in 50:
		var old := IslandShape.generate(s)
		var m := IslandMap.new()
		m.setup(IslandShape.with_plots(old, s), s)
		if m.home_cell == IslandMap.NO_CELL or m.pier_cell == IslandMap.NO_CELL:
			bad += 1
			print("with_plots seed %d FAILED" % s)
	print("check_generation: %d islands, %d failed, %d used the fallback block" % [SEEDS, bad, fallbacks])
	get_tree().quit(1 if bad > 0 else 0)


func _check(mask: PackedByteArray, s: int) -> Array[String]:
	var e: Array[String] = []
	var m := IslandMap.new()
	m.setup(mask, s)
	if m.home_cell == IslandMap.NO_CELL:
		e.append("no home plot")
		return e
	if m.pier_cell == IslandMap.NO_CELL:
		e.append("no dock")
		return e
	for c in IslandPlots.home_cells(m.home_cell):
		if not m.is_land(c) or m.is_diagonal(c):
			e.append("home cell not flat land %s" % c)
			break
	for c in m.entrance_strip:
		if not m.is_land(c) or m.is_diagonal(c):
			e.append("entrance not flat land %s" % c)
			break
	for c in m.pier_approach:
		if not m.is_land(c) or m.is_diagonal(c):
			e.append("dock approach not flat land %s" % c)
			break
	for c in m.pier_platform:
		if m.is_land(c):
			e.append("dock platform on land %s" % c)
			break
	if m.is_land(m.home_cell + Vector2i(0, -1)):
		e.append("land behind the home")
	if not m.is_walkable(m.entrance):
		e.append("entrance not walkable")
	# Every stage's working tiles: the door and counter are building walls, the delivery point, the serving
	# spot and the waiting spots are walkable and reachable from the dock.
	for sid in Home.stages:
		var lay: Dictionary = Home.stages[sid]["layout"]
		for key in ["door", "counter"]:
			if not m.structure_cells.has(IslandPlots.layout_cell(m.home_cell, lay[key])):
				e.append("%s: %s is not a building cell" % [sid, key])
		var spots: Array = [lay["serving"], lay["delivery"]] + (lay["waiting"] as Array)
		for off in spots:
			var sc := IslandPlots.layout_cell(m.home_cell, off)
			if not m.is_walkable(sc) or not m.is_reachable(sc, m.pier_cell):
				e.append("%s: working tile %s is not walkable or not reachable" % [sid, sc])
	if not m.is_reachable(m.entrance, m.pier_cell):
		e.append("dock cannot be reached from the entrance")
	if not m.is_reachable(m.entrance, m.nearest_walkable(Vector2i(8, 8))):
		e.append("middle of the island cannot be reached")
	if IslandPlots.plot_distance(m.home_cell, m.pier_cell) < Tuning.PLOT_GAP:
		e.append("plots too close")
	if m.bounds.size.x > Tuning.WINDOW_SIZE.x - 2.0 * Tuning.WINDOW_MARGIN:
		e.append("too wide for the window (%d)" % int(m.bounds.size.x))
	if m.bounds.size.y > Tuning.TIP_MAX_Y - Tuning.WINDOW_MARGIN:
		e.append("too tall for the window (%d)" % int(m.bounds.size.y))
	return e
