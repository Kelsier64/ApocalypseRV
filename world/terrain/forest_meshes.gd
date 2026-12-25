extends RefCounted
class_name ForestMeshes

## Geometry lives in unit height and crown-width space. Keep the lower
## bole upright for ForestTrunks. Only mesh-local RNG advances here.
const TREE_SCALE := Vector3(1, 0.25, 1)
## Every root bends down past its tip and ends this far below the root plane,
## so a tip that reaches over a steeper terrain triangle still meets the ground.
const ROOT_DEPTH := 0.07
const ROOT_SPREAD := 1.15
const SPIRAL := 2.399963
enum Finish { BARK, NEEDLE, LEAF }

const BURNT_BARK := Color("2f2a25")
const DYING_FOLIAGE := Color("8d7d4e")
const BROKEN_WOOD := Color("b8a98a")

static var cache: Dictionary = {}
static var distant_cache: Dictionary = {}
static var materials: Dictionary = {}

## A kind from BiomeCatalog.mesh_kind(). Leafless trees shed fine branch
## detail at distance but retain the same trunk and limb positions.
static func tree(kind: int, distant := false) -> ArrayMesh:
	var species := BiomeCatalog.kind_species(kind)
	var health := BiomeCatalog.kind_health(kind)
	var leafy := health in [TreeSpecies.Health.LIVING, TreeSpecies.Health.DYING]
	var meshes := distant_cache if distant else cache
	if meshes.has(kind): return meshes[kind]
	var wood := SurfaceTool.new()
	var leaf := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	wood.set_smooth_group(-1)
	leaf.set_smooth_group(-1)
	var rng := RandomNumberGenerator.new()
	rng.seed = species.seed_for(BiomeCatalog.kind_variant(kind))
	var build := Build.new()
	build.wood = wood
	build.leaf = leaf if leafy else null
	build.health = health
	build.variant = BiomeCatalog.kind_variant(kind)
	build.distant = distant
	if not leafy and not distant:
		# Close bare wood draws from its own stream so the skeleton shared
		# with the distant mesh stays put when the detail level switches.
		build.detail = RandomNumberGenerator.new()
		build.detail.seed = species.seed_for(BiomeCatalog.kind_variant(kind) + 1000 * health)
	build.cut = species.snap_height if health == TreeSpecies.Health.SNAPPED else INF
	match health:
		TreeSpecies.Health.BURNT: build.bark = BURNT_BARK
		TreeSpecies.Health.DEAD, TreeSpecies.Health.SNAPPED: build.bark = species.dead_bark
		_: build.bark = species.bark
	build.reach = 1.0
	if health in [TreeSpecies.Health.DEAD, TreeSpecies.Health.SNAPPED]: build.reach = 0.72
	elif health == TreeSpecies.Health.BURNT: build.reach = 0.48
	build.foliage = species.foliage.lerp(DYING_FOLIAGE, 0.5) if health == TreeSpecies.Health.DYING else species.foliage
	if species.form == TreeSpecies.Form.CONIFER: _pine(build, rng, species)
	else: _hardwood(build, rng, species)
	wood.generate_normals()
	var result := wood.commit()
	# The upper trunk bends independently of the whole instance's lean.
	result.set_meta("trunk_leader", PackedVector3Array([Vector3.UP * species.fork, build.tip]))
	result.surface_set_material(0, _material(Finish.BARK))
	if leafy:
		leaf.generate_normals()
		leaf.commit(result)
		result.surface_set_material(1, _material(Finish.NEEDLE if species.form == TreeSpecies.Form.CONIFER else Finish.LEAF))
	meshes[kind] = result
	return result

## A few representative kinds for review scenes that place loose trees.
static func sample_kind(index: int) -> int:
	var kinds := PackedInt32Array()
	var list := BiomeCatalog.species()
	for species in list.size():
		for health: int in [TreeSpecies.Health.LIVING, TreeSpecies.Health.DEAD]:
			kinds.append(BiomeCatalog.mesh_kind(species, health, 0))
	return kinds[posmod(index, kinds.size())]

