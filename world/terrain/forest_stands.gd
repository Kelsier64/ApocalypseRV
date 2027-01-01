extends RefCounted
class_name ForestStands
## Forest stands are the cells of a jittered 160 m grid in world XZ, each with
## its own age, density and main and secondary species per biome. Every 8 m
## lattice cell seeds at most one parent tree and its children from its own
## stream. A tree belongs to its parent's stand and to the tile of its own
## root. A tile collects every candidate that can reach it, sorts them by stand
## and candidate number, rejects unsuitable ground and only then numbers them,
## so the result does not depend on load order. The destruction ledger is read
## by the builders, never here.
const CELL := 160.0
const JITTER := 0.35
const LATTICE := 8.0
## Furthest a child can stand from its parent's lattice cell.
const CHILD_REACH := 6.5
const MAX_CHILDREN := 4
## Upper bound of trees per tile; ledger indices stay below it.
const MAX_TREES := 2048
const CACHE_LIMIT := 256
const MAX_SLOPE_COS := 0.766044 # cos(40 degrees)

## WorldField owns this planner, including on short-lived streaming workers.
var _owner: WeakRef
var field: WorldField:
	get: return _owner.get_ref()
var _sites: Dictionary[Vector2i, Vector2] = {}
var _stands: Dictionary[Vector2i, Stand] = {}

class Stand:
	var key: Vector2i
	var site: Vector2
	## 0 young to 1 old; scales tree height.
	var age := 0.5
	## -1 to 1; each biome scales it by its stand contrast.
	var density := 0.0
	## Per catalog biome: main and secondary pool entry.
	var main := PackedInt32Array()
	var second := PackedInt32Array()
	## Share of trees from the secondary entry.
	var share := 0.25
	## x, z and radius of open glades without trees.
	var clearings: Array[Vector3] = []

	func clearing(p: Vector2) -> float:
		var rim := 0.0
		for glade in clearings:
			var distance := p.distance_to(Vector2(glade.x, glade.y))
			if distance < glade.z: return -1.0
			rim = maxf(rim, 1.0 - smoothstep(0.0, 5.0, distance - glade.z))
		return rim

func _init(world: WorldField) -> void:
	_owner = weakref(world)

func site(cell: Vector2i) -> Vector2:
	if _sites.has(cell): return _sites[cell]
	var random := field.regions.rng(cell, "stand_site")
	var point := (Vector2(cell) + Vector2(0.5, 0.5) + Vector2(random.randf_range(-JITTER, JITTER), random.randf_range(-JITTER, JITTER))) * CELL
	if _sites.size() >= CACHE_LIMIT * 4: _sites.erase(_sites.keys()[0])
	_sites[cell] = point
	return point

## The stand cell whose site is nearest, with the gap to the second nearest.
func nearest(p: Vector2) -> Vector3i:
	var base := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	var best := Vector2i.ZERO
	var first := INF
	var second := INF
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var cell := base + Vector2i(dx, dy)
			var distance := p.distance_to(site(cell))
			if distance < first:
				second = first
				first = distance
				best = cell
			elif distance < second:
				second = distance
	return Vector3i(best.x, best.y, int((second - first) * 0.5 * 100.0))

func at(p: Vector2) -> Stand:
	var found := nearest(p)
	return stand(Vector2i(found.x, found.y))

## Distance in metres from p to the nearest stand boundary.
func edge_distance(p: Vector2) -> float:
	return nearest(p).z / 100.0

func stand(cell: Vector2i) -> Stand:
	if _stands.has(cell): return _stands[cell]
	var random := field.regions.rng(cell, "stand")
	var result := Stand.new()
	result.key = cell
	result.site = site(cell)
	result.age = random.randf()
	result.density = random.randf_range(-1.0, 1.0)
	result.share = random.randf_range(0.15, 0.45)
	var list := BiomeCatalog.biomes()
	var woodland := field.regions.rng(cell, "stand_woodland")
	for biome in list:
		var pool := woodland if biome.woodland else random
		var main := _pick(biome.species_weights, pool.randf(), -1)
		result.main.append(main)
		result.second.append(_pick(biome.species_weights, pool.randf(), main))
	var glades := random.randi_range(0, 2)
	for i in 2:
		var offset := Vector2.from_angle(random.randf_range(-PI, PI)) * random.randf_range(0.0, CELL * 0.35)
		var radius := random.randf_range(7.0, 18.0)
		var roll := random.randf()
		if i >= glades: continue
		var centre := result.site + offset
		var biome: Biome = list[field.biomes.at(centre).dominant()]
		if roll < biome.clearings * smoothstep(0.45, 0.85, field.stand(centre)):
			result.clearings.append(Vector3(centre.x, centre.y, radius))
	if _stands.size() >= CACHE_LIMIT: _stands.erase(_stands.keys()[0])
	_stands[cell] = result
	return result

