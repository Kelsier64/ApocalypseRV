class_name BunkerFlood
extends Node3D
## Still water over one whole room. A pit, when the room has one, is deep enough to
## drown in. Coordinates are room-local, with the dry floor at zero.
## Lives beside the navigation geometry so the pit's bed never bakes as walkable.

const SETTINGS = BunkerHazard.SETTINGS
const WATER := preload("res://world/poi_kit/materials/bunker/flood_water.gdshader")
const AGED := preload("res://world/poi_kit/materials/bunker/aged_surface.gdshader")
const STEEL := preload("res://world/poi_kit/materials/bunker/v2/steel.tres")
## Feet this far below the floor edge are past climbing back.
const LOST_FOOTING := 0.35
const SILL := Vector2(0.10, 0.12)
const SLAB := 0.25
const CONCRETE := Color("4c4d45")
const REBAR := Color("5a3a28")
## Plan spacing of the record of where the skin was pushed aside.
const CELL := 0.075
const TREAD_RADIUS := 0.46
## Mesh spacing for the moving surface, independent of the slow film texture.
const WAVE_CELL := 0.055
const RIPPLE_SLOTS := 16
## A body this far below the floor no longer breaks the surface.
const BODY_HEIGHT := 1.75
const BUBBLE_SLOTS := 4
## Three steps fit while the first set of landing ripples fades.
const SPLASH_SLOTS := 24
const DRIP_SLOTS := 8
## Skin a falling drop punches open.
const DRIP_RADIUS := 0.17
const GRAVITY := 9.8

static var _surface: ShaderMaterial
var inside: Node3D
var room: PoiRoom
var room_index := 0
## Plan of the pit as (x, z). Empty in rooms that are only ankle deep.
var pit := Rect2()
var _water: ShaderMaterial
var _clock := 0.0
var _parted: Image
var _parted_view: ImageTexture
## Last place and time each body tore the skin, so one standing still costs little.
var _treads := {}
var _ripples := PackedVector4Array()
var _pushes := PackedVector2Array()
var _next_ripple := 0
var _bubbles := PackedVector4Array()
var _next_bubble := 0
var _spray: MultiMesh
## Room-local launch points and times. Impacts also carry the diameter.
var _drops := PackedVector3Array()
var _impacts := PackedVector4Array()
var _next_drop := 0
var _drips := PackedVector4Array()
var _next_drip := 0
var _spray_rng := RandomNumberGenerator.new()


## Call before the navigation bake. The floor gives way under the pit here.
func setup(interior: Node3D, index: int, opening: Rect2, doorways: Array, rng: RandomNumberGenerator) -> void:
	inside = interior
	room_index = index
	room = interior.rooms[index]
	pit = opening
	name = "Flood_" + str(room.name)
	transform = room.transform
	_add_surface()
	for door: PoiFurniturePlacementRules.Doorway in doorways: _add_sill(door)
	_slime_walls()
	if not pit.has_area(): return
	_open_floor()
	_add_shell()
	_add_broken_edge(rng)


func contains(local: Vector3) -> bool:
	return absf(local.x) <= room.footprint.x * 0.5 and absf(local.z) <= room.footprint.y * 0.5 \
		and local.y <= room.clear_height and local.y >= -SETTINGS.pit_depth - 0.5


func wets(local_feet: Vector3) -> bool:
	return contains(local_feet) and local_feet.y <= SETTINGS.flood_depth


func over_pit(local: Vector3, margin := 0.0) -> bool:
	return pit.has_area() and pit.grow(margin).has_point(Vector2(local.x, local.z))


## Whether something with its feet here has gone into the deep water.
func swallows(local_feet: Vector3) -> bool:
	return contains(local_feet) and over_pit(local_feet, 0.05) and local_feet.y < -LOST_FOOTING


func submerged(local: Vector3) -> bool:
	return contains(local) and over_pit(local, 0.05) and local.y < SETTINGS.flood_depth


## Room-local space nothing may be placed in.
func pit_clearance(margin: float) -> AABB:
	var area := pit.grow(margin)
	return AABB(Vector3(area.position.x, -0.1, area.position.y), Vector3(area.size.x, 2.1, area.size.y))