## Per-mesh build state. Only mesh-local RNG advances while building.
class Build:
	var wood: SurfaceTool
	## Null for leafless health states.
	var leaf: SurfaceTool
	var health: int
	var variant: int
	var distant: bool
	var tip: Vector3
	var bark: Color
	var foliage: Color
	## Mesh-space height above which a snapped tree has no wood.
	var cut := INF
	## Limb length factor for weathered and burnt trees.
	var reach := 1.0
	## Set only for the close mesh of a leafless tree: crooked, rounded limbs,
	## blunt broken tips and forked twigs.
	var detail: RandomNumberGenerator

	func bare_detail() -> bool:
		return detail != null

	func dying_skips(index: int) -> bool:
		return health == TreeSpecies.Health.DYING and posmod(index * 7 + variant, 5) < 3

	## A limb clipped at the snap height. Returns false if nothing remains.
	func stem(a: Vector3, b: Vector3, ra: float, rb: float, tint: Color, sides: int) -> bool:
		if a.y >= cut: return false
		if b.y > cut:
			var t := (cut - a.y) / (b.y - a.y)
			b = a.lerp(b, t)
			rb = lerpf(ra, rb, t)
		if detail != null:
			# Rounded close limbs; the distant level keeps flat facets.
			wood.set_smooth_group(0)
			ForestMeshes._limb(wood, a, b, ra, rb, tint, sides + 2)
			wood.set_smooth_group(-1)
		else:
			ForestMeshes._limb(wood, a, b, ra, rb, tint, sides)
		return true

	## One continuous limb through several points, for close meshes. Unlike a
	## chain of stems it has no gaps where it bends. It stops at the snap height.
	## Torn limbs end in a slanted splinter of broken wood.
	func sweep(points: PackedVector3Array, radii: PackedFloat32Array, tint: Color, sides: int, torn := false) -> void:
		for i in points.size():
			if points[i].y <= cut: continue
			if i == 0: return
			var t := (cut - points[i - 1].y) / (points[i].y - points[i - 1].y)
			points[i] = points[i - 1].lerp(points[i], t)
			radii[i] = lerpf(radii[i - 1], radii[i], t)
			points.resize(i + 1)
			break
		if detail != null:
			wood.set_smooth_group(0)
			sides += 2
		var ring := ForestMeshes._sweep(wood, points, radii, tint, sides)
		wood.set_smooth_group(-1)
		if not torn: return
		var end := points[-1]
		var radius := radii[points.size() - 1]
		var tip := end + (end - points[-2]).normalized() * radius * detail.randf_range(1.0, 3.2)
		tip += (ring[detail.randi_range(0, sides - 1)] - end) * 0.6
		var pale := bark.lightened(0.12) if health == TreeSpecies.Health.BURNT else bark.lerp(BROKEN_WOOD, 0.65)
		for k in sides:
			ForestMeshes._triangle(wood, ring[k], tip, ring[(k + 1) % sides], pale.darkened(detail.randf_range(0.0, 0.2)))

	## A dead conifer limb for close views, along the same line as the two
	## distant stems. It swells into a collar at the trunk surface, thins along
	## a crooked path, carries side branches and ends in broken wood.
	func bare_limb(base: Vector3, bend: Vector3, end: Vector3, trunk: float) -> void:
		var inner := bend - base
		var length := Vector2(inner.x, inner.z).length()
		var size := clampf(trunk * 0.5, 0.007, lerpf(0.02, 0.012, base.y))
		var collar := maxf(size * 1.1, minf(size * 1.9, trunk * 0.8))
		# Lower limbs are the ones a player stands under. The first ring starts deep
		# enough inside the trunk that its rim stays hidden.
		var sides := 3 if base.y < 0.55 else (2 if base.y < 0.78 else 1)
		var surface := minf(trunk / length, 0.6)
		var points: PackedVector3Array = [base + inner * surface * 0.5, base + inner * minf(surface + 0.035 / length, 0.75)]
		var radii: PackedFloat32Array = [collar, size]
		if sides > 1:
			points.append(points[1].lerp(bend, detail.randf_range(0.4, 0.6)) + _wander(length * 0.035))
			radii.append(size * 0.82)
		points.append(bend)
		radii.append(size * 0.66)
		var outer := Vector2(end.x - bend.x, end.z - bend.z).length()
		points.append(bend.lerp(end, detail.randf_range(0.4, 0.62)) + _wander(outer * 0.09))
		radii.append(size * 0.44)
		# Some limbs snapped off thicker, a little short of the distant tip.
		var short := detail.randf() < 0.3
		points.append(end.move_toward(points[-1], minf(0.04, end.distance_to(points[-1]) * 0.4)) if short else end)
		radii.append(size * (0.36 if short else 0.2))
		sweep(points, radii, bark, sides, true)
		if health == TreeSpecies.Health.BURNT: return
		var count := detail.randi_range(2, 3) if sides == 3 else sides
		var first := 1 if sides > 1 else 0
		for k in count:
			# Spread the forks over the limb outside the collar.
			var at := lerpf(first, points.size() - 1.1, (k + detail.randf_range(0.35, 0.95)) / count)
			var i := floori(at)
			_side_branch(points[i].lerp(points[i + 1], at - i), points[i + 1] - points[i], lerpf(radii[i], radii[i + 1], at - i),
				(length + outer) * detail.randf_range(0.2, 0.34) * (1.2 - 0.6 * at / points.size()), 1.0 if (k + variant) % 2 == 0 else -1.0)

	## A bent side branch from the middle of its parent, some forked once.
	func _side_branch(from: Vector3, along: Vector3, parent: float, length: float, side: float) -> void:
		var direction := Vector3(along.x, 0, along.z).normalized().rotated(Vector3.UP, side * detail.randf_range(0.6, 1.1))
		# Instances stretch height about four times width, so rises stay small.
		var elbow := from + (direction + Vector3.UP * detail.randf_range(-0.06, 0.04)) * length * detail.randf_range(0.4, 0.6)
		var onward := direction.rotated(Vector3.UP, -side * detail.randf_range(0.2, 0.6))
		var tip := elbow + (onward + Vector3.UP * detail.randf_range(-0.02, 0.07)) * length * 0.5
		var radius := parent * 0.62
		# One side requested: close detail rounds thin wood to three sides.
		sweep([from, elbow, tip], [radius, radius * 0.7, radius * 0.25], bark, 1)
		if detail.randf() < 0.6:
			var fork := direction.rotated(Vector3.UP, side * detail.randf_range(0.2, 0.7))
			sweep([elbow, elbow + (fork + Vector3.UP * detail.randf_range(-0.05, 0.03)) * length * 0.38], [radius * 0.5, radius * 0.2], bark, 1)

	func _wander(size: float) -> Vector3:
		return Vector3(detail.randf_range(-1, 1), detail.randf_range(-0.25, 0.25), detail.randf_range(-1, 1)) * size

	## A close limb from a to b with one crook. Returns its path, which is empty
	## when nothing remains below the snap height.
	func crooked(a: Vector3, b: Vector3, ra: float, rb: float, tint: Color, sides: int) -> PackedVector3Array:
		var length := Vector2(b.x - a.x, b.z - a.z).length()
		var crook := a.lerp(b, detail.randf_range(0.4, 0.62)) + Vector3(detail.randf_range(-1, 1), detail.randf_range(-0.25, 0.25), detail.randf_range(-1, 1)) * length * 0.09
		if a.y >= cut: return []
		sweep([a, crook, b], [ra, lerpf(ra, rb, 0.5), rb], tint, sides)
		return [a, crook, b]

	## Dead twigs along the path of a bare limb, some forked once. They leave
	## out the given share of the path next to the trunk.
	func twigs(path: PackedVector3Array, count: int, size: float, radius: float, bare := 0.0) -> void:
		if detail == null or path.is_empty(): return
		var a := path[0]
		var b := path[-1]
		# A straight path has its elbow at the end.
		var elbow := a.distance_to(path[1]) / (a.distance_to(path[1]) + path[1].distance_to(b))
		var along := Vector3(b.x - a.x, 0, b.z - a.z)
		if along.length() < 0.001: along = Vector3.RIGHT
		along = along.normalized()
		for k in count:
			var share := lerpf(bare, 1.0, detail.randf_range(0.25, 0.95))
			var from := a.lerp(path[1], share / elbow) if share < elbow else path[1].lerp(b, (share - elbow) / (1.0 - elbow))
			var side := 1.0 if k % 2 == 0 else -1.0
			var direction := along.rotated(Vector3.UP, side * detail.randf_range(0.45, 1.1))
			var length := size * detail.randf_range(0.6, 1.0)
			# Instances stretch height about four times width, so rises stay small.
			var tip := from + direction * length + Vector3.UP * length * detail.randf_range(-0.03, 0.07)
			var fork := detail.randf() < 0.55
			var spread := detail.randf_range(0.5, 0.9)
			# One side requested: close detail rounds twigs to three sides.
			if not stem(from, tip, radius, radius * 0.3, bark, 1): continue
			if fork:
				var start := from.lerp(tip, 0.55)
				var twig := direction.rotated(Vector3.UP, -side * spread) * length * 0.5
				stem(start, start + twig + Vector3.UP * length * 0.03, radius * 0.6, radius * 0.25, bark, 1)

