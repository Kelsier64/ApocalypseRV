extends RefCounted
class_name BiomeMap
## Biome patches on a warped, jittered square grid in world XZ. Each patch rolls
## once which biome replaces each landform's native. A patch reads only the
## choices of lower-parity neighbours, so resolution is bounded and independent
## of query order. Weights near a boundary are a pure function of position, so
## both sides, the near terrain and the atlas sample the same blend.
const CELL := 900.0
## Half width of the blend band at a patch boundary.
const BLEND := 50.0
const WARP := 140.0
const JITTER := 0.3
## Weight factor for a candidate already chosen by a lower-parity neighbour.
const REPEAT_PENALTY := 0.45
## Patches with a site this close to the origin keep their native biomes.
const OPENING_CLEAR := 1200.0
## Alternatives fade out over this distance inside the opening region's edge.
const OPENING_FADE := 60.0
const CACHE_LIMIT := 512

var regions: RegionPlanner
var _warp := FastNoiseLite.new()
var _sites: Dictionary[Vector2i, Vector2] = {}
var _choices: Dictionary[Vector2i, PackedByteArray] = {}

class BiomeBlend:
	## Catalog indices in landform order, then patch order. Repeats are allowed.
	var ids := PackedInt32Array()
	var weights := PackedFloat32Array()

	## Fixed samples for weather overrides and fixtures.
	static func single(id: int) -> BiomeBlend:
		var blend := BiomeBlend.new()
		blend.add(id, 1.0)
		return blend

	func dust_color() -> Color:
		var list := BiomeCatalog.biomes()
		var color := Color(0, 0, 0, 0)
		for i in ids.size(): color += list[ids[i]].dust_color * weights[i]
		return color

	func add(id: int, weight: float) -> void:
		if weight <= 0.0: return
		if not ids.is_empty() and ids[ids.size() - 1] == id:
			weights[weights.size() - 1] += weight
			return
		ids.append(id)
		weights.append(weight)

	func total(id: int) -> float:
		var sum := 0.0
		for i in ids.size():
			if ids[i] == id: sum += weights[i]
		return sum

	## Weighted Biome property, such as &"understory" or &"moisture".
	func amount(property: StringName) -> float:
		var list := BiomeCatalog.biomes()
		var sum := 0.0
		for i in ids.size(): sum += float(list[ids[i]].get(property)) * weights[i]
		return sum

	func scatter(layer: StringName) -> float:
		var list := BiomeCatalog.biomes()
		var sum := 0.0
		for i in ids.size(): sum += list[ids[i]].scatter_weight(layer) * weights[i]
		return sum

	## Same walk as RegionPlanner.Blend.pick, so natives keep their old rolls.
	func pick(roll: float) -> int:
		for i in ids.size() - 1:
			roll -= weights[i]
			if roll < 0.0: return ids[i]
		return ids[ids.size() - 1]

	func dominant() -> int:
		var best := -1
		var weight := -1.0
		var seen := {}
		for id in ids:
			if seen.has(id): continue
			seen[id] = true
			var share := total(id)
			if share > weight:
				weight = share
				best = id
		return best

func _init(planner: RegionPlanner) -> void:
	regions = planner
	BiomeCatalog.biomes()
	_warp.seed = planner.rng(Vector2i.ZERO, "biome_warp").randi()
	_warp.frequency = 0.0011
	_warp.fractal_octaves = 2

func site(cell: Vector2i) -> Vector2:
	if _sites.has(cell): return _sites[cell]
	var random := regions.rng(cell, "biome_site")
	var point := (Vector2(cell) + Vector2(0.5, 0.5) + Vector2(random.randf_range(-JITTER, JITTER), random.randf_range(-JITTER, JITTER))) * CELL
	if _sites.size() >= CACHE_LIMIT: _sites.erase(_sites.keys()[0])
	_sites[cell] = point
	return point

## Four classes; no two cells of one class touch, even diagonally.
static func parity(cell: Vector2i) -> int:
	return posmod(cell.x, 2) + 2 * posmod(cell.y, 2)

