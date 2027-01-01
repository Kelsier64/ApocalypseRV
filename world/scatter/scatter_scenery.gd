extends RefCounted
class_name ScatterScenery
## Turns ScatterCatalog layers into deterministic placements for one tile, then
## into batched visuals and one compound collider. Every layer owns an RNG stream,
## so adding, removing or retuning a layer never moves another layer's props.
const MASK_CELL := 8.0
const SEAM := 4.0
## How far away debris on the road is still drawn.
const ROAD_RANGE := 70.0
## Collider width in metres from which an anchor layer's instance holds a winch.
const ANCHOR_SIZE := 1.2

## Open tiles use only ground layers. Fit a whole number of jitter cells to
## each tile on both axes so every candidate has exactly one owner.
static func plan_tile(field: WorldField, key: Vector2i, grid: TerrainGrid, brush: Array[Transform3D], claims: Array = []) -> Dictionary:
	var bounds := field.tiles.rect(key, field.profile)
	var mask := {}
	for claim: Vector3 in claims: _claim(mask, claim.x, claim.y, claim.z)
	for tree in field.trees(key, grid): _claim(mask, tree.point.x, tree.point.z, 0.8)
	_plan_brush(field, key, bounds, grid, mask, brush)
	var result := {}
	for layer in ScatterCatalog.layers():
		var placements: Array[Dictionary] = []
		result[layer.id] = placements
		if layer.pattern != ScatterLayer.Pattern.GRID:
			_along_roads(field, layer, grid, bounds, placements)
			continue
		var rng := field.regions.rng(key, "scatter_" + String(layer.id))
		var count := ceili(bounds.size.x / layer.spacing)
		var step := bounds.size.x / count
		for row in count:
			for column in count:
				var p := bounds.position + Vector2(column + rng.randf_range(0.08, 0.92), row + rng.randf_range(0.08, 0.92)) * step
				_consider(field, layer, rng, mask, grid, p.x, p.y, placements, bounds)
	_root_drifts(field, key, grid, result[&"sand_mound"])
	for site in field.locations.touching(key):
		if site.definition.exterior == PoiDefinition.Exterior.RELAY:
			_overgrow(field, key, field.grounds(site), grid, mask, brush, result)
	return result

## Rows beside or on every road through the tile. Each candidate owns its stream by
## road and row, so neighbouring tiles agree on it and only one of them keeps it.
static func _along_roads(field: WorldField, layer: ScatterLayer, grid: TerrainGrid, bounds: Rect2, placements: Array[Dictionary]) -> void:
	var seen := {}
	for road in field.locations.roads_in(bounds):
		if not road.kind in layer.tiers or seen.has(road.id): continue
		seen[road.id] = true
		var half: float = OpenRoad.WIDTH[road.kind] * 0.5
		var reach := half * layer.across.y if layer.pattern == ScatterLayer.Pattern.CARRIAGEWAY else half + layer.road_max
		for i in range(1, road.points.size()):
			if not Rect2(road.points[i-1], Vector2.ZERO).expand(road.points[i]).grow(reach).intersects(bounds): continue
			for row in range(ceili(road.along[i-1] / layer.spacing), ceili(road.along[i] / layer.spacing)):
				var decay := RoadWear.decay(field.world_seed, road, row * layer.spacing)
				var chance := layer.density * field.profile.decoration_density * lerpf(layer.decay_gain.x, layer.decay_gain.y, decay)
				for pick in 2 * layer.per_row:
					var rng := RandomNumberGenerator.new()
					rng.seed = hash([field.world_seed, String(layer.id), road.id, row, pick])
					var roll := rng.randf()
					if roll >= chance: continue
					var side := (-1.0 if pick % 2 else 1.0) * (half * rng.randf_range(layer.across.x, layer.across.y)
						if layer.pattern == ScatterLayer.Pattern.CARRIAGEWAY else half + lerpf(layer.road_max, layer.road_min, sqrt(rng.randf())))
					var pose := road.pose_at(minf((row + rng.randf()) * layer.spacing, road.along[-1]))
					var at := pose * Vector3(side, 0, 0)
					var p := Vector2(at.x, at.z)
					if bounds.has_point(p): _consider_roadside(field, layer, rng, roll / chance, grid, road, p, placements)