static func _direction(angle: float) -> Vector3:
	return Vector3(cos(angle), 0, sin(angle))

static func _bole(build: Build, fork: Vector3, radius: float) -> void:
	# Small buttresses flare into the ground without moving the root.
	build.stem(Vector3.ZERO, fork, radius, radius * 0.594, build.bark, 7)
	for i in 5:
		var tip := _direction(i * SPIRAL) * (radius * 1.56 + 0.035 * sin(i * 3.7))
		var top := Vector3.UP * (0.09 + 0.03 * cos(i * 4.1))
		var tint := build.bark.darkened(0.18)
		if build.distant:
			build.stem(tip, top, radius * 0.365, radius * 0.406, tint, 3)
			continue
		var end := tip * ROOT_SPREAD + Vector3.DOWN * ROOT_DEPTH
		build.sweep([end, tip, top], [radius * 0.25, radius * 0.365, radius * 0.406], tint, 3)

## Low splinters where a snapped trunk broke, for the distant mesh. The close
## mesh takes the same draws, so both levels keep one skeleton, then _break()
## models its torn end.
static func _splinters(build: Build, top: Vector3, radius: float, rng: RandomNumberGenerator) -> void:
	for i in 5:
		var angle := i * TAU / 5.0 + rng.randf_range(-0.3, 0.3)
		var base := top + _direction(angle) * radius * 0.55
		var tip := base + Vector3(cos(angle) * 0.01, rng.randf_range(0.008, 0.028), sin(angle) * 0.01)
		if not build.bare_detail():
			_limb(build.wood, base, tip, radius * 0.35, 0.0, build.bark.lerp(BROKEN_WOOD, 0.4), 3)

