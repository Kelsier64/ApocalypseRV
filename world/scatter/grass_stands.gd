extends RefCounted
class_name GrassStands
## Where grass taller than a person stands. Coherent stands with clear edges,
## crossed by trodden lanes and pocked with gaps, read from world-space noise, so
## neighbouring tiles agree without sharing plans. Nothing here claims ground, a
## collider or a ledger entry: no other planner can tell the grass is there.
enum Cover {NONE, LANE, STANDING}
## One tuft per lattice cell, in metres.
const STEP := 0.75
## Soil and biome are sampled this many cells apart and interpolated.
const BLOCK := 8
const HEIGHT := Vector2(1.9, 2.4)
const ROAD_CLEARANCE := 4.5
const SITE_CLEARANCE := 8.0
const NORMAL_MIN := 0.8
## Stand noise a biome of weight 1 needs. Lighter weights need more.
const THRESHOLD := 0.22
const LANE := 0.075
const GAP := 0.56
## Share of lane cells that still show trodden stems.
const TRODDEN := 0.5
var _stands := FastNoiseLite.new()
var _lanes := FastNoiseLite.new()
var _gaps := FastNoiseLite.new()

## One tile's grass. `cover` and `grid` answer queries; `batches` feed MultiMeshes.
class Plan:
	var side := 0
	var step := STEP
	var origin := Vector2.ZERO
	var cover := PackedByteArray()
	var batches: Array[Batch] = []
	## Cell -> batch * SLOT + instance, or -1.
	var slots := PackedInt32Array()

	func cell(x: float, z: float) -> int:
		var column := floori((x - origin.x) / step)
		var row := floori((z - origin.y) / step)
		return row * side + column if column >= 0 and row >= 0 and column < side and row < side else -1

class Batch:
	var origin := Vector3.ZERO
	var bounds := AABB()
	## MultiMesh TRANSFORM_3D rows.
	var buffer := PackedFloat32Array()
	var count := 0

const SLOT := 65536
const BATCHES := 8

func _init(regions: RegionPlanner) -> void:
	var domains := ["grass_stands", "grass_lanes", "grass_gaps"]
	var scales := [0.0105, 0.021, 0.17]
	var noises := [_stands, _lanes, _gaps]
	for i in noises.size():
		noises[i].seed = regions.rng(Vector2i.ZERO, domains[i]).randi()
		noises[i].noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noises[i].frequency = scales[i]
		noises[i].fractal_octaves = 2 if i == 0 else 1

## The seeded pattern alone, before roads, water, sites and slopes are taken out.
func pattern(p: Vector2, weight: float) -> Cover:
	if weight <= 0.05 or _stands.get_noise_2dv(p) < 1.0 - (1.0 - THRESHOLD) * sqrt(minf(weight, 1.0)): return Cover.NONE
	if absf(_lanes.get_noise_2dv(p)) < LANE: return Cover.LANE
	return Cover.LANE if _gaps.get_noise_2dv(p) > GAP else Cover.STANDING

## How well a biome and its soil suit tall grass here, 0 to 1. Never in the opening region.
static func suitability(field: WorldField, p: Vector2) -> float:
	var half := field.profile.region_size * 0.5
	if maxf(absf(p.x), absf(p.y)) < half: return 0.0
	var biome := field.biomes.at(p)
	var weight := biome.amount(&"tall_grass_stands")
	if weight <= 0.0: return 0.0
	var soil := field.soil_at(p, biome).soil
	return weight * (1.0 - smoothstep(0.12, 0.55, soil[EnvironmentField.Soil.SAND] + soil[EnvironmentField.Soil.GRAVEL] + soil[EnvironmentField.Soil.ASH]))

