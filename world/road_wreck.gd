class_name RoadWreck
extends RigidBody3D
## A dead vehicle on a road. It sleeps until the RV leans on it or a winch pulls
## it, then slides like any heavy body: flat tyres and bare metal, no rolling.
enum Kind { CAR, TRACTOR }
enum Lie { WHEELS, ROOF, SIDE }
const SCENES: Array[String] = ["res://assets/models/wreck_car/wreck_car.tscn", "res://assets/models/field_tractor/field_tractor.glb"]
const MASS: Array[float] = [1200.0, 1400.0]
## Dragging force per newton of weight. Low enough for first gear to shift one on a level road.
const FRICTION := 0.32
## Model outline on the ground: width across and length along the vehicle.
const OUTLINE: Array[Vector2] = [Vector2(2.44, 4.73), Vector2(1.78, 2.91)]
const HEIGHT: Array[float] = [2.0, 1.79]
## Metres a wreck has to travel before the world remembers its new place.
const MOVED := 0.5
const CHAR := Color(0.085, 0.075, 0.07)
static var _burnt: Dictionary[Material, StandardMaterial3D] = {}
static var _tinted: Dictionary[Color, StandardMaterial3D] = {}

var id := ""
var _placed := Transform3D.IDENTITY
var _held := Transform3D.IDENTITY
var _pulled := -10
var _sliding := false
var _field: WorldField

## Entries come from OpenRoadside. A missing look means a plain car on its wheels.
static func create(entry: Dictionary, field: WorldField = null) -> RoadWreck:
	var wreck := RoadWreck.new()
	var kind: Kind = entry.get("kind", Kind.CAR)
	wreck.name = "RoadWreck"
	wreck.id = entry.get("id", "")
	wreck._field = field
	wreck.mass = MASS[kind]
	# Sunk into the ground. Nothing shifts it.
	wreck.freeze = entry.get("stuck", false)
	wreck.physics_material_override = PhysicsMaterial.new()
	wreck.physics_material_override.friction = FRICTION
	wreck.max_contacts_reported = 16
	wreck.add_to_group(RecoveryWinch.ANCHORS)
	var lie := lying(entry.get("lie", Lie.WHEELS), kind)
	var model: Node3D = load(SCENES[kind]).instantiate()
	model.transform = lie
	wreck.add_child(model)
	_dress(model, entry.get("burnt", false), entry.get("tint", Color.WHITE))
	if kind == Kind.CAR:
		wreck._box(Vector3(2.2, 0.8, 4.6), lie * Vector3(0, 0.75, 0), lie.basis)
		wreck._box(Vector3(1.7, 0.94, 2.0), lie * Vector3(0, 1.5, -0.2), lie.basis)
		for x: float in [-0.68, 0.68]:
			for z: float in [-1.45, 1.45]: wreck._wheel(0.42, lie * Vector3(x, 0.42, z))
	else:
		wreck._box(Vector3(0.95, 1.4, 2.7), lie * Vector3(0, 1.0, 0), lie.basis)
		wreck._box(Vector3(1.72, 0.9, 1.05), lie * Vector3(0, 0.8, -0.85), lie.basis)
		for x: float in [-0.55, 0.55]:
			for z: float in [-0.95, 1.08]: wreck._wheel(0.32, lie * Vector3(x, 0.32, z))
	wreck.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	wreck.center_of_mass = lie * Vector3(0, HEIGHT[kind] * 0.35, 0)
	return wreck

## Where the upright model goes inside the body, so its origin stays on the ground under its middle.
static func lying(lie: Lie, kind: Kind) -> Transform3D:
	match lie:
		Lie.ROOF: return Transform3D(Basis(Vector3.BACK, PI), Vector3.UP * (HEIGHT[kind] - 0.03))
		Lie.SIDE: return Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(HEIGHT[kind] * 0.5, OUTLINE[kind].x * 0.5 - 0.12, 0))
	return Transform3D.IDENTITY

## Width and length on the ground.
static func outline(kind: Kind, lie: Lie) -> Vector2:
	return Vector2(HEIGHT[kind], OUTLINE[kind].y) if lie == Lie.SIDE else OUTLINE[kind]

func _box(size: Vector3, at: Vector3, turn: Basis) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	shape.transform = Transform3D(turn, at)
	add_child(shape)

func _wheel(radius: float, at: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	shape.shape.radius = radius
	shape.position = at
	add_child(shape)

static func _dress(model: Node3D, burnt: bool, tint: Color) -> void:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var source := mesh.get_active_material(0)
		if burnt:
			# The fire took the windows first.
			mesh.visible = str(mesh.name) != "Glass"
			mesh.material_override = _charred(source)
		elif tint != Color.WHITE and source is StandardMaterial3D and source.resource_name == "RoadsidePaint":
			if not _tinted.has(tint):
				_tinted[tint] = source.duplicate()
				_tinted[tint].albedo_color *= tint
			mesh.material_override = _tinted[tint]

static func _charred(source: Material) -> StandardMaterial3D:
	if not _burnt.has(source):
		var material: StandardMaterial3D = source.duplicate() if source is StandardMaterial3D else StandardMaterial3D.new()
		material.albedo_color = CHAR
		material.metallic = 0.0
		material.roughness = 1.0
		material.emission_enabled = false
		_burnt[source] = material
	return _burnt[source]

## Call once inside the tree. Nothing holds a wreck up while its tile builds, so it starts asleep.
func settle(pose: Transform3D) -> void:
	_placed = pose
	if _field != null and _field.moved_wrecks.has(id): pose = _field.moved_wrecks[id]
	global_transform = pose
	# A pending transform would wake the body again.
	force_update_transform()
	_held = pose
	sleeping = true
	sleeping_state_changed.connect(_on_rest)

## A winch line. The force is in newtons at a world point, for one physics step.
func pull(force: Vector3, at: Vector3) -> void:
	_pulled = Engine.get_physics_frames()
	sleeping = false
	apply_force(force, at - global_position)

## A walking body moves like an unstoppable object, so without this anyone could nudge a car
## off the road by walking into it. Only vehicles and winches shift a wreck.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var nudged := false
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i)
		if other is CharacterBody3D: nudged = true
		elif other is RigidBody3D and (not other is RoadWreck or other.linear_velocity.length() > 0.05):
			nudged = false
			break
	if nudged and not _sliding and Engine.get_physics_frames() - _pulled > 2:
		state.transform = _held
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		return
	_held = state.transform
	_sliding = state.linear_velocity.length() > 0.3

func _on_rest() -> void:
	if not sleeping or not _remember(): return
	var chunk := get_parent() as ChunkGenerator
	if chunk != null: chunk.request_navigation_rebuild()

## Keeps a cleared road clear for the rest of the session. Checkpoints put wrecks back.
func _remember() -> bool:
	if _field == null or id.is_empty(): return false
	var last: Transform3D = _field.moved_wrecks.get(id, _placed)
	if last.origin.distance_to(global_position) < MOVED: return false
	_field.moved_wrecks[id] = global_transform
	return true

func _exit_tree() -> void:
	if is_inside_tree(): _remember()
