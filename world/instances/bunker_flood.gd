class_name BunkerFlood
extends Node3D
## Still water over one whole room. A pit, when the room has one, is deep enough to
## drown in. Coordinates are room-local, with the dry floor at zero.
## Lives beside the navigation geometry so the pit's bed never bakes as walkable.

const SETTINGS = BunkerHazard.SETTINGS
const WATER := preload("res://world/poi_kit/materials/bunker/flood_water.gdshader")
const STEEL := preload("res://world/poi_kit/materials/bunker/v2/steel.tres")
## Feet this far below the floor edge are past climbing back.
const LOST_FOOTING := 0.35
const SILL := Vector2(0.10, 0.12)
const SLAB := 0.25
const CONCRETE := Color("4c4d45")
const REBAR := Color("5a3a28")

static var _surface: ShaderMaterial
var inside: Node3D
var room: PoiRoom
var room_index := 0
## Plan of the pit as (x, z). Empty in rooms that are only ankle deep.
var pit := Rect2()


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
	set_physics_process(pit.has_area())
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


## Routes avoid the pit, but a lunge or a shove can still end in it.
func _physics_process(_delta: float) -> void:
	for actor in inside.entities.get_children():
		if not actor is CharacterBody3D or actor.is_queued_for_deletion() or not swallows(to_local(actor.global_position)): continue
		if actor is BlackApparition: actor.queue_free()
		elif actor is Monster and not actor.is_dead: actor.die()


func _add_surface() -> void:
	if _surface == null:
		_surface = ShaderMaterial.new()
		_surface.shader = WATER
		var noise := FastNoiseLite.new()
		noise.seed = 907
		noise.frequency = 0.02
		noise.fractal_octaves = 4
		var film := NoiseTexture2D.new()
		film.width = 256
		film.height = 256
		film.seamless = true
		film.generate_mipmaps = true
		film.noise = noise
		_surface.set_shader_parameter("film_noise", film)
	var plane := PlaneMesh.new()
	plane.size = room.footprint
	var visual := _visual("Surface", plane, _surface, Vector3.UP * SETTINGS.flood_depth)
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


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