## Weighted pool entry, avoiding one excluded entry when there are others.
static func _pick(weights: PackedFloat32Array, roll: float, excluded: int) -> int:
	var total := 0.0
	for i in weights.size():
		if i != excluded or weights.size() == 1: total += weights[i]
	var target := roll * total
	var last := 0
	for i in weights.size():
		if i == excluded and weights.size() > 1: continue
		last = i
		target -= weights[i]
		if target < 0.0: return i
	return last

## Forest-edge strength: highest where canopy cover crosses one half.
static func edge(cover: float) -> float:
	return 4.0 * cover * (1.0 - cover)

## -1 inside any glade, else the strongest glade rim at p. Glades may reach
## past their own stand, so every stand within one cell is read.
func glade(p: Vector2) -> float:
	var base := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	var rim := 0.0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var value := stand(base + Vector2i(dx, dy)).clearing(p)
			if value < 0.0: return -1.0
			rim = maxf(rim, value)
	return rim

## Woody understory cover: denser at forest edges and around clearings.
func understory(p: Vector2) -> float:
	var cover := field.stand(p)
	var rim := maxf(glade(p), 0.0)
	return clampf(cover + 0.3 * edge(cover) + 0.5 * rim, 0.0, 1.0)

## Per-candidate draws. Each lattice cell has its own stream and reads it in a
## fixed order, so rejecting one tree never shifts another.
static func _draws(random: RandomNumberGenerator) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	values.resize(10)
	for i in values.size(): values[i] = random.randf()
	return values

func plan(key: Vector2i, grid: TerrainGrid = null) -> Array[Dictionary]:
	var bounds := field.tiles.rect(key, field.profile)
	var scan := bounds.grow(CHILD_REACH)
	var candidates: Array = []
	var density := field.profile.decoration_density
	for iz in range(floori(scan.position.y / LATTICE), floori(scan.end.y / LATTICE) + 1):
		for ix in range(floori(scan.position.x / LATTICE), floori(scan.end.x / LATTICE) + 1):
			var random := field.regions.rng(Vector2i(ix, iz), "stand_trees")
			var p := Vector2(ix + random.randf_range(0.08, 0.92), iz + random.randf_range(0.08, 0.92)) * LATTICE
			var roll := random.randf()
			# Densest biome, stand and edge bonus bound the chance cheaply.
			if roll >= 0.8 * density: continue
			var biome := field.biomes.at(p)
			# World-aligned rows continue across tiles and retain density gaps.
			var alignment := biome.amount(&"row_alignment")
			if alignment > 0.0:
				p.x = lerpf(p.x, (ix + 0.5) * LATTICE, alignment)
				p.y = lerpf(p.y, (iz + 0.5) * LATTICE, alignment * 0.72)
			var cover := field.stand(p)
			var stand := at(p)
			var chance := _chance(biome, cover, stand)
			var children := _children(biome, cover)
			if roll >= chance / (1.0 + children) * density: continue
			# Parents draw the rest of their cell's stream in a fixed order.
			var children_roll := random.randf()
			var parent := _draws(random)
			var count := mini(floori(children + children_roll), MAX_CHILDREN)
			for k in range(-1, count):
				var point := p
				var draws := parent
				if k >= 0:
					point += Vector2.from_angle(random.randf_range(-PI, PI)) * random.randf_range(1.6, CHILD_REACH - 0.5)
					draws = _draws(random)
				if field.tiles.at(Vector3(point.x, 0, point.y), field.profile) != key: continue
				candidates.append([stand.key.x, stand.key.y, iz, ix, k, point, draws, stand])
	candidates.sort_custom(func(a: Array, b: Array) -> bool:
		for i in 5:
			if a[i] != b[i]: return a[i] < b[i]
		return false)
	var result: Array[Dictionary] = []
	for candidate: Array in candidates:
		if result.size() >= MAX_TREES: break
		var point: Vector2 = candidate[5]
		var stand: Stand = candidate[7]
		if glade(point) < 0.0: continue
		var lattice := grid if grid != null else field._tree_grid(point)
		if not lattice.probe(point.x, point.y) or lattice.barred() or lattice.wet or lattice.normal.y < MAX_SLOPE_COS: continue
		var vigor := 1.0
		var relay := field.grounds_near(point) if lattice.overgrown else null
		if relay != null:
			if not relay.fits(point, 2.5, 4.0): continue
			vigor = relay.vigor(point)
		var tree := _tree(point, lattice, stand, candidate[6], candidate[4] >= 0, vigor)
		if relay != null and relay.blocks_walk(tree): continue
		tree.lattice = Vector2i(candidate[3], candidate[2])
		result.append(tree)
	return result