## The torn end of the trunk segment a to b at the snap height. The bark wall
## runs up into a ragged rim, higher on the side that tore last, and pale wood
## closes the hollow stem.
static func _break(build: Build, a: Vector3, b: Vector3, ra: float, rb: float, sides: int) -> void:
	var t := inverse_lerp(a.y, b.y, build.cut)
	var top := a.lerp(b, t)
	var radius := lerpf(ra, rb, t)
	# Match the wall that Build.stem() ends here, with one more point per side.
	sides += 2
	var frame := _frame(a, b, 4.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = build.detail.seed + 1
	var tear := rng.randf_range(0, TAU)
	var count := sides * 2
	var wall := PackedVector3Array()
	var rim := PackedVector3Array()
	var core := PackedVector3Array()
	for i in count:
		var angle := i * TAU / count
		var out: Vector3 = frame[0] * cos(angle) + frame[1] * sin(angle)
		# Odd points sit halfway along the flat sides of the wall.
		if i % 2 == 1: out *= cos(PI / sides)
		var torn := pow(maxf(cos(angle - tear), 0.0), 2.0)
		var rise := rng.randf_range(0.004, 0.011) if i % 2 == 1 else rng.randf_range(0.0, 0.004)
		rise += torn * rng.randf_range(0.007, 0.018)
		wall.append(top + out * radius)
		rim.append(top + out * radius * rng.randf_range(0.9, 0.99) + Vector3.UP * rise)
		core.append(top + out * radius * rng.randf_range(0.45, 0.7) + Vector3.UP * (rise * 0.35 + rng.randf_range(-0.004, 0.003)))
	var heart := top + Vector3.UP * rng.randf_range(-0.003, 0.003)
	var pale := build.bark.lerp(BROKEN_WOOD, 0.65)
	# Continue the bark wrap of _tube() so its grain runs on into the rim.
	var length := maxf(a.distance_to(top), 0.1) * 2.0
	for i in count:
		var j := (i + 1) % count
		var bark := [wall[i], rim[i], wall[j], rim[j]]
		build.wood.set_color(build.bark)
		for index in [0, 1, 2, 2, 1, 3]:
			var at: Vector3 = bark[index]
			build.wood.set_uv(Vector2(float(i + index / 2) / count, length + (at.y - top.y) * 2.0))
			build.wood.add_vertex(at)
		var shade := pale.darkened(rng.randf_range(0.0, 0.2))
		_triangle(build.wood, rim[i], core[i], rim[j], shade)
		_triangle(build.wood, rim[j], core[i], core[j], shade)
		_triangle(build.wood, core[i], heart, core[j], shade.darkened(0.12))

static func _pine(build: Build, rng: RandomNumberGenerator, species: TreeSpecies) -> void:
	var fork := Vector3.UP * species.fork
	var tip := Vector3.UP + _direction(build.variant * 1.8 + 0.6) * species.lean
	build.tip = tip
	var radius := species.bole_radius
	_bole(build, fork, radius)
	build.stem(fork, tip, radius * 0.604, 0.002, build.bark, 6)
	if build.cut < 1.0:
		var top := Vector3.UP * build.cut if build.cut <= fork.y else fork.lerp(tip, inverse_lerp(fork.y, tip.y, build.cut))
		_splinters(build, top, radius * lerpf(0.75, 0.3, build.cut), rng)
		if build.bare_detail():
			if build.cut <= fork.y: _break(build, Vector3.ZERO, fork, radius, radius * 0.594, 7)
			else: _break(build, fork, tip, radius * 0.604, 0.002, 6)
	for i in 28:
		var y := 0.21 + i * 0.028 + rng.randf_range(-0.011, 0.011)
		var base := fork.lerp(tip, inverse_lerp(fork.y, tip.y, y)) if y > fork.y else Vector3.UP * y
		var axis := _direction(i * SPIRAL + rng.randf_range(-0.43, 0.43))
		var reach := pow(1.0 - y, 0.72) * rng.randf_range(1.05, 1.64)
		var drop := rng.randf_range(-0.11, -0.045) * (1.0 - y) + 0.03 * y
		var end := base + axis * reach * build.reach + Vector3.UP * drop
		var stub := i < 2 or (i < 13 and rng.randf() < 0.10)
		var bend_shift := rng.randf_range(0.020, 0.040)
		var twist := rng.randf_range(-0.065, 0.065)
		var shade := build.foliage.darkened(rng.randf_range(0.0, 0.28))
		if build.health == TreeSpecies.Health.BURNT and i % 3 == 0: continue
		var trunk := lerpf(radius, radius * 0.594, y / fork.y) if y <= fork.y else lerpf(radius * 0.604, 0.002, inverse_lerp(fork.y, tip.y, y))
		if stub:
			if build.bare_detail():
				var snag := base + axis * trunk
				build.sweep([snag - axis * trunk * 0.5, snag + axis * 0.03, base.lerp(end, 0.42)], [0.032, 0.018, 0.012], build.bark, 3, true)
			else: build.stem(base, base.lerp(end, 0.42), 0.018, 0.005, build.bark, 3)
			continue
		var bend := base.lerp(end, 0.55) - Vector3.UP * reach * bend_shift
		bend += axis.cross(Vector3.UP) * twist * reach
		if build.bare_detail():
			build.bare_limb(base, bend, end, trunk)
			continue
		if not build.stem(base, bend, 0.016, 0.009, build.bark, 3): continue
		build.stem(bend, end, 0.009, 0.002, build.bark, 3)
		if build.leaf != null and not build.dying_skips(i):
			_cluster(build.wood, build.leaf, base, bend, end, axis, reach, drop, shade, i + build.variant * 42, build.distant)

static func _hardwood(build: Build, rng: RandomNumberGenerator, species: TreeSpecies) -> void:
	var wide := species.wide
	var fork := Vector3.UP * species.fork
	var top := Vector3(0, 0.89, 0) + _direction(build.variant * 2.1 + 0.3) * species.lean
	build.tip = top
	var radius := species.bole_radius
	_bole(build, fork, radius)
	build.stem(fork, top, radius * 0.635, 0.008, build.bark, 6)
	if build.cut < 1.0:
		var at := Vector3.UP * build.cut if build.cut <= fork.y else fork.lerp(top, inverse_lerp(fork.y, top.y, build.cut))
		_splinters(build, at, radius * lerpf(0.75, 0.3, build.cut), rng)
		if build.bare_detail():
			if build.cut <= fork.y: _break(build, Vector3.ZERO, fork, radius, radius * 0.594, 7)
			else: _break(build, fork, top, radius * 0.635, 0.008, 6)
	var scratch := SurfaceTool.new()
	scratch.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 7:
		var start := fork.lerp(top, i * 0.12)
		var axis := _direction(i * SPIRAL + rng.randf_range(-0.42, 0.42))
		var reach := (1.0 - i * 0.094) * rng.randf_range(0.77, 1.14) * (1.0 if wide else 0.71)
		var bend := start + axis * reach * 0.64 * build.reach + Vector3.UP * rng.randf_range(0.04, 0.12)
		var kept := false
		if build.bare_detail():
			var path := build.crooked(start, bend, 0.037 - 0.0025 * i, 0.015, build.bark, 4)
			kept = not path.is_empty()
			if kept and build.health != TreeSpecies.Health.BURNT:
				build.twigs(path, build.detail.randi_range(1, 2), reach * build.reach * 0.18, 0.008, 0.3)
		else:
			kept = build.stem(start, bend, 0.037 - 0.0025 * i, 0.014, build.bark, 4)
		if build.health == TreeSpecies.Health.BURNT and i % 2 == 1: kept = false
		for side: int in [-1, 1]:
			var direction := axis.rotated(Vector3.UP, side * rng.randf_range(0.52, 1.18))
			var end := bend + direction * reach * 0.45 * build.reach + Vector3.UP * rng.randf_range(0.038, 0.1)
			var shade := build.foliage.darkened(rng.randf_range(0.04, 0.39))
			if kept:
				if build.bare_detail():
					var path := build.crooked(bend, end, 0.018, 0.0075, build.bark, 3)
					if build.health != TreeSpecies.Health.BURNT:
						build.twigs(path, build.detail.randi_range(1, 3), reach * build.reach * 0.16, 0.007)
				else:
					build.stem(bend, end, 0.018, 0.005, build.bark, 3)
			# Crowns always draw from the shared stream, then land in a scratch
			# surface when this branch carries none, keeping later skeletons fixed.
			var target := build.leaf if kept and build.leaf != null and not build.dying_skips(i * 2 + side) else scratch
			_crown(target, end, shade, rng, wide, build.distant)
			if kept and build.leaf == null and build.health != TreeSpecies.Health.BURNT:
				# Bare twigs fan where a living tree carries its leaves.
				var twig := end + direction * 0.16 + Vector3.UP * 0.06
				var tip := 0.0035 if build.bare_detail() else 0.002
				build.stem(end, twig, 0.011, tip, build.bark, 3)
				build.stem(end, end + direction.rotated(Vector3.UP, 0.9) * 0.12 + Vector3.UP * 0.09, 0.009, tip, build.bark, 3)
				build.twigs([end, twig], build.detail.randi_range(1, 2) if build.bare_detail() else 0, 0.07, 0.005)

static func _material(finish: Finish) -> Material:
	if materials.has(finish): return materials[finish]
	if finish == Finish.BARK:
		var bark := StandardMaterial3D.new()
		bark.vertex_color_use_as_albedo = true
		bark.roughness = 1.0
		bark.metallic_specular = 0.0
		bark.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		bark.albedo_texture = preload("res://assets/materials/style_sample/bark.svg")
		materials[finish] = bark
		return bark
	var leaf := ShaderMaterial.new()
	leaf.shader = preload("res://world/terrain/forest_leaf.gdshader")
	leaf.set_meta("forest_foliage", true)
	var needles := finish == Finish.NEEDLE
	leaf.set_shader_parameter("surface_texture", preload("res://assets/materials/outdoor/needles.png") if needles else preload("res://assets/materials/outdoor/leaves.png"))
	leaf.set_shader_parameter("cutout", 0.37 if needles else 0.43)
	materials[finish] = leaf
	return leaf

static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, tint: Color) -> void:
	st.set_color(tint)
	for p in [a, b, c]:
		st.set_uv(Vector2((p.x + p.z) * 4.0, p.y * 2.0))
		st.add_vertex(p)