static func _consider_roadside(field: WorldField, layer: ScatterLayer, rng: RandomNumberGenerator, roll: float, grid: TerrainGrid, road: OpenRoad, p: Vector2, placements: Array[Dictionary]) -> void:
	if p.length() < layer.start: return
	var biome := field.biomes.at(p)
	var chance := 1.0 if layer.everywhere else biome.scatter(layer.id)
	if layer.cluster > 0.0:
		var noise := field.clusters.get_noise_2dv(p * 3.0 + layer.cluster_offset)
		chance *= lerpf(1.0, clampf((noise + 0.30) * 1.8, 0.0, 1.0), layer.cluster)
	if layer.id in [&"crown_grass", &"crack_weeds", &"verge_weeds"]:
		var soil := field.soil_at(p, biome).soil
		chance *= 1.0 - smoothstep(0.2, 0.75, soil[EnvironmentField.Soil.SAND] + soil[EnvironmentField.Soil.ASH])
	if roll >= chance: return
	var near := field.locations.nearest(p)
	# Other roads, decks above the ground and the faded end of a trail stay clear.
	if near.get("id", "") != road.id or near.other_distance < 9.0 or near.crossing != OpenRoad.Crossing.NONE or near.trace < 0.6: return
	if not grid.probe(p.x, p.y) or grid.wet or grid.occupied or grid.overgrown or grid.normal.y < layer.normal_min: return
	placements.append({"pose": _pose(layer, rng, Vector3(p.x, grid.height, p.y), grid.normal, rng.randf_range(layer.scale_min, layer.scale_max)),
		"variant": rng.randi_range(0, layer.variants.size() - 1)})

## Undergrowth crowding a relay station, whatever its biome grows elsewhere.
## World-aligned cells own their streams, so tiles agree without overlapping.
static func _overgrow(field: WorldField, key: Vector2i, grounds: RelayGrounds, grid: TerrainGrid,
		mask: Dictionary, brush: Array[Transform3D], result: Dictionary) -> void:
	const STEP := 2.4
	const REACH := 34.0
	var bounds := field.tiles.rect(key, field.profile)
	var abandoned := field.relay_abandoned(grounds.site.id)
	var lot := grounds.site.bounds
	var area := Rect2(lot.position.x, lot.position.z, lot.size.x, lot.size.z).grow(REACH * 0.5).intersection(bounds)
	if not area.has_area(): return
	for row in range(floori(area.position.y / STEP), ceili(area.end.y / STEP)):
		for col in range(floori(area.position.x / STEP), ceili(area.end.x / STEP)):
			var rng := field.regions.rng(Vector2i(col, row), "overgrowth")
			var p := Vector2(col + rng.randf(), row + rng.randf()) * STEP
			if not bounds.has_point(p): continue
			var at := grounds.local(p)
			if grounds.turnaround(p) < 1.6: continue
			var wall := grounds.wall(at)
			var paving := grounds.paving(at)
			var roll := rng.randf()
			var kind := rng.randf()
			if wall < 0.5 or not grid.probe(p.x, p.y) or grid.wet: continue
			var bare := bare_soil(field, p)
			if paving < 0.4:
				# Joints of the old paving. A dead station's court is half lost.
				var share := 0.30 if abandoned else 0.05
				share *= lerpf(0.5, 1.6, smoothstep(-9.0, 0.0, paving))
				if roll < share:
					var id: StringName = &"dry_tuft" if bare else &"tall_grass" if abandoned and kind < 0.45 else &"verge_weeds"
					_put(rng, grid, p, id, result)
				continue
			# Sand buries a station instead, with little but dry stems on it.
			if not grid.overgrown or roll >= (0.22 if bare else 0.85) * grounds.thicket(at): continue
			_grow(rng, grid, p, kind, bare, mask, brush, result)
	if abandoned:
		_fell_log(field, grounds, grid, bounds, mask, result)
		_screen_door(field, grounds, grid, bounds, mask, brush, result)