func _chance(biome: BiomeMap.BiomeBlend, cover: float, stand: Stand) -> float:
	var list := BiomeCatalog.biomes()
	var chance := 0.0
	for i in biome.ids.size():
		var entry := list[biome.ids[i]]
		var local := lerpf(entry.tree_density.x, entry.tree_density.y, cover)
		chance += local * (1.0 + 0.35 * entry.stand_contrast * stand.density) * biome.weights[i]
	return chance

## Expected children per parent: clustering plus a thicker forest edge.
func _children(biome: BiomeMap.BiomeBlend, cover: float) -> float:
	return (3.0 * biome.amount(&"cluster") + 0.8 * edge(cover)) * (1.0 - biome.amount(&"row_alignment"))

func _tree(point: Vector2, lattice: TerrainGrid, stand: Stand, draws: PackedFloat32Array, child: bool, vigor := 1.0) -> Dictionary:
	var blend := field.biomes.at(point)
	var index := blend.pick(draws[0])
	var biome: Biome = BiomeCatalog.biomes()[index]
	var entry := stand.second[index] if draws[1] < stand.share else stand.main[index]
	var species := biome.species[entry]
	var health := _health(biome.health[entry], draws[2], field.environment.disturbance(point))
	var variant := 0
	if health == TreeSpecies.Health.LIVING:
		variant = mini(floori(draws[3] * mini(species.variants, biome.living_variants)), species.variants - 1)
	var kind := BiomeCatalog.mesh_kind(BiomeCatalog.species().find(species), health, variant)
	var cover := field.stand(point)
	var height := lerpf(species.height_range.x, species.height_range.y, draws[4]) * biome.height_scale
	height *= lerpf(0.78, 1.12, stand.age) * (1.0 - 0.22 * edge(cover)) * (lerpf(0.6, 0.85, draws[9]) if child else 1.0) * vigor
	var width := lerpf(species.width_range.x, species.width_range.y, draws[5]) * vigor
	var scale := Vector3(width, height, width * lerpf(0.88, 1.12, draws[6]))
	var yaw := lerpf(-PI, PI, draws[7])
	var lean := deg_to_rad(biome.lean_degrees) * draws[8]
	if health in [TreeSpecies.Health.DEAD, TreeSpecies.Health.BURNT, TreeSpecies.Health.SNAPPED]: lean *= 2.0
	var bury := 0.0
	if health == TreeSpecies.Health.HALF_BURIED:
		lean = deg_to_rad(lerpf(10.0, 22.0, draws[8]))
		bury = lerpf(0.28, 0.42, draws[9]) * height
	var radius := species.bole_radius * (scale.x + scale.z) * 0.5
	var length := height * (species.snap_height if health == TreeSpecies.Health.SNAPPED else 1.0)
	# Snap to a tenth of a millimetre, so the tile grid and a seam neighbour's
	# lattice samples record the same root and depth whatever the engine precision.
	var ground := snappedf(lattice.height, 0.0001)
	var below := snappedf(sink(radius, lattice.normal) + bury, 0.0001)
	var root := Vector3(point.x, ground - below, point.y)
	var tint: Color = species.tints[mini(floori(fposmod(draws[1] * 7.31, 1.0) * species.tints.size()), species.tints.size() - 1)] if not species.tints.is_empty() else Color.WHITE
	var tree := make(root, scale, yaw, _lean_axis(draws[3] + draws[7]), lean, kind, tint, radius, length, health, stand.key)
	tree.bury = below
	return tree

static func _lean_axis(value: float) -> Vector3:
	var angle := fposmod(value, 1.0) * TAU
	return Vector3(cos(angle), 0, sin(angle))

## How far a trunk sinks so its downhill buttresses meet the triangle (A-10).
static func sink(radius: float, normal: Vector3) -> float:
	var slope := Vector2(normal.x, normal.z).length() / maxf(normal.y, 0.2)
	return radius * 1.96 * slope + 0.04

