class_name IslandShape
extends RefCounted
## Generates the island's land mask: a GRID x GRID byte array, 1 = land, 0 = open sky.
## The same seed always gives the same shape, so a save only needs its seed (the mask is
## also stored in the save, so later tuning changes cannot reshape an existing island).
##
## Recipe: an ellipse of the wanted area, its coastline pushed in and out by noise, smoothed
## with a few cellular-automata passes, then only the largest connected land region is kept
## (and enclosed holes are filled) so there are no floating fragments. IslandPlots then makes sure
## the home plot and the dock fit (adjusting the mask deterministically if they do not).

const G := Tuning.GRID


static func idx(c: Vector2i) -> int:
	return c.y * G + c.x


static func in_grid(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < G and c.y < G


static func at(mask: PackedByteArray, c: Vector2i) -> bool:
	return in_grid(c) and mask[idx(c)] == 1


static func count(mask: PackedByteArray) -> int:
	var n := 0
	for v in mask:
		n += v
	return n


## A good island for `seed_value`: a random shape that has both plots (adjusted deterministically
## if the raw shape lacks them), a land count in range and that fits the window. Tries seeded shapes
## in turn; if every one fails it returns the plain block IslandPlots.fallback_mask(), which satisfies
## every rule by construction. The same seed always gives the same island.
static func generate(seed_value: int) -> PackedByteArray:
	for attempt in 60:
		var raw := _attempt(seed_value * 7919 + attempt, attempt)
		var fixed := IslandPlots.ensure(raw)
		if fixed.is_empty():
			continue
		var mask: PackedByteArray = fixed["mask"]
		if is_good_shape(mask) and fits_window(mask, seed_value):
			return mask
	return IslandPlots.fallback_mask()


## A mask for a loaded save or any other source: the same mask if it already has both plots, the
## mask adjusted to have them, or (if it cannot be repaired) a fresh island from the seed.
static func with_plots(mask: PackedByteArray, seed_value: int) -> PackedByteArray:
	var fixed := IslandPlots.ensure(mask)
	if fixed.is_empty():
		return generate(seed_value)
	return fixed["mask"]


## True if the island, drawn 1:1 with its headroom, rock and fishing gear, fits the base window.
static func fits_window(mask: PackedByteArray, seed_value: int) -> bool:
	var m := IslandMap.new()
	m.setup(mask, seed_value)
	return m.bounds.size.x <= Tuning.WINDOW_SIZE.x - 2.0 * Tuning.WINDOW_MARGIN \
		and m.bounds.size.y <= Tuning.TIP_MAX_Y - Tuning.WINDOW_MARGIN


static func is_good_shape(mask: PackedByteArray) -> bool:
	var n := count(mask)
	if n < Tuning.LAND_MIN or n > Tuning.LAND_MAX:
		return false
	return not IslandPlots.find_both(mask).is_empty()


static func _attempt(seed_value: int, attempt: int) -> PackedByteArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var target := rng.randi_range(Tuning.LAND_MIN, Tuning.LAND_MAX)
	# Later attempts aim for the middle of the range, where success is likelier.
	if attempt > 20:
		target = (Tuning.LAND_MIN + Tuning.LAND_MAX) / 2
	# Lower aspect = longer and thinner. Down to 0.5, so islands can be much wider than they are long.
	var aspect := rng.randf_range(0.5, 1.0)
	var rx := sqrt(target / PI / aspect)
	var ry := rx * aspect
	var theta := rng.randf() * PI
	if aspect < 0.85:
		# A long island lies along the screen's horizontal (the x - y diagonal), so it is wider than tall.
		theta = -PI * 0.25 + (theta / PI - 0.5) * 0.7
	var centre := Vector2(G - 1, G - 1) * 0.5 + Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6))
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = Tuning.SHAPE_NOISE_FREQ
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH

	var mask := PackedByteArray()
	mask.resize(G * G)
	var ct := cos(theta)
	var st := sin(theta)
	for y in G:
		for x in G:
			var d := Vector2(x, y) - centre
			var u := (d.x * ct + d.y * st) / rx
			var v := (-d.x * st + d.y * ct) / ry
			var r := sqrt(u * u + v * v)
			var n := noise.get_noise_2d(x * 3.0, y * 3.0)  # -1..1
			mask[y * G + x] = 1 if r + n * Tuning.SHAPE_NOISE_AMOUNT * 2.0 < 1.0 else 0
	for i in Tuning.SHAPE_SMOOTH_PASSES:
		mask = _smooth(mask)
	mask = tidy(mask)
	mask = largest_region(mask)
	mask = fill_holes(mask)
	mask = largest_region(tidy(mask))
	return mask