## Growth over the right half of a dead station's door. Everything roots far
## enough aside that the way in on the left stays open.
static func _screen_door(field: WorldField, grounds: RelayGrounds, grid: TerrainGrid, bounds: Rect2,
		mask: Dictionary, brush: Array[Transform3D], result: Dictionary) -> void:
	var rng := field.regions.rng(field.tiles.at(grounds.site.building.origin, field.profile), "relay_door")
	const ROOTS := [Vector2(2.6, 5.6), Vector2(4.3, 5.0), Vector2(5.9, 6.0), Vector2(3.5, 8.6), Vector2(6.6, 8.8),
		Vector2(2.4, 7.6), Vector2(5.0, 9.4), Vector2(7.6, 5.2)]
	for i in ROOTS.size():
		var offset: Vector2 = ROOTS[i] + Vector2(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.4, 0.4))
		offset.x = maxf(offset.x, RelayGrounds.PATH_RIGHT + 1.2)
		var p := grounds.world(grounds.door + offset)
		var size := Vector3(rng.randf_range(2.6, 3.4), rng.randf_range(3.4, 4.8), rng.randf_range(2.6, 3.4))
		var yaw := rng.randf_range(-PI, PI)
		if not bounds.has_point(p) or not grid.probe(p.x, p.y): continue
		var bare := bare_soil(field, p)
		if i < 5 and not bare and brush.size() < TreeImpact.SHRUB_ROWS * 6:
			_claim(mask, p.x, p.y, 0.9)
			brush.append(Transform3D(Basis(Vector3.UP, yaw).scaled_local(size), Vector3(p.x, grid.height, p.y)))
		else: _put(rng, grid, p, &"dry_bush" if i % 2 == 1 else &"dry_tuft" if bare else &"tall_grass", result)

static func _grow(rng: RandomNumberGenerator, grid: TerrainGrid, p: Vector2, kind: float, bare: bool,
		mask: Dictionary, brush: Array[Transform3D], result: Dictionary) -> void:
	if bare:
		_put(rng, grid, p, &"dry_bush" if kind < 0.35 else &"sand_mound" if kind < 0.6 else &"dry_tuft", result)
	elif kind < 0.24 and brush.size() < TreeImpact.SHRUB_ROWS * 6 - 8 and not _blocked(mask, p.x, p.y, 0.9):
		_claim(mask, p.x, p.y, 0.9)
		var size := Vector3(rng.randf_range(2.6, 4.2), rng.randf_range(2.6, 4.4), rng.randf_range(2.4, 4.0))
		brush.append(Transform3D(Basis(Vector3.UP, rng.randf_range(-PI, PI)).scaled_local(size), Vector3(p.x, grid.height, p.y)))
	elif kind < 0.42: _put(rng, grid, p, &"sapling", result)
	elif kind < 0.62: _put(rng, grid, p, &"dry_bush", result)
	else: _put(rng, grid, p, &"tall_grass", result)

static func _put(rng: RandomNumberGenerator, grid: TerrainGrid, p: Vector2, id: StringName, result: Dictionary) -> void:
	for layer in ScatterCatalog.layers():
		if layer.id != id: continue
		var pose := _pose(layer, rng, Vector3(p.x, grid.height, p.y), grid.normal, rng.randf_range(layer.scale_min, layer.scale_max))
		result[id].append({"pose": pose, "variant": rng.randi_range(0, layer.variants.size() - 1)})
		return

## One fallen trunk lies beside the way in, inside its own tile like every
## solid prop. A tile seam at the door leaves only the undergrowth.
static func _fell_log(field: WorldField, grounds: RelayGrounds, grid: TerrainGrid, bounds: Rect2,
		mask: Dictionary, result: Dictionary) -> void:
	var rng := field.regions.rng(field.tiles.at(grounds.site.building.origin, field.profile), "relay_log")
	var id: StringName = &"log"
	for layer in ScatterCatalog.layers():
		if layer.id != id: continue
		var size := rng.randf_range(layer.scale_min, layer.scale_max)
		var p := grounds.world(grounds.door + Vector2(4.9, rng.randf_range(6.8, 7.6)))
		if not bounds.grow(-layer.radius * size - SEAM).has_point(p) or not grid.probe(p.x, p.y): return
		var along := grounds.site.right.rotated(rng.randf_range(-0.25, 0.25))
		var box := ScatterMeshes.solid(layer.variants[0]).size
		var side := Vector3(along.x, 0, along.y)
		var basis := Basis(side, Vector3.UP, side.cross(Vector3.UP))
		if box.z > box.x: basis = basis.rotated(Vector3.UP, PI * 0.5)
		_claim(mask, p.x, p.y, layer.radius * size)
		result[id].append({"pose": Transform3D(basis.scaled_local(Vector3.ONE * size), Vector3(p.x, grid.height, p.y)), "variant": 0})

