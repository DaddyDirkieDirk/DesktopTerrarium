class_name IslandGenerator
extends RefCounted
## Builds the starting island from a seed. The same seed always gives the same
## weeds, rocks, flower patches and lanterns (creature wander offsets are the
## only non-seeded part, and they move anyway).
## Only starter species are used, so a save's island does not depend on the journal.


static func generate(seed_value: int, island: Terrarium) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var cells := island.free_weed_cells()
	_shuffle(rng, cells)

	# Weeds at mixed growth stages.
	var land := island.map.land_cells.size()
	var count := rng.randi_range(roundi(land * Tuning.INITIAL_WEEDS_MIN_FRAC), roundi(land * Tuning.INITIAL_WEEDS_MAX_FRAC))
	for i in count:
		var type_id := Content.pick_weed_type(rng)  # by the spawn weights in content/weeds/weeds.json
		if type_id == "" or cells.is_empty():
			break
		# Keep fresh islands free of accidental discoveries: skip cells that put this
		# weed next to its combination partner.
		var idx := -1
		for j in cells.size():
			if not island.would_trigger_combo(type_id, cells[j]):
				idx = j
				break
		if idx == -1:
			continue
		var c: Vector2i = cells[idx]
		cells.remove_at(idx)
		var stage := _weighted_index(rng, Tuning.INITIAL_STAGE_WEIGHTS)
		island.add_weed(type_id, c, stage, rng.randf() * Tuning.WEED_STAGE_SECONDS[mini(stage, 1)].x, rng.randf() < 0.5)

	# A few critters.
	var creature_pool := island.starter_species(SpeciesData.Kind.CREATURE)
	for i in Tuning.INITIAL_CREATURES:
		if creature_pool.is_empty():
			break
		var sp := pick_weighted(rng, creature_pool)
		var walk := island.map.walkable_cells()
		if walk.is_empty():
			break
		island.add_entity(sp, walk[rng.randi_range(0, walk.size() - 1)])


static func pick_weighted(rng: RandomNumberGenerator, items: Array) -> SpeciesData:
	var total := 0.0
	for s in items:
		total += s.spawn_weight
	var r := rng.randf() * total
	for s in items:
		r -= s.spawn_weight
		if r <= 0.0:
			return s
	return items.back()


static func _weighted_index(rng: RandomNumberGenerator, weights: Array[float]) -> int:
	var total := 0.0
	for w in weights:
		total += w
	var r := rng.randf() * total
	for i in weights.size():
		r -= weights[i]
		if r <= 0.0:
			return i
	return weights.size() - 1


static func _shuffle(rng: RandomNumberGenerator, arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


