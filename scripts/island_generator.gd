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
	var weed_pool := island.starter_species(SpeciesData.Kind.WEED)
	var land := island.map.land_cells.size()
	var count := rng.randi_range(roundi(land * Tuning.INITIAL_WEEDS_MIN_FRAC), roundi(land * Tuning.INITIAL_WEEDS_MAX_FRAC))
	for i in count:
		if weed_pool.is_empty() or cells.is_empty():
			break
		var sp := pick_weighted(rng, weed_pool)
		# Keep fresh islands free of accidental discoveries: skip cells that put this
		# weed next to its combination partner.
		var idx := -1
		for j in cells.size():
			if not island.would_trigger_combo(sp, cells[j]):
				idx = j
				break
		if idx == -1:
			continue
		var c: Vector2i = cells[idx]
		cells.remove_at(idx)
		var stage := _weighted_index(rng, Tuning.INITIAL_STAGE_WEIGHTS)
		island.add_entity(sp, c, {
			"growth": float(stage) + rng.randf() * 0.95,
			"water": rng.randf_range(0.4, 0.6),
			"nutrients": rng.randf_range(0.6, 1.0),
		})

	_scatter_decor(rng, island, cells)
	_place_lanterns(rng, island)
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


## Pops cells until one can take an obstacle: not in the plots' clear ring, and not where
## it would cut the walkable island in two. NO_CELL if none is left.
static func _next_obstacle_cell(island: Terrarium, cells: Array[Vector2i]) -> Vector2i:
	while not cells.is_empty():
		var c: Vector2i = cells.pop_back()
		if island.map.can_block(c):
			return c
	return IslandMap.NO_CELL


## Fresh rocks and flower patches for an island whose weeds are already placed
## (used when an old save is migrated onto a new island shape).
static func scatter_decor(seed_value: int, island: Terrarium) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 101
	var cells := island.free_weed_cells()
	_shuffle(rng, cells)
	_scatter_decor(rng, island, cells)


## Rocks and flower patches take up a cell (and block walking).
static func _scatter_decor(rng: RandomNumberGenerator, island: Terrarium, cells: Array[Vector2i]) -> void:
	var land := island.map.land_cells.size()
	for kind in ["rock", "flower"]:
		var n := roundi(land * (Tuning.INITIAL_ROCKS_FRAC if kind == "rock" else Tuning.INITIAL_FLOWER_FRAC))
		for i in n:
			var c := _next_obstacle_cell(island, cells)
			if c == IslandMap.NO_CELL:
				break
			island.add_decor(kind, c, rng.randi_range(0, 99))


## Lamp posts: first along the walkway ring around the home and dock, then anywhere valid, spread out.
## Everything goes through IslandMap.can_place, so a lantern never lands on a tag, plot or other object.
static func _place_lanterns(rng: RandomNumberGenerator, island: Terrarium) -> void:
	var land := island.map.land_cells.size()
	var want := clampi(roundi(float(land) / Tuning.LANTERN_PER_CELLS), Tuning.LANTERN_MIN, Tuning.LANTERN_MAX)
	var ring := island.map.ring_cells()
	_shuffle(rng, ring)
	var rest: Array[Vector2i] = island.map.land_cells.duplicate()
	_shuffle(rng, rest)
	for pool in [ring, rest]:
		for c in pool:
			if island.lanterns.size() >= want:
				return
			var far := true
			for l in island.lanterns:
				var d: Vector2i = (l.cell - c).abs()
				if maxi(d.x, d.y) < Tuning.LANTERN_GAP:
					far = false
					break
			if far:
				island.add_lantern(c)