static func _health(split: PackedFloat32Array, roll: float, disturbance: Vector3) -> int:
	var shares := split.duplicate()
	# Blight turns living trees dying, fire chars dead ones, where the biome
	# already grows that state; mesh batches stay within the biome's budget.
	if shares[TreeSpecies.Health.DYING] > 0.0:
		var moved := shares[TreeSpecies.Health.LIVING] * 0.5 * disturbance.y
		shares[TreeSpecies.Health.LIVING] -= moved
		shares[TreeSpecies.Health.DYING] += moved
	if shares[TreeSpecies.Health.BURNT] > 0.0:
		var charred := shares[TreeSpecies.Health.DEAD] * 0.6 * disturbance.x
		shares[TreeSpecies.Health.DEAD] -= charred
		shares[TreeSpecies.Health.BURNT] += charred
	var total := 0.0
	for share in shares: total += share
	var target := roll * total
	for i in shares.size():
		target -= shares[i]
		if target < 0.0 and shares[i] > 0.0: return i
	for i in range(shares.size() - 1, -1, -1):
		if shares[i] > 0.0: return i
	return TreeSpecies.Health.LIVING

## One tree record. Rendering, trunk collision, both navigation layers, seam
## neighbours and the F9 overlap test all read `pose` and `trunk`.
static func make(root: Vector3, scale: Vector3, yaw: float, axis: Vector3, lean: float, kind: int,
		tint: Color, radius: float, length: float, health := TreeSpecies.Health.LIVING, stand := Vector2i.ZERO) -> Dictionary:
	var tilt := Basis(axis, lean) if lean > 0.0 else Basis.IDENTITY
	var turn := tilt * Basis(Vector3.UP, yaw)
	var up := tilt * Vector3.UP
	return {"point": root, "height": scale.y, "width": (scale.x + scale.z) * 0.5, "angle": yaw,
		"pose": Transform3D(turn.scaled_local(scale), root),
		"trunk": Transform3D(turn.scaled_local(Vector3(radius * 2.0, length, radius * 2.0)), root + up * length * 0.5),
		"radius": radius, "mesh_kind": kind, "color": tint, "health": health, "stand": stand, "bury": 0.0}

## Whether a box (pose, half extents) overlaps a tree's trunk column: its axis
## segment against the box grown by the trunk radius, by slab clipping.
static func trunk_overlaps(tree: Dictionary, bounds: Transform3D, extents: Vector3) -> bool:
	var trunk: Transform3D = tree.trunk
	var local := bounds.affine_inverse()
	var start := local * (trunk.origin - trunk.basis.y * 0.5)
	var delta := local * (trunk.origin + trunk.basis.y * 0.5) - start
	var limit := extents + Vector3.ONE * float(tree.radius)
	var low := 0.0
	var high := 1.0
	for axis in 3:
		if absf(delta[axis]) < 0.000001:
			if absf(start[axis]) > limit[axis]: return false
			continue
		var t0 := (-limit[axis] - start[axis]) / delta[axis]
		var t1 := (limit[axis] - start[axis]) / delta[axis]
		low = maxf(low, minf(t0, t1))
		high = minf(high, maxf(t0, t1))
		if low > high: return false
	return true

## An upright tree record for fixtures and hand-placed scenes.
static func simple(point: Vector3, height: float, kind := 0, width := 3.6) -> Dictionary:
	var radius := BiomeCatalog.kind_species(kind).bole_radius * width
	return make(point, Vector3(width, height, width), 0.0, Vector3.RIGHT, 0.0, kind, Color.WHITE, radius, height)

## Conservative bodies a restored checkpoint places in the world: a parked
## vehicle (4 x 12 m deck plus wheels and structures) and a standing player.
const VEHICLE_CENTRE := Vector3(0, 1.5, 0)
const VEHICLE_EXTENTS := Vector3(2.6, 3.0, 6.8)
const PLAYER_CENTRE := Vector3(0, 0.6, 0)
const PLAYER_EXTENTS := Vector3(0.6, 1.4, 0.6)
## Furthest a leaning trunk reaches sideways from its own tile.
const TRUNK_REACH := 8.0

## Marks every planned tree whose trunk overlaps one of the boxes as destroyed,
## in whatever tile it is rooted. Each box is [Transform3D, half extents]. A
## checkpoint keeps no forest records, so this clears the trees that would
## otherwise grow back through restored bodies. Returns the IDs it added.
static func clear_under(field: WorldField, ledger: Dictionary, boxes: Array) -> PackedStringArray:
	var added := PackedStringArray()
	for box: Array in boxes:
		var pose: Transform3D = box[0]
		var extents: Vector3 = box[1]
		var reach := (pose * AABB(-extents, extents * 2.0)).grow(TRUNK_REACH)
		for key in field.tiles.covering(reach, field.profile):
			var planned := field.trees(key)
			for i in planned.size():
				var id := TreeImpact.forest_id(key, i)
				if ledger.has(id) or not trunk_overlaps(planned[i], pose, extents): continue
				ledger[id] = true
				added.append(id)
	return added
