class_name StrikeCrater
extends Node3D
## The ground after a strike, built from a seed: a torn ring, soot, and pieces of road and rocket.
## Nothing here collides and the terrain keeps its shape.

const PIECES := preload("res://assets/models/dispatch_network/strike_debris.glb")
const GROUND := preload("res://assets/materials/industrial/forest_floor.png")
const ROAD := Vector3(0.084, 0.083, 0.078)
const EARTH := Vector3(0.12, 0.115, 0.075)
const SAND := Vector3(0.22, 0.2, 0.145)
const MOUTH := 1.95 ## Radius of the drawn hole.
const CREST := 2.45
const REACH := 3.7
const RIM := 0.27
const SOOT := 7.5
const SPOKES := 64
const RINGS: Array[float] = [0.0, 0.7, 1.35, 1.95, 2.12, 2.28, 2.45, 2.62, 2.8, 3.0, 3.2, 3.45, 3.7]
## name, count on a road, count on open ground, nearest and farthest metres from the middle
const SCATTER := [
	["SlabA", 5, 0, 2.2, 3.3], ["SlabB", 9, 0, 2.2, 4.4], ["SlabC", 14, 0, 2.3, 6.2],
	["ClodA", 9, 20, 2.1, 4.6], ["ClodB", 20, 42, 2.1, 7.0], ["ClodC", 46, 14, 2.2, 10.0],
	["ShardA", 2, 2, 2.6, 7.0], ["ShardB", 3, 3, 2.4, 9.0], ["ShardC", 6, 6, 2.6, 12.0], ["Fin", 2, 2, 3.0, 9.0], ["Nozzle", 1, 1, 1.0, 5.0]]

var flight := 0.0 ## Seconds until the last piece has landed.
var _ground: Callable
var _size := 1.0
var _phase := 0.0
var _batches: Array[Dictionary] = []


## `ground` takes world x and z and returns [height, normal]. A dud only breaks the surface.
func build(world_seed: int, at: Vector2, on_road: bool, dud: bool, ground: Callable) -> void:
	_ground = ground
	_size = 0.30 if dud else 1.0
	var dice := RandomNumberGenerator.new()
	dice.seed = world_seed
	_phase = dice.randf() * 100.0
	var middle: Array = ground.call(at.x, at.y)
	var up: Vector3 = middle[1]
	var side := up.cross(Vector3(0, 0, 1)).normalized()
	transform = Transform3D(Basis(side, up, side.cross(up)), Vector3(at.x, middle[0], at.y))
	var ring := ShaderMaterial.new()
	ring.shader = preload("res://assets/models/dispatch_network/crater.gdshader")
	for value: Array in [["mouth", MOUTH * _size], ["depth", 0.2 if dud else 0.75], ["reach", REACH * _size], ["char_amount", 0.25 if dud else 1.0],
		["cover", ROAD if on_road else EARTH], ["ground_texture", GROUND]]: ring.set_shader_parameter(value[0], value[1])
	var bank := _surface("Ring", RINGS.map(func(r: float): return r * _size), ring, true)
	bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # Its low ridge would only outline the hem.
	var soot := ShaderMaterial.new()
	soot.shader = preload("res://assets/models/dispatch_network/scorch.gdshader")
	for value: Array in [["inner", 0.5 if dud else 2.4], ["outer", 2.8 if dud else SOOT], ["soot", 0.0 if dud else 1.0], ["cracks", 1.0 if on_road else 0.0],
		["pattern", fmod(_phase, 7.0)], ["ground_texture", GROUND]]: soot.set_shader_parameter(value[0], value[1])
	var steps: Array = []
	for i in 21: steps.append(lerpf(0.78 if dud else 2.6, 2.8 if dud else SOOT, i / 20.0))
	_surface("Soot", steps, soot, false).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scatter(dice, on_road, dud)
	settle()


## Height of the torn ring over the ground, in local metres.
func rim(x: float, z: float) -> float:
	var r := Vector2(x, z).length() / _size
	var turn := atan2(z, x)
	var lumps := 0.5 + 0.28 * sin(turn * 3.0 + _phase) + 0.22 * sin(turn * 7.0 - _phase * 1.7)
	var crest := RIM * lerpf(0.55, 1.25, lumps) * lerpf(1.0, _size, 0.75)
	if r <= MOUTH: return 0.03
	if r <= CREST: return lerpf(0.03, crest, smoothstep(MOUTH, CREST, r))
	return lerpf(crest, -0.07, pow(clampf((r - CREST) / (REACH - CREST), 0.0, 1.0), 0.75))