## Reuse the mound batches. The drift remains when its tree is knocked
## down, like the rest of the soil. It never claims collision or an ID.
static func _root_drifts(field: WorldField, key: Vector2i, grid: TerrainGrid, placements: Array) -> void:
	for tree in field.trees(key, grid):
		var point: Vector3 = tree.point
		var p := Vector2(point.x, point.z)
		var biome := field.biome_at(p)
		if biome.scatter(&"sand_mound") <= 0.0: continue
		var sand := field.soil_at(p, biome).soil[EnvironmentField.Soil.SAND]
		if tree.health == TreeSpecies.Health.LIVING or sand < 0.5 or not grid.probe(p.x, p.y) or grid.normal.y < 0.86: continue
		# Meet the protruding trunk even when its foot is buried and tilted.
		var up: Vector3 = tree.pose.basis.y.normalized()
		point += up * (tree.bury / up.y)
		if not grid.probe(point.x, point.z) or grid.wet or grid.barred(): continue
		point.y = grid.height
		var wind := Vector3(0.83, 0, 0.56).slide(grid.normal).normalized()
		var basis := Basis(wind, grid.normal, wind.cross(grid.normal))
		var size := clampf(tree.radius * 2.5, 0.42, 0.9) * sand
		var pose := Transform3D(basis.scaled_local(Vector3(size, size, size * 0.65)), point + wind * size * 0.35)
		placements.append({"pose": pose, "variant": 0, "root": true})

## A 12 by 12 lattice leaves room in the shrub ledger. Reject wet and
## protected cells before fitting other scatters around the woody stems.
static func _plan_brush(field: WorldField, key: Vector2i, bounds: Rect2, grid: TerrainGrid,
		mask: Dictionary, brush: Array[Transform3D]) -> void:
	var rng := field.regions.rng(key, "understory")
	const SIDE := 12
	var step := bounds.size.x / SIDE
	for row in SIDE:
		for col in SIDE:
			var p := bounds.position + Vector2(col + rng.randf_range(0.14, 0.86), row + rng.randf_range(0.14, 0.86)) * step
			# Draw every value of the cell before any rejection.
			var roll := rng.randf()
			var size := Vector3(rng.randf_range(3.0, 4.7), rng.randf_range(3.3, 4.8), rng.randf_range(2.6, 4.4))
			var yaw := rng.randf_range(-PI, PI)
			if not grid.probe(p.x, p.y) or grid.barred() or grid.wet or grid.normal.y < 0.82: continue
			if grid.overgrown and not _clear_of_relay(field, p, 1.6, 1.4): continue
			var cover := field.stands.understory(p)
			var density := field.biomes.at(p).amount(&"understory")
			var bank := smoothstep(0.05, 0.55, grid.bank)
			var chance := maxf(density * lerpf(0.12, 1.0, cover), minf(1.0, bank * lerpf(0.35, 1.3, cover)))
			if roll >= chance * field.profile.decoration_density or _blocked(mask, p.x, p.y, 0.95): continue
			if grid.overgrown and bare_soil(field, p): continue
			_claim(mask, p.x, p.y, 0.95)
			var basis := Basis(Vector3.UP, yaw).scaled_local(size)
			brush.append(Transform3D(basis, Vector3(p.x, grid.height, p.y)))