## The biome index replacing each landform's native in this patch.
func choices(cell: Vector2i) -> PackedByteArray:
	if _choices.has(cell): return _choices[cell]
	var landforms := TerrainLandforms.KINDS.size()
	var result := PackedByteArray()
	result.resize(landforms)
	var lower: Array[PackedByteArray] = []
	var level := parity(cell)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var other := cell + Vector2i(dx, dy)
			if other != cell and parity(other) < level: lower.append(choices(other))
	var centre := site(cell)
	var open := centre.length() > OPENING_CLEAR
	var cover_roll := regions.rng(cell, "biome_patch").randf()
	var forest_roll := regions.rng(cell, "woodland").randf()
	var humidity := smoothstep(-0.45, 0.45, regions.moisture(centre))
	for kind in landforms:
		var id := _choose(kind, lower, open, false, cover_roll, humidity)
		if id == kind: id = _choose(kind, lower, open, true, forest_roll, humidity)
		result[kind] = id
	if _choices.size() >= CACHE_LIMIT: _choices.erase(_choices.keys()[0])
	_choices[cell] = result
	return result

## A forest still counts as native ground in the first draw. This preserves
## the sand pattern, including the neighbour penalty, as forests are added.
static func _choose(kind: int, lower: Array[PackedByteArray], open: bool, woodland: bool, roll: float, humidity: float) -> int:
	var list := BiomeCatalog.biomes()
	var weights := PackedFloat32Array([1.0])
	var ids := PackedInt32Array([kind])
	for id in BiomeCatalog.alternatives(kind):
		var entry := list[id]
		if entry.woodland != woodland or (not open and not entry.opening): continue
		ids.append(id)
		weights.append(entry.landforms[kind] * lerpf(entry.climate_weight.x, entry.climate_weight.y, humidity))
	if ids.size() == 1: return kind
	var total := 0.0
	for i in ids.size():
		for neighbour in lower:
			var other := neighbour[kind]
			if not woodland and list[other].woodland: other = kind
			if other == ids[i]:
				weights[i] *= REPEAT_PENALTY
				break
		total += weights[i]
	var target := roll * total
	for i in ids.size():
		target -= weights[i]
		if target < 0.0: return ids[i]
	return ids[-1]

func warped(p: Vector2) -> Vector2:
	return p + Vector2(_warp.get_noise_2dv(p), _warp.get_noise_2d(-p.y, p.x)) * WARP

## Patches within the blend band of p and their normalised weights.
func patches(p: Vector2) -> Dictionary:
	var q := warped(p)
	var base := Vector2i(floori(q.x / CELL), floori(q.y / CELL))
	var cells: Array[Vector2i] = []
	var distances := PackedFloat32Array()
	var nearest := INF
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var cell := base + Vector2i(dx, dy)
			var distance := q.distance_to(site(cell))
			cells.append(cell)
			distances.append(distance)
			nearest = minf(nearest, distance)
	var keys: Array[Vector2i] = []
	var weights := PackedFloat32Array()
	var sum := 0.0
	for i in cells.size():
		var weight := 1.0 - smoothstep(0.0, 2.0 * BLEND, distances[i] - nearest)
		if weight <= 0.0: continue
		keys.append(cells[i])
		weights.append(weight)
		sum += weight
	for i in weights.size(): weights[i] /= sum
	return {"cells": keys, "weights": weights}

## 1 outside the opening region, fading to 0 just inside its edge.
func _opening_factor(p: Vector2) -> float:
	var half := regions.profile.region_size * 0.5
	var inside := half - maxf(absf(p.x), absf(p.y))
	return 1.0 - smoothstep(-OPENING_FADE * 0.5, OPENING_FADE * 0.5, inside)

func at(p: Vector2, mix: RegionPlanner.Blend = null) -> BiomeBlend:
	if mix == null: mix = regions.blend(p)
	var found := patches(p)
	var cells: Array[Vector2i] = found.cells
	var shares: PackedFloat32Array = found.weights
	var list := BiomeCatalog.biomes()
	var result := BiomeBlend.new()
	var opening := -1.0
	for slot in 4:
		var weight: float = mix.weights[slot]
		if weight <= 0.0: continue
		var kind: int = mix.kinds[slot]
		for i in cells.size():
			var id: int = choices(cells[i])[kind]
			var share := weight * shares[i]
			if id != kind and not list[id].opening:
				if opening < 0.0: opening = _opening_factor(p)
				result.add(kind, share * (1.0 - opening))
				share *= opening
			result.add(id, share)
	return result