func _physics_process(delta: float) -> void:
	_clock += delta
	for actor in inside.get_children() + inside.entities.get_children():
		if not actor is CharacterBody3D or actor.is_queued_for_deletion(): continue
		var is_player: bool = actor.has_method("feet_position")
		var feet := to_local(actor.feet_position() if is_player else actor.global_position)
		if not contains(feet): continue
		if feet.y <= SETTINGS.flood_depth and feet.y > -BODY_HEIGHT: _tread(actor, feet)
		# Routes avoid the pit, but a lunge or a shove can still end in it.
		if swallows(feet):
			if actor is BlackApparition: actor.queue_free()
			elif actor is Overprint: actor.drown()
			elif actor is Monster and not actor.is_dead: actor.die()
	_water.set_shader_parameter("clock", _clock)
	if _spray != null and _spray.visible_instance_count > 0: _move_drops()


## How far the skin is pushed aside here: 1 is freshly torn, 0 has closed.
func parting(local: Vector3) -> float:
	var cell := _cell(Vector2(local.x, local.z))
	if not Rect2i(Vector2i.ZERO, _parted.get_size()).has_point(cell): return 0.0
	return clampf(1.0 - (_clock - _parted.get_pixelv(cell).r) / SETTINGS.skin_close_seconds, 0.0, 1.0)


func _tread(actor: Node3D, feet: Vector3) -> void:
	var at := Vector2(feet.x, feet.z)
	var last: Vector3 = _treads.get(actor.get_instance_id(), Vector3(INF, INF, -INF))
	var travel := at.distance_to(Vector2(last.x, last.y))
	if travel < TREAD_RADIUS and _clock - last.z < 0.35: return
	_treads[actor.get_instance_id()] = Vector3(at.x, at.y, _clock)
	# Shins drag small scraps aside between steps. Standing still keeps the
	# opening but sends no more waves.
	_part(at, TREAD_RADIUS * (1.25 if swallows(feet) else 0.69))
	if not is_finite(travel):
		_ripple(at, 1.0)
	elif travel >= TREAD_RADIUS:
		_ripple(at, 0.32)


## The boot landing pushes a wider hole and a stronger wave than the drag. boot is
## where it lands and outward points to its side of the body, both in world space.
func footfall(boot: Vector3, outward: Vector3, velocity: Vector3) -> void:
	var local := to_local(boot)
	var motion := global_basis.inverse() * velocity
	var push := Vector2(motion.x, motion.z)
	var at := Vector2(local.x, local.z)
	# Test the outer edge before the boot widens the gap between the shins.
	var offset := global_basis.inverse() * outward
	var out := Vector2(offset.x, offset.z).normalized()
	var edge := at + out * TREAD_RADIUS * 0.45
	_trap_air(edge, 0.021)
	_trap_air(edge + out.orthogonal() * 0.054, 0.013)
	_part(at, TREAD_RADIUS)
	_ripple(at, 1.0, push)
	if push.length() > 0.8: _kick_water(at, push, out)


func _add_spray() -> void:
	var drop := SphereMesh.new()
	drop.radial_segments = 8
	drop.rings = 4
	drop.material = BunkerDrip.wet_material()
	_spray = MultiMesh.new()
	_spray.transform_format = MultiMesh.TRANSFORM_3D
	_spray.mesh = drop
	_spray.instance_count = SPLASH_SLOTS
	_spray.visible_instance_count = 0
	var spray := MultiMeshInstance3D.new()
	spray.name = "Spray"
	spray.multimesh = _spray
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spray.position.y = SETTINGS.flood_depth
	add_child(spray)
	_drops.resize(SPLASH_SLOTS)
	_impacts.resize(SPLASH_SLOTS)
	_spray_rng.seed = room_index