# Tree instances are roughly four times taller than their width scale.
# Build round limb sections at that aspect, then return to mesh space.
static func _limb(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, tint: Color, sides: int) -> void:
	_tube(st, a, b, ra, rb, tint, sides, 4.0)

## The two mesh-space radius directions of a tube from a to b.
static func _frame(a: Vector3, b: Vector3, aspect: float) -> PackedVector3Array:
	var axis := ((b - a) * Vector3(1, aspect, 1)).normalized()
	var reference := Vector3.UP if absf(axis.z) > 0.99 else Vector3.FORWARD
	var tangent := axis.cross(reference).normalized()
	var side := axis.cross(tangent).normalized()
	tangent.y /= aspect
	side.y /= aspect
	return [tangent, side]

static func _tube(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, tint: Color, sides: int, aspect := 1.0) -> void:
	var frame := _frame(a, b, aspect)
	var tangent := frame[0]
	var side := frame[1]
	var length := maxf(a.distance_to(b), 0.1) * 2.0
	for i in range(sides):
		var p := tangent * cos(i * TAU / sides) + side * sin(i * TAU / sides)
		var q := tangent * cos((i + 1) * TAU / sides) + side * sin((i + 1) * TAU / sides)
		# Wrap once around the stem so grain follows the branch, even on
		# limbs pointing across the trunk's texture projection.
		var start := float(i) / sides
		var end := float(i + 1) / sides
		var ring := [a + p * ra, b + p * rb, a + q * ra, b + q * rb]
		var uv := [Vector2(start, 0), Vector2(start, length), Vector2(end, 0), Vector2(end, length)]
		st.set_color(tint)
		for index in [0, 1, 2, 2, 1, 3]:
			st.set_uv(uv[index])
			st.add_vertex(ring[index])