## Removes fragile one-cell features that look bad next to diagonal edges: land cells hanging off
## by a single neighbour (spikes) are cut off, and sky cells squeezed between land on three sides,
## or on two opposite sides (one-cell gaps and channels), are filled. Repeats until stable.
static func tidy(mask: PackedByteArray) -> PackedByteArray:
	var out := mask.duplicate()
	for pass_i in 4:
		var changed := false
		var src := out.duplicate()
		for y in G:
			for x in G:
				var c := Vector2i(x, y)
				var e := at(src, c + Vector2i(1, 0))
				var w := at(src, c + Vector2i(-1, 0))
				var s := at(src, c + Vector2i(0, 1))
				var n := at(src, c + Vector2i(0, -1))
				var lands := int(e) + int(w) + int(s) + int(n)
				if src[idx(c)] == 1:
					if lands <= 1:
						out[idx(c)] = 0
						changed = true
				elif lands >= 3 or (e and w) or (s and n):
					out[idx(c)] = 1
					changed = true
		if not changed:
			break
	return out


## Cells with at least 5 land neighbours (of 8) become land, with 3 or fewer become sky.
static func _smooth(mask: PackedByteArray) -> PackedByteArray:
	var out := mask.duplicate()
	for y in G:
		for x in G:
			var n := 0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if (dx != 0 or dy != 0) and at(mask, Vector2i(x + dx, y + dy)):
						n += 1
			if n >= 5:
				out[y * G + x] = 1
			elif n <= 3:
				out[y * G + x] = 0
	return out


## Keeps only the biggest 4-connected land region.
static func largest_region(mask: PackedByteArray) -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(G * G)
	var best: Array[int] = []
	for start in G * G:
		if mask[start] != 1 or seen[start] == 1:
			continue
		var region: Array[int] = []
		var stack: Array[int] = [start]
		seen[start] = 1
		while not stack.is_empty():
			var i: int = stack.pop_back()
			region.append(i)
			var c := Vector2i(i % G, i / G)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + d
				if in_grid(n) and mask[idx(n)] == 1 and seen[idx(n)] == 0:
					seen[idx(n)] = 1
					stack.append(idx(n))
		if region.size() > best.size():
			best = region
	var out := PackedByteArray()
	out.resize(G * G)
	for i in best:
		out[i] = 1
	return out


## Sky cells that are not connected to the grid border (lakes of nothing) become land.
static func fill_holes(mask: PackedByteArray) -> PackedByteArray:
	var outside := PackedByteArray()
	outside.resize(G * G)
	var stack: Array[int] = []
	for i in G:
		for c in [Vector2i(i, 0), Vector2i(i, G - 1), Vector2i(0, i), Vector2i(G - 1, i)]:
			if mask[idx(c)] == 0 and outside[idx(c)] == 0:
				outside[idx(c)] = 1
				stack.append(idx(c))
	while not stack.is_empty():
		var i: int = stack.pop_back()
		var c := Vector2i(i % G, i / G)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if in_grid(n) and mask[idx(n)] == 0 and outside[idx(n)] == 0:
				outside[idx(n)] = 1
				stack.append(idx(n))
	var out := mask.duplicate()
	for i in G * G:
		if mask[i] == 0 and outside[i] == 0:
			out[i] = 1
	return out


static func centroid(mask: PackedByteArray) -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for i in G * G:
		if mask[i] == 1:
			sum += Vector2(i % G, i / G)
			n += 1
	return sum / maxf(n, 1)


static func encode(mask: PackedByteArray) -> String:
	var s := ""
	for v in mask:
		s += "1" if v == 1 else "0"
	return s


## Returns an empty array if the text is not a valid mask.
static func decode(text: String) -> PackedByteArray:
	var mask := PackedByteArray()
	if text.length() != G * G:
		return mask
	mask.resize(G * G)
	for i in G * G:
		mask[i] = 1 if text[i] == "1" else 0
	return mask