## A few drops leave the toe in a fan. Store the landing once so the mesh
## and the secondary ring agree, even when the player turns mid-stride.
func _kick_water(at: Vector2, push: Vector2, out: Vector2) -> void:
	if _spray == null: _add_spray()
	var speed := minf(push.length(), 3.6)
	var toe := at + push.normalized() * 0.18
	for i in ceili(speed * 2.2):
		var flight := _spray_rng.randf_range(0.30, 0.46) * sqrt(speed / 3.1)
		var kick := push.normalized().rotated(_spray_rng.randf_range(-0.41, 0.41))
		var hit := toe + (kick * _spray_rng.randf_range(1.68, 2.43) + out * 0.17) * speed * flight
		if not contains(Vector3(hit.x, 0, hit.y)): continue
		_drops[_next_drop] = Vector3(toe.x, toe.y, _clock)
		_impacts[_next_drop] = Vector4(hit.x, hit.y, _clock + flight, _spray_rng.randf_range(0.008, 0.021))
		_next_drop = (_next_drop + 1) % SPLASH_SLOTS
	_water.set_shader_parameter("impacts", _impacts)
	_water.set_shader_parameter("last_kick", _clock)
	_move_drops()


func _move_drops() -> void:
	var visible_drops := 0
	for i in _drops.size():
		var hit := _impacts[i]
		if hit.z <= _clock: continue
		var start := _drops[i]
		_spray.set_instance_transform(visible_drops, _drop_pose(start, hit, _clock))
		visible_drops += 1
	_spray.visible_instance_count = visible_drops


static func _drop_pose(start: Vector3, hit: Vector4, time: float) -> Transform3D:
	var flight := hit.z - start.z
	var left := hit.z - time
	var age := time - start.z
	var pos := Vector2(start.x, start.y).lerp(Vector2(hit.x, hit.y), age / flight)
	var height := GRAVITY * 0.5 * age * left
	var direction := Vector3(hit.x - start.x, GRAVITY * (left - age) * 0.5 * flight, hit.y - start.y)
	var axes := Basis.looking_at(direction).scaled_local(Vector3(1.0, 1.0, 1.9) * hit.w)
	return Transform3D(axes, Vector3(pos.x, height, pos.y))


## A drop from a leak lands at this global point. Its rings cross the room and its hole in the skin stays open.
func drip(point: Vector3, strength: float) -> void:
	var local := to_local(point)
	var at := Vector2(local.x, local.z)
	_drips[_next_drip] = Vector4(at.x, at.y, _clock, strength)
	_next_drip = (_next_drip + 1) % DRIP_SLOTS
	_water.set_shader_parameter("drips", _drips)
	_part(at, DRIP_RADIUS)


## Water falls all over this room, from 0 to 1. It rings everywhere and beats the skin apart.
func rain(amount: float) -> void:
	_water.set_shader_parameter("rain", amount)


func _trap_air(at: Vector2, radius: float) -> void:
	var point := Vector3(at.x, 0, at.y)
	if not contains(point) or parting(point) > 0.2: return
	_bubbles[_next_bubble] = Vector4(at.x, at.y, _clock, radius)
	_next_bubble = (_next_bubble + 1) % BUBBLE_SLOTS
	_water.set_shader_parameter("bubbles", _bubbles)


func _ripple(at: Vector2, strength: float, push := Vector2.ZERO) -> void:
	_ripples[_next_ripple] = Vector4(at.x, at.y, _clock, strength)
	_pushes[_next_ripple] = push
	_next_ripple = (_next_ripple + 1) % RIPPLE_SLOTS
	_water.set_shader_parameter("ripples", _ripples)
	_water.set_shader_parameter("pushes", _pushes)


## Tear the skin around a point. The rim is recorded as older, so it closes first.
func _part(at: Vector2, radius: float) -> void:
	var bounds := Rect2i(Vector2i.ZERO, _parted.get_size())
	var from := _cell(at - Vector2.ONE * radius)
	var to := _cell(at + Vector2.ONE * radius)
	for y in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			var cell := Vector2i(x, y)
			if not bounds.has_point(cell): continue
			var spread := at.distance_squared_to((Vector2(cell) + Vector2.ONE * 0.5) * _step() - room.footprint * 0.5) / (radius * radius)
			var opened: float = _clock - SETTINGS.skin_close_seconds * spread
			if opened > _parted.get_pixelv(cell).r: _parted.set_pixelv(cell, Color(opened, 0, 0))
	_parted_view.update(_parted)


func _cell(at: Vector2) -> Vector2i:
	return Vector2i(((at + room.footprint * 0.5) / _step()).floor())