## A tube through every point with one shared ring per bend. The rings follow
## the path without twisting and are round at the tree instance's aspect.
## Returns the last ring.
static func _sweep(st: SurfaceTool, points: PackedVector3Array, radii: PackedFloat32Array, tint: Color, sides: int) -> PackedVector3Array:
	const ASPECT := Vector3(1, 4, 1)
	var tangent := Vector3.ZERO
	var before := PackedVector3Array()
	var along := 0.0
	st.set_color(tint)
	for i in points.size():
		var axis := Vector3.ZERO
		if i > 0: axis += ((points[i] - points[i - 1]) * ASPECT).normalized()
		if i < points.size() - 1: axis += ((points[i + 1] - points[i]) * ASPECT).normalized()
		axis = axis.normalized()
		if i == 0: tangent = axis.cross(Vector3.UP if absf(axis.z) > 0.99 else Vector3.FORWARD)
		tangent = tangent.slide(axis).normalized()
		var side := axis.cross(tangent)
		var ring := PackedVector3Array()
		for k in sides:
			var angle := k * TAU / sides
			ring.append(points[i] + (tangent * cos(angle) + side * sin(angle)) * radii[i] / ASPECT)
		if i > 0:
			var next := along + points[i].distance_to(points[i - 1]) * 2.0
			for k in sides:
				var j := (k + 1) % sides
				var corners := [before[k], ring[k], before[j], ring[j]]
				for index in [0, 1, 2, 2, 1, 3]:
					st.set_uv(Vector2(float(k + index / 2) / sides, next if index % 2 == 1 else along))
					st.add_vertex(corners[index])
			along = next
		before = ring
	return before