## Terrain under a local point, in local metres.
func _level(x: float, z: float) -> float:
	var world := transform * Vector3(x, 0, z)
	return (transform.affine_inverse() * Vector3(world.x, _ground.call(world.x, world.z)[0], world.z)).y


func _surface(title: String, rings: Array, material: Material, torn: bool) -> MeshInstance3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in rings.size():
		for spoke in SPOKES:
			var turn := TAU * spoke / SPOKES
			var r: float = rings[ring]
			if torn and ring > 3: r *= 1.0 + 0.055 * sin(turn * 5.0 + _phase * 2.0) + 0.035 * sin(turn * 11.0 + _phase)
			var x := cos(turn) * r
			var z := sin(turn) * r
			var y := _level(x, z) + 0.02
			if torn:
				y = _level(x, z) + rim(x, z)
				if ring > 4 and ring < rings.size() - 1: y += 0.045 * _size * sin(spoke * 12.9898 + ring * 78.233 + _phase)
			tool.add_vertex(Vector3(x, y, z))
	for ring in rings.size() - 1:
		for spoke in SPOKES:
			var a := ring * SPOKES + spoke
			var b := ring * SPOKES + (spoke + 1) % SPOKES
			for index: int in [a, a + SPOKES, b, b, a + SPOKES, b + SPOKES]: tool.add_index(index)
	tool.generate_normals()
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = tool.commit()
	node.material_override = material
	add_child(node)
	return node


func _scatter(dice: RandomNumberGenerator, on_road: bool, dud: bool) -> void:
	var tray := PIECES.instantiate()
	for row: Array in SCATTER:
		if dud and not row[0] in ["SlabC", "ClodB", "ClodC"]: continue
		var amount: int = row[1] if on_road else row[2]
		if dud: amount = ceili(amount * 0.3)
		if amount == 0: continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = (tray.find_child(row[0]) as MeshInstance3D).mesh
		batch.instance_count = amount
		var node := MultiMeshInstance3D.new()
		node.name = row[0]
		node.multimesh = batch
		node.custom_aabb = AABB(Vector3(-14, -4, -14), Vector3(28, 24, 28))
		add_child(node)
		var rests: Array[Transform3D] = []
		var times: Array[float] = []
		for i in amount:
			# Most pieces drop close to the ring.
			var away: float = lerpf(row[3], row[4], pow(dice.randf(), 1.9)) * (0.34 if dud else 1.0)
			var turn := dice.randf() * TAU
			var x := cos(turn) * away
			var z := sin(turn) * away
			var on_ring := away < REACH * _size
			var y := _level(x, z) + (rim(x, z) if on_ring else 0.0)
			var basis := Basis(Vector3.UP, dice.randf() * TAU)
			# Pieces on the ring lean away from the blast, the rest lie nearly flat.
			var lean := dice.randf_range(0.25, 0.9) if on_ring and row[0].begins_with("Slab") else dice.randf_range(-0.12, 0.12)
			basis = Basis(Vector3(-sin(turn), 0, cos(turn)), lean) * basis
			if row[0] == "Nozzle": basis = basis.orthonormalized()
			basis = basis.scaled(Vector3.ONE * dice.randf_range(0.75, 1.2) * (0.6 if dud else 1.0))
			rests.append(Transform3D(basis, Vector3(x, y - 0.015, z)))
			times.append(0.45 + away * 0.11 + dice.randf() * 0.55)
			flight = maxf(flight, times[-1])
		_batches.append({"mesh": batch, "rests": rests, "times": times})
	tray.free()


## The pieces in the air, `time` seconds after the hit.
func throw(time: float) -> void:
	for batch in _batches:
		for i: int in batch.rests.size():
			var rest: Transform3D = batch.rests[i]
			var total: float = batch.times[i]
			var part := clampf(time / total, 0.0, 1.0)
			var at := rest.origin * part + Vector3.UP * (4.9 * total * total * part * (1.0 - part))
			var spin := Basis(Vector3(sin(i * 2.4), 0.3, cos(i * 1.7)).normalized(), (1.0 - part) * total * 9.0)
			batch.mesh.set_instance_transform(i, Transform3D(spin * rest.basis, at))


## Years of rain: most of the soot is gone and the pieces have weathered away or sunk in.
func weather(bare: bool) -> void:
	if bare: (($Ring as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("cover", SAND)
	(($Ring as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("char_amount", 0.35)
	(($Soot as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("soot", 0.3)
	for batch in _batches: batch.mesh.visible_instance_count = ceili(batch.mesh.instance_count * 0.4)


func settle() -> void:
	throw(INF)
