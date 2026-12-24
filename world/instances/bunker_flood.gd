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
const BUBBLE := preload("res://assets/audio/events/ambience/mire_bubble.tres")
## Plan spacing of the record of where the skin was pushed aside.
const CELL := 0.075
const TREAD_RADIUS := 0.32
const RIPPLE_SLOTS := 8
## A body this far below the floor no longer breaks the surface.
const BODY_HEIGHT := 1.75
const BUBBLE_SLOTS := 4
const BUBBLE_SECONDS := 1.3
## Bubbles only rise this close to the player.
const BUBBLE_REACH := 5.0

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
var _next_ripple := 0
var _bubbles := PackedVector4Array()
var _next_bubble := 0.0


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
		if is_player: _bubble_up(feet, delta)
		if not contains(feet): continue
		if feet.y <= SETTINGS.flood_depth and feet.y > -BODY_HEIGHT: _tread(actor, feet)
		# Routes avoid the pit, but a lunge or a shove can still end in it.
		if swallows(feet):
			if actor is BlackApparition: actor.queue_free()
			elif actor is Monster and not actor.is_dead: actor.die()
	_water.set_shader_parameter("clock", _clock)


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
	_part(at, TREAD_RADIUS * (1.8 if swallows(feet) else 0.65))
	if not is_finite(travel):
		_ripple(at, 1.0)
	elif travel >= TREAD_RADIUS:
		_ripple(at, 0.24)


## The boot landing pushes a wider hole and a stronger wave than the drag.
func footfall(world_point: Vector3) -> void:
	var local := to_local(world_point)
	var at := Vector2(local.x, local.z)
	_part(at, TREAD_RADIUS)
	_ripple(at, 1.0)


func _ripple(at: Vector2, strength: float) -> void:
	_ripples[_next_ripple] = Vector4(at.x, at.y, _clock, strength)
	_next_ripple = (_next_ripple + 1) % RIPPLE_SLOTS
	_water.set_shader_parameter("ripples", _ripples)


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


## Gas from the rot below. It rises anywhere in the room, over a pit or not.
func _bubble_up(listener: Vector3, delta: float) -> void:
	var changed := false
	for i in BUBBLE_SLOTS:
		var bubble := _bubbles[i]
		if bubble.w <= 0.0: continue
		bubble.z += delta / BUBBLE_SECONDS
		if bubble.z >= 1.0:
			var at := Vector2(bubble.x, bubble.y)
			_part(at, maxf(bubble.w * 1.7, CELL * 1.5))
			_ripple(at, bubble.w * 6.0)
			get_node("/root/Sfx").play(BUBBLE, self, Vector3(bubble.x, SETTINGS.flood_depth, bubble.y))
			bubble.w = 0.0
		_bubbles[i] = bubble
		changed = true
	_next_bubble -= delta
	if _next_bubble <= 0.0:
		_next_bubble = randf_range(SETTINGS.bubble_interval.x, SETTINGS.bubble_interval.y)
		var spot := Vector2(listener.x, listener.z) + Vector2.from_angle(randf() * TAU) * randf_range(0.8, BUBBLE_REACH)
		var free := -1
		for i in BUBBLE_SLOTS:
			if _bubbles[i].w <= 0.0: free = i
		if free >= 0 and contains(Vector3(spot.x, 0, spot.y)) and absf(listener.y) < room.clear_height:
			_bubbles[free] = Vector4(spot.x, spot.y, 0.0, randf_range(0.035, 0.10))
			changed = true
	if changed: _water.set_shader_parameter("bubbles", _bubbles)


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
	_water = _surface.duplicate()
	_water.set_shader_parameter("parted", _parted_view)
	_water.set_shader_parameter("room_size", room.footprint)
	_water.set_shader_parameter("close_seconds", SETTINGS.skin_close_seconds)
	_water.set_shader_parameter("bubbles", _bubbles)
	_water.set_shader_parameter("ripples", _ripples)
	var plane := PlaneMesh.new()
	plane.size = room.footprint
	var visual := _visual("Surface", plane, _water, Vector3.UP * SETTINGS.flood_depth)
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