static func build_placements(chunk: ChunkGenerator, planned: Dictionary, gradual: bool) -> void:
	var body := StaticBody3D.new()
	body.name = "ScatterSolids"
	var shapes := {}
	var total := 0
	for layer in ScatterCatalog.layers():
		var placements: Array = planned[layer.id]
		total += placements.size()
		for variant in range(layer.variants.size()):
			var id := layer.variants[variant]
			var poses: Array = []
			for placement: Dictionary in placements:
				if int(placement.variant) != variant: continue
				poses.append(placement.pose)
				if not layer.solid: continue
				if not shapes.has(id):
					var box := BoxShape3D.new()
					box.size = ScatterMeshes.solid(id).size
					shapes[id] = box
				var shape := CollisionShape3D.new()
				shape.shape = shapes[id]
				var pose: Transform3D = placement.pose
				shape.transform = pose.translated_local(ScatterMeshes.solid(id).get_center())
				if layer.anchor and (shape.transform.basis.get_scale() * shapes[id].size).x >= ANCHOR_SIZE:
					shape.add_to_group(RecoveryWinch.ANCHORS)
				body.add_child(shape)
			var instances := ForestScenery.batch(chunk, "Scatter_%s_%d" % [layer.id, variant], ScatterMeshes.mesh(id), poses)
			if not layer.shadows:
				var seen := {}
				for entry: Dictionary in instances.values():
					if seen.has(entry.node): continue
					seen[entry.node] = true
					entry.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					# Ankle-high debris is below a pixel long before the fog hides it.
					if layer.pattern == ScatterLayer.Pattern.CARRIAGEWAY:
						entry.node.visibility_range_end = ROAD_RANGE + entry.node.multimesh.custom_aabb.size.length() * 0.5
						entry.node.visibility_range_end_margin = 4.0
			if gradual and chunk.slice_exhausted(): await chunk._pause()
	chunk.add_child(body)
	print("SCATTER tile=%s placements=%d solids=%d" % [chunk.key, total, body.get_child_count()])

static func _consider(field: WorldField, layer: ScatterLayer, layer_rng: RandomNumberGenerator, mask: Dictionary, grid: TerrainGrid, x: float, z: float, placements: Array[Dictionary], tile := Rect2()) -> void:
	# One draw per candidate from the layer stream. Whatever an earlier layer
	# claimed, a rejection here cannot shift the samples of later candidates.
	var rng := RandomNumberGenerator.new()
	rng.seed = layer_rng.randi()
	var roll := rng.randf()
	var chance := layer.density * field.profile.decoration_density
	var moisture := 0.0
	if roll >= chance * (1.0 + layer.steep_bonus): return
	var biome := field.biomes.at(Vector2(x, z))
	if layer.bank_min <= 0.0: chance *= biome.scatter(layer.id)
	if chance <= 0.0: return
	if layer.id in [&"grass", &"tall_grass", &"fern", &"reed", &"dry_tuft", &"sand_mound", &"scree"]:
		var soil := field.soil_at(Vector2(x, z), biome)
		var sand := soil.soil[EnvironmentField.Soil.SAND]
		var gravel := soil.soil[EnvironmentField.Soil.GRAVEL]
		moisture = lerpf(biome.amount(&"moisture"), soil.humidity, 0.25)
		match layer.id:
			&"dry_tuft", &"sand_mound": chance *= smoothstep(0.12, 0.7, sand)
			&"scree": chance *= lerpf(0.55, 1.0, smoothstep(0.0, 0.25, gravel))
			_: chance *= (1.0 - smoothstep(0.12, 0.55, sand + gravel + soil.soil[EnvironmentField.Soil.ASH]))
	if layer.cluster > 0.0:
		var noise := field.clusters.get_noise_2d(x + layer.cluster_offset.x, z + layer.cluster_offset.y)
		chance *= lerpf(1.0, clampf((noise + 0.30) * 1.8, 0.0, 1.0), layer.cluster)
	if roll >= chance * (1.0 + layer.steep_bonus): return
	if not grid.probe(x, z) or grid.wet: return
	# Verge layers grow right up to the asphalt, inside the carriageway margin
	# that every other layer treats as reserved.
	if not grid.overgrown and (grid.occupied if layer.road_min < 4.0 else grid.reserved): return
	var size := rng.randf_range(layer.scale_min, layer.scale_max)
	var footprint := layer.radius * size
	if grid.edge < layer.road_min + footprint or grid.edge > layer.road_max + 1.0: return
	if grid.bank < layer.bank_min or grid.normal.y < layer.normal_min: return
	if moisture < layer.moisture_min: return
	if layer.steep_bonus > 0.0 and rng.randf() * (1.0 + layer.steep_bonus) > 1.0 + layer.steep_bonus * smoothstep(0.03, 0.22, 1.0 - grid.normal.y): return
	if layer.solid:
		# Solid props stay inside their own tile and clear of roads and sites.
		if not tile.grow(-footprint - SEAM).has_point(Vector2(x, z)): return
		if grid.overgrown:
			var p := Vector2(x, z)
			var relay := field.grounds_near(p)
			if relay != null:
				if not relay.fits(p, footprint + 2.0, footprint + 1.0): return
				if relay.site.walk_distance(p) < footprint + ForestStands.PLAYER_EXTENTS.x or relay.front.blocks(relay.local(p), footprint): return
		else:
			if field.regions.plan(field.regions.at(Vector2(x, z))).clearance(Vector2(x, z)) < footprint + 5.0: return
			for site in field.locations.touching(field.tiles.at(Vector3(x, 0, z), field.profile)):
				if site.distance_to(Vector2(x, z)) < footprint + SitePlan.FLAT: return
	elif grid.overgrown and not _clear_of_relay(field, Vector2(x, z), footprint + 0.3, footprint + 0.5): return
	if footprint > 0.0:
		if _blocked(mask, x, z, footprint): return
		_claim(mask, x, z, footprint)
	placements.append({"pose": _pose(layer, rng, Vector3(x, grid.height, z), grid.normal, size), "variant": rng.randi_range(0, layer.variants.size() - 1)})