static func _bough(st: SurfaceTool, a: Vector3, b: Vector3, width: float, tint: Color) -> void:
	var axis := b - a
	var side := axis.normalized().cross(Vector3.UP) * width
	# Serrated perimeter and a raised spine give real shaded facets.
	var outline: Array[Vector3] = []
	for i in range(8):
		var t := float(i) / 8.0
		outline.append(a + axis * t + side * (0.48 if i % 2 == 0 else 1.0) * (1.0 - t * 0.6))
	outline.append(b)
	for i in range(7, -1, -1):
		var t := float(i) / 8.0
		outline.append(a + axis * t - side * (0.55 if i % 2 == 0 else 0.9) * (1.0 - t * 0.6))
	var spine := a.lerp(b, 0.45) + Vector3.UP * width * 0.09
	for i in range(outline.size()):
		_triangle(st, outline[i], spine, outline[(i + 1) % outline.size()], tint)

static func _twig(st: SurfaceTool, at: Vector3, vec: Vector3, tint: Color, g: RandomNumberGenerator, distant: bool, index: int) -> void:
	var side := vec.cross(Vector3.UP).normalized().rotated(vec.normalized(), g.randf_range(-1.2, 1.2)) * vec.length() * g.randf_range(0.275, 0.355)
	var variant := g.randi_range(0, 3)
	# Both levels consume identical draws so the next branch starts in the same place.
	if distant:
		if index % 3 != 1: return
		vec *= 1.33
		side *= 2.1
	for i in [0, 1, -1]:
		var u: float = 0.5 + 0.5 * i
		var v: float = absf(i)
		st.set_uv(Vector2((variant + u) * 0.25, v))
		st.set_color(tint.darkened(0.23 * (1.0 - v)))
		st.add_vertex(at + (vec * v + side * (u * 2 - 1)) * TREE_SCALE)