func _step() -> Vector2:
	return room.footprint / Vector2(_parted.get_size())


func _add_surface() -> void:
	if _surface == null:
		_surface = ShaderMaterial.new()
		_surface.shader = WATER
		var film := FastNoiseLite.new()
		film.seed = 907
		film.frequency = 0.02
		film.fractal_octaves = 4
		_surface.set_shader_parameter("film_noise", _tiling(film, 256))
		var folds := FastNoiseLite.new()
		folds.seed = 411
		folds.frequency = 0.022
		folds.fractal_type = FastNoiseLite.FRACTAL_RIDGED
		folds.fractal_octaves = 2
		_surface.set_shader_parameter("fold_noise", _tiling(folds, 512))
		var cells := FastNoiseLite.new()
		cells.seed = 58
		cells.noise_type = FastNoiseLite.TYPE_CELLULAR
		cells.frequency = 0.05
		cells.fractal_type = FastNoiseLite.FRACTAL_NONE
		cells.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		_surface.set_shader_parameter("cell_noise", _tiling(cells, 512))
	_parted = Image.create_empty(ceili(room.footprint.x / CELL), ceili(room.footprint.y / CELL), false, Image.FORMAT_RF)
	_parted.fill(Color(-1000.0, 0, 0))
	_parted_view = ImageTexture.create_from_image(_parted)
	_bubbles.resize(BUBBLE_SLOTS)
	_ripples.resize(RIPPLE_SLOTS)
	_drips.resize(DRIP_SLOTS)
	_pushes.resize(RIPPLE_SLOTS)
	_water = _surface.duplicate()
	_water.set_shader_parameter("parted", _parted_view)
	_water.set_shader_parameter("room_size", room.footprint)
	_water.set_shader_parameter("close_seconds", SETTINGS.skin_close_seconds)
	_water.set_shader_parameter("bubbles", _bubbles)
	_water.set_shader_parameter("ripples", _ripples)
	_water.set_shader_parameter("drips", _drips)
	var plane := PlaneMesh.new()
	plane.size = room.footprint
	plane.subdivide_width = ceili(plane.size.x / WAVE_CELL) - 1
	plane.subdivide_depth = ceili(plane.size.y / WAVE_CELL) - 1
	var visual := _visual("Surface", plane, _water, Vector3.UP * SETTINGS.flood_depth)
	visual.extra_cull_margin = SETTINGS.flood_depth
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _tiling(noise: FastNoiseLite, side: int) -> NoiseTexture2D:
	var texture := NoiseTexture2D.new()
	texture.width = side
	texture.height = side
	texture.seamless = true
	texture.generate_mipmaps = true
	texture.noise = noise
	return texture


## Slime and old waterlines on this room's own wall finish.
func _slime_walls() -> void:
	for mesh in room.get_node("Visuals").get_children():
		if not mesh is MeshInstance3D: continue
		var finish := mesh.material_override as ShaderMaterial
		if finish != null and finish.shader == AGED: finish.set_shader_parameter("tide", SETTINGS.tide_height)


## A steel lip holds the water at each opening. It has no collision, so walking
## and navigation stay as they were.
func _add_sill(door: PoiFurniturePlacementRules.Doorway) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(door.opening.x, SILL.x, SILL.y)
	var visual := _visual("Sill_" + door.id, box, STEEL)
	visual.transform = door.pose * Transform3D(Basis.IDENTITY, Vector3(0, SILL.x * 0.5, SILL.y * 0.5))