static func _pose(layer: ScatterLayer, rng: RandomNumberGenerator, point: Vector3, normal: Vector3, size: float) -> Transform3D:
	var up := Vector3.UP.lerp(normal, layer.align).normalized()
	var right := up.cross(Vector3.FORWARD).normalized()
	var basis := Basis(right, up, right.cross(up)).rotated(up, rng.randf_range(-PI, PI))
	if layer.tilt > 0.0:
		var axis := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
		if axis.length() > 0.01: basis = basis.rotated(axis.normalized(), rng.randf_range(0.0, layer.tilt))
	var stretch := Vector3(size, size * rng.randf_range(layer.height_scale.x, layer.height_scale.y), size)
	return Transform3D(basis.scaled_local(stretch), point - up * layer.sink * size)

## Loose sand and ash carry no leafy undergrowth.
static func bare_soil(field: WorldField, p: Vector2) -> bool:
	var soil := field.soil_at(p, field.biomes.at(p)).soil
	return soil[EnvironmentField.Soil.SAND] + soil[EnvironmentField.Soil.ASH] > 0.4

static func _clear_of_relay(field: WorldField, p: Vector2, margin: float, wall_margin: float) -> bool:
	var grounds := field.grounds_near(p)
	return grounds == null or grounds.fits(p, margin, wall_margin)

static func _claim(mask: Dictionary, x: float, z: float, radius: float) -> void:
	for cx in range(floori((x - radius) / MASK_CELL), floori((x + radius) / MASK_CELL) + 1):
		for cz in range(floori((z - radius) / MASK_CELL), floori((z + radius) / MASK_CELL) + 1):
			var key := Vector2i(cx, cz)
			if not mask.has(key): mask[key] = []
			mask[key].append(Vector3(x, z, radius))

static func _blocked(mask: Dictionary, x: float, z: float, radius: float) -> bool:
	for cx in range(floori((x - radius) / MASK_CELL), floori((x + radius) / MASK_CELL) + 1):
		for cz in range(floori((z - radius) / MASK_CELL), floori((z + radius) / MASK_CELL) + 1):
			for other: Vector3 in mask.get(Vector2i(cx, cz), []):
				if Vector2(x - other.x, z - other.y).length() < radius + other.z: return true
	return false