# Needle clusters grow from the two segments of a drooping bough.
static func _cluster(wood: SurfaceTool, st: SurfaceTool, base: Vector3, bend: Vector3, end: Vector3, axis: Vector3, reach: float, drop: float, shade: Color, idx: int, distant: bool) -> void:
	var g := RandomNumberGenerator.new()
	g.seed = 42140 + idx
	var side := axis.cross(Vector3.UP)

	var count := clampi(ceili(7.0 * reach) + 3, 5, 12)
	for n in count:
		var s := -1.0 if n % 2 else 1.0
		var t := 0.09 + 0.74 * (n + g.randf_range(0.06, 0.92)) / count
		var start := base.lerp(bend, t / 0.55) if t < 0.55 else bend.lerp(end, (t - 0.55) / 0.45)
		var facing := (axis + side * s * g.randf_range(0.50, 1.65)).normalized()
		var length := minf(0.58, reach) * g.randf_range(0.54, 1.03) * (1.17 - t * 0.65)
		if n == count - 1:
			facing = axis
			length = reach * 0.24
		var dy := g.randf_range(-0.45, 0.015) + 0.16 * (base.y - 0.4) + drop * 2
		var v := (facing + Vector3.UP * dy) * length
		var twigside := facing.cross(Vector3.UP)
		var col := shade.lightened(g.randf_range(0.0, 0.016))
		var sz := minf(length * 0.026, 0.007)
		var top := start + v * TREE_SCALE
		if not distant:
			var radius := (twigside + Vector3.UP * 0.75).normalized() * sz * TREE_SCALE
			_triangle(wood, start - radius, top, start + radius, Color("80735c"))
			_triangle(wood, start + radius, top, start - radius, Color("80735c"))
		var total := clampi(ceili(length * 11) + 2, 4, 8)
		for j in total:
			var r := (j + g.randf_range(0.15, 0.85)) / total
			var pos := start + v * r * TREE_SCALE
			var offset := (1 if j % 2 else -1) * g.randf_range(0.41, 1.24)
			var d := facing + twigside * offset + Vector3.UP * (g.randf_range(-1.3, 0.2) + dy)
			if j == total - 1:
				pos = start + v * 0.9 * TREE_SCALE
				d = facing + Vector3.UP * g.randf_range(-0.36, 0.05)
			var needle_length := minf(0.249, length * 0.85 + 0.036) * g.randf_range(0.82, 1.26)
			_twig(st, pos, d.normalized() * needle_length, col.lightened(g.randf_range(0.0, 0.019)), g, distant, j)

static func _shoot(st: SurfaceTool, start: Vector3, axis: Vector3, scale: Vector3, tint: Color, rng: RandomNumberGenerator, distant: bool, index: int) -> void:
	var side := axis.cross(Vector3.UP).normalized().rotated(axis.normalized(), rng.randf_range(-1.35, 1.35))
	var radius := side * axis.length() * rng.randf_range(0.35, 0.51)
	var variant := rng.randi_range(0, 3)
	if distant:
		if index % 3 != 0: return
		axis *= 1.18
		radius *= 1.55
	for ix in [0, 1, 2, 2, 1, 3]:
		var x: float = ix % 2
		var y: float = 1 if ix > 1 else 0
		st.set_uv(Vector2((x + variant) * 0.25, y * 0.94))
		st.set_color(tint.darkened(0.21 * (1 - y)))
		st.add_vertex(start + (axis * y + radius * (2 * x - 1)) * scale)

static func _fan(st: SurfaceTool, start: Vector3, vec: Vector3, tint: Color, rng: RandomNumberGenerator, distant: bool, bush := false) -> void:
	var scale := Vector3.ONE if bush else TREE_SCALE
	var heading := vec.normalized()
	var side := heading.cross(Vector3.UP).normalized()
	var count := 5 if bush else 7
	for k in count:
		var r := (k + rng.randf_range(0.1, 0.9)) / count
		var at := start + vec * scale * r
		var turn := (1 if k % 2 else -1) * rng.randf_range(0.68, 1.61)
		var dir := heading + side * turn + Vector3.UP * rng.randf_range(-1.11, 0.98)
		if k == count - 1: dir = heading + Vector3.UP * 0.19
		var size := rng.randf_range(0.187, 0.309) if bush else rng.randf_range(0.28, 0.426)
		_shoot(st, at, dir.normalized() * size, scale, tint.darkened(rng.randf_range(0.0, 0.23)), rng, distant, k)

static func _crown(leaf: SurfaceTool, base: Vector3, tint: Color, g: RandomNumberGenerator, wide: bool, distant: bool) -> void:
	for i in 5:
		var dir := _direction(i * SPIRAL + g.randf_range(-0.4, 0.4))
		dir.y = g.randf_range(-0.63, 1.02)
		if i == 4: dir.y = 1.8
		var v := dir.normalized() * g.randf_range(0.35, 0.60)
		if not wide: v *= Vector3(0.78, 1.26, 0.78)
		var end := base + v * TREE_SCALE
		_shoot_stem(leaf, base, end, 0.009, Color("403529"))
		_fan(leaf, base, v, tint, g, distant)

# The white strip below the four cutouts keeps these stems opaque in the same draw.
static func _shoot_stem(st: SurfaceTool, start: Vector3, end: Vector3, width: float, tint: Color) -> void:
	var v := (end - start).normalized()
	var dir := v.cross(Vector3.UP).normalized()
	var radius := (dir + v.cross(dir)).normalized() * width
	st.set_color(tint)
	for p in [start + radius, start - radius, end]:
		st.set_uv(Vector2(0.5, 0.98))
		st.add_vertex(p)