## Swap the room's floor slab for four strips around the opening.
func _open_floor() -> void:
	var visual := room.get_node("Visuals/Floor1") as MeshInstance3D
	var body := room.get_node("Collision/Floor1") as StaticBody3D
	var size: Vector3 = visual.mesh.size
	var slab := Rect2(visual.position.x - size.x * 0.5, visual.position.z - size.z * 0.5, size.x, size.z)
	var strips := [
		Rect2(slab.position, Vector2(pit.position.x - slab.position.x, slab.size.y)),
		Rect2(pit.end.x, slab.position.y, slab.end.x - pit.end.x, slab.size.y),
		Rect2(pit.position.x, slab.position.y, pit.size.x, pit.position.y - slab.position.y),
		Rect2(pit.position.x, pit.end.y, pit.size.x, slab.end.y - pit.end.y),
	]
	for i in strips.size():
		var strip: Rect2 = strips[i]
		var centre := Vector3(strip.get_center().x, visual.position.y, strip.get_center().y)
		var piece := MeshInstance3D.new()
		piece.name = "FloorStrip%d" % i
		piece.mesh = BoxMesh.new()
		piece.mesh.size = Vector3(strip.size.x, size.y, strip.size.y)
		piece.material_override = visual.material_override
		piece.position = centre
		visual.get_parent().add_child(piece)
		var support := StaticBody3D.new()
		support.name = piece.name
		support.collision_layer = body.collision_layer
		support.collision_mask = body.collision_mask
		support.position = centre
		support.add_child(_box_shape(piece.mesh.size))
		body.get_parent().add_child(support)
	visual.free()
	body.free()


func _add_shell() -> void:
	const THICKNESS := 0.2
	var depth: float = SETTINGS.pit_depth
	var middle := Vector3(pit.get_center().x, -(depth + SLAB) * 0.5, pit.get_center().y)
	var tall := depth - SLAB
	var boxes := [
		[Vector3(pit.size.x + THICKNESS * 2, THICKNESS, pit.size.y + THICKNESS * 2), Vector3(middle.x, -depth - THICKNESS * 0.5, middle.z)],
		[Vector3(THICKNESS, tall, pit.size.y), Vector3(pit.position.x - THICKNESS * 0.5, middle.y, middle.z)],
		[Vector3(THICKNESS, tall, pit.size.y), Vector3(pit.end.x + THICKNESS * 0.5, middle.y, middle.z)],
		[Vector3(pit.size.x, tall, THICKNESS), Vector3(middle.x, middle.y, pit.position.y - THICKNESS * 0.5)],
		[Vector3(pit.size.x, tall, THICKNESS), Vector3(middle.x, middle.y, pit.end.y + THICKNESS * 0.5)],
	]
	var body := StaticBody3D.new()
	body.name = "Pit"
	add_child(body)
	var parts := PropMesh.new()
	for box: Array in boxes:
		var shape := _box_shape(box[0])
		shape.position = box[1]
		body.add_child(shape)
		parts.box(box[0], Transform3D(Basis.IDENTITY, box[1]), CONCRETE.darkened(0.35))
	_visual("PitShell", parts.st.commit(), PropMesh.material())


## Lumps of slab and bent reinforcement around the hole, just under the surface.
func _add_broken_edge(rng: RandomNumberGenerator) -> void:
	var parts := PropMesh.new()
	for axis in 2:
		for side: float in [0.0, 1.0]:
			var along := 0.0
			while along < pit.size[axis]:
				var width := rng.randf_range(0.16, 0.42)
				var reach := rng.randf_range(0.03, 0.17)
				var at := Vector2.ZERO
				at[axis] = pit.position[axis] + minf(along + width * 0.5, pit.size[axis])
				var across := 1 - axis
				at[across] = pit.position[across] + side * pit.size[across] + (0.5 - side) * reach
				var bulk := Vector3(width, 0.2, reach + 0.06) if axis == 0 else Vector3(reach + 0.06, 0.2, width)
				parts.jagged(bulk, Transform3D(Basis.IDENTITY, Vector3(at.x, -0.135, at.y)), CONCRETE.darkened(0.2), rng, 0.12)
				if rng.randf() < 0.4:
					var inward := Vector3.ZERO
					inward[0 if across == 0 else 2] = 1.0 if side == 0.0 else -1.0
					var root := Vector3(at.x, -0.1, at.y)
					parts.limb(root, root + inward * rng.randf_range(0.16, 0.34) + Vector3.DOWN * rng.randf_range(0.03, 0.2), 0.009, 0.007, REBAR, 5)
				along += width
	_visual("BrokenEdge", parts.st.commit(), PropMesh.material())


func _visual(title: String, mesh: Mesh, material: Material, at := Vector3.ZERO) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = title
	visual.mesh = mesh
	visual.material_override = material
	visual.position = at
	add_child(visual)
	return visual


static func _box_shape(size: Vector3) -> CollisionShape3D:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	return shape