## Runs on a streaming worker. Null when the tile holds no tall grass.
func plan(field: WorldField, key: Vector2i, grid: TerrainGrid) -> Plan:
	var bounds := field.tiles.rect(key, field.profile)
	var side := roundi(bounds.size.x / STEP / BLOCK) * BLOCK
	var step := bounds.size.x / side
	var blocks := side / BLOCK
	var weights := {}
	var result: Plan
	var sites := field.locations.touching(key)
	var stands := _relay_stands(field, bounds)
	var rng := field.regions.rng(key, "tall_grass")
	var rows: Array[PackedFloat32Array] = []
	var lows := PackedVector3Array()
	var highs := PackedVector3Array()
	for block_row in blocks:
		for block_column in blocks:
			var corner := bounds.position + Vector2(block_column, block_row) * BLOCK * step
			var reach := BLOCK * step
			# The noise cannot climb this far within one block.
			var block := Rect2(corner, Vector2.ONE * reach)
			var near := stands.filter(func(stand: Vector3) -> bool:
				var at := Vector2(stand.x, stand.y)
				return at.distance_to(at.clamp(block.position, block.end)) < stand.z * RelayGrounds.COVER_EDGE)
			if near.is_empty() and _stands.get_noise_2dv(corner + Vector2.ONE * reach * 0.5) < THRESHOLD - 0.3: continue
			var suited := PackedFloat32Array()
			for j in 2:
				for i in 2:
					var at := Vector2i(block_column + i, block_row + j)
					if not weights.has(at): weights[at] = suitability(field, bounds.position + Vector2(at) * reach)
					suited.append(weights[at])
			if near.is_empty() and maxf(maxf(suited[0], suited[1]), maxf(suited[2], suited[3])) <= 0.05: continue
			for j in BLOCK:
				for i in BLOCK:
					var column := block_column * BLOCK + i
					var row := block_row * BLOCK + j
					var u := (i + 0.5) / BLOCK
					var v := (j + 0.5) / BLOCK
					var p := bounds.position + Vector2(column + 0.5, row + 0.5) * step
					var kind := pattern(p, lerpf(lerpf(suited[0], suited[1], u), lerpf(suited[2], suited[3], u), v))
					var planted := not near.is_empty() and _planted(near, grid, p)
					if planted: kind = Cover.STANDING
					elif kind == Cover.NONE or not _allowed(field, sites, grid, p): continue
					var roll := rng.randf()
					var offset := Vector2(rng.randf_range(-0.26, 0.26), rng.randf_range(-0.26, 0.26)) * step
					var height := rng.randf_range(HEIGHT.x, HEIGHT.y)
					var yaw := rng.randf_range(-PI, PI)
					if result == null:
						result = Plan.new()
						result.side = side
						result.step = step
						result.origin = bounds.position
						result.cover.resize(side * side)
						result.slots.resize(side * side)
						result.slots.fill(-1)
						for index in BATCHES * BATCHES:
							var batch := Batch.new()
							batch.origin = Vector3(bounds.position.x + (index % BATCHES + 0.5) * bounds.size.x / BATCHES, 0, bounds.position.y + (index / BATCHES + 0.5) * bounds.size.x / BATCHES)
							result.batches.append(batch)
							rows.append(PackedFloat32Array())
							lows.append(Vector3.INF)
							highs.append(-Vector3.INF)
					var cell := row * side + column
					result.cover[cell] = kind
					if kind == Cover.LANE and roll >= TRODDEN: continue
					if not grid.probe(p.x + offset.x, p.y + offset.y): continue
					var slot := (row * BATCHES / side) * BATCHES + column * BATCHES / side
					var batch := result.batches[slot]
					var point := Vector3(p.x + offset.x, grid.height, p.y + offset.y) - batch.origin
					var basis := flattened(yaw, height, grid.normal) if kind == Cover.LANE else upright(yaw, height)
					rows[slot].append_array(PackedFloat32Array([basis.x.x, basis.y.x, basis.z.x, point.x, basis.x.y, basis.y.y, basis.z.y, point.y, basis.x.z, basis.y.z, basis.z.z, point.z]))
					result.slots[cell] = slot * SLOT + batch.count
					batch.count += 1
					lows[slot] = lows[slot].min(point)
					highs[slot] = highs[slot].max(point)
	if result == null: return null
	for slot in result.batches.size():
		if result.batches[slot].count == 0: continue
		var batch := result.batches[slot]
		batch.buffer = rows[slot]
		batch.bounds = AABB(lows[slot], highs[slot] - lows[slot]).grow(HEIGHT.y)
	return result

## The stands beside the way to a dead relay, wherever the soil carries grass at all.
static func _relay_stands(field: WorldField, bounds: Rect2) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var grounds := field.grounds_near(bounds.get_center())
	if grounds == null:
		var region := field.regions.plan(field.regions.at(bounds.get_center()))
		if not region.relay or not bounds.grow(RelayGrounds.REACH).has_point(region.station): return result
		grounds = field.grounds(field.locations.relay(region))
	for stand in grounds.cover:
		var at := grounds.world(Vector2(stand.x, stand.y))
		if ScatterScenery.bare_soil(field, at): continue
		result.append(Vector3(at.x, at.y, stand.z))
	return result

func _planted(stands: Array, grid: TerrainGrid, p: Vector2) -> bool:
	for stand: Vector3 in stands:
		var edge := stand.z * (1.0 + (RelayGrounds.COVER_EDGE - 1.0) * _gaps.get_noise_2dv(p * 0.6))
		if p.distance_to(Vector2(stand.x, stand.y)) > edge: continue
		return grid.probe(p.x, p.y) and not grid.wet and not grid.barred() and grid.edge >= ROAD_CLEARANCE and grid.normal.y >= NORMAL_MIN
	return false

static func _allowed(field: WorldField, sites: Array[SitePlan], grid: TerrainGrid, p: Vector2) -> bool:
	if not grid.probe(p.x, p.y) or grid.wet or grid.reserved or grid.occupied or grid.overgrown: return false
	if grid.edge < ROAD_CLEARANCE or grid.normal.y < NORMAL_MIN: return false
	for site in sites:
		if site.distance_to(p) < SITE_CLEARANCE: return false
	return true

static func upright(yaw: float, height: float) -> Basis:
	return Basis(Vector3.UP, yaw).scaled_local(Vector3(1, height, 1))

## Stems pushed over along `yaw`, matted flat against the slope.
static func flattened(yaw: float, height: float, normal: Vector3) -> Basis:
	var along := Vector3(cos(yaw), 0, sin(yaw)).slide(normal).normalized()
	return Basis(along.cross(normal), (along + normal * 0.07) * height * 0.9, normal * 0.25)
