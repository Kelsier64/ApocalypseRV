class_name MineField
extends Node3D
## One tile's land mines. A foot, a tire, a monster or something thrown on a fuse
## sets a mine off, once for the life of the world. Every mine shows: bare raked
## earth with the rusted plate and prongs standing out of it.

const TREAD := 0.42 ## Metres from the middle that count as stepping on it.
const TIRE := 0.5
const HIGH := 0.5 ## Nothing this far above the fuse touches it.
const LONGEST := 8.0 ## From an RV's middle to its farthest tire, with room to spare.
const THROWN := 1.2 ## Slowest item, in m/s, that knocks a fuse over. One that only lies there does not.
const RADIUS := 4.0
const PLAYER_DAMAGE := 60.0
const SHELL_DAMAGE := 55.0
const ENGINE_DAMAGE := 25.0
const MONSTER_DAMAGE := 80.0
const CAUSE := "land mine"

var field: WorldField
var mines: Array[Dictionary] = [] ## {"id", "pose"} of those still armed.
var _models: Dictionary[String, Node3D] = {}
var _area := AABB()
var _wheels := {} ## Last contact point of each tire, by vehicle and slot.
static var _meshes := {}


static func build(chunk: ChunkGenerator, planned: Array) -> void:
	if planned.is_empty(): return
	var result := MineField.new()
	result.name = "MineField"
	result.field = chunk.field
	for item: Dictionary in planned:
		if chunk.field.spent_mines.has(item.id): continue
		var model := MeshInstance3D.new()
		model.mesh = mesh(item.bare)
		model.transform = item.pose
		model.visibility_range_end = 90.0
		result.add_child(model)
		result._models[item.id] = model
		result._area = AABB(item.pose.origin, Vector3.ZERO) if result.mines.is_empty() else result._area.expand(item.pose.origin)
		result.mines.append(item)
	result._area = result._area.grow(3.0)
	chunk.add_child(result)

func _ready() -> void:
	if not Coop.guest(): return
	set_physics_process(false)
	var changes := OutdoorChanges.at(get_parent())
	if changes != null: changes.mine_spent.connect(_remove_mine)

func _remove_mine(id: String) -> void:
	if not _models.has(id): return
	_models[id].queue_free()
	_models.erase(id)
	var index := mines.find_custom(func(item: Dictionary) -> bool: return item.id == id)
	if index >= 0: mines.remove_at(index)

func _physics_process(delta: float) -> void:
	if mines.is_empty(): return
	for player in Players.all(self):
		if player is CharacterBody3D and player.get("seated_in") == null and player.grounded() and _within(player): _tread(player.global_position, TREAD)
	for monster in get_tree().get_nodes_in_group(Groups.MONSTERS):
		if monster is CharacterBody3D and monster.is_on_floor() and _within(monster): _tread(monster.global_position, TREAD)
	for item in get_tree().get_nodes_in_group(Groups.ITEMS):
		if item is RigidBody3D and not item.freeze and not item.sleeping and item.linear_velocity.length() > THROWN and _within(item): _tread(item.global_position, TREAD)
	for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if rv is Chassis and _within(rv, LONGEST): _roll(rv, delta)


func _within(body: Node3D, reach := 0.0) -> bool:
	return _area.grow(reach).has_point(body.global_position) and WorldEntities.same_world(self, body)


func _tread(at: Vector3, reach: float) -> void:
	var index := touched(at, at, reach)
	if index >= 0: detonate(index)


## The mine a point touches on its way from one place to another, or -1.
func touched(from: Vector3, to: Vector3, reach: float) -> int:
	for i in mines.size():
		var fuse: Vector3 = mines[i].pose.origin
		var near := Geometry3D.get_closest_point_to_segment(fuse, from, to)
		if absf(near.y - fuse.y) < HIGH and Vector2(near.x - fuse.x, near.z - fuse.z).length() < reach: return i
	return -1


func _roll(rv: Chassis, delta: float) -> void:
	for slot in rv.installed_wheels.size():
		var wheel: VehicleWheel3D = rv.installed_wheels[slot]
		if wheel == null or not wheel.is_in_contact(): continue
		var point := wheel.get_contact_point()
		var from := point - ClimbMath.point_velocity(rv, point) * delta
		var index := touched(from, point, TIRE)
		if index < 0: continue
		rv.puncture_wheel(slot)
		detonate(index, rv)


func detonate(index: int, rv: Node3D = null) -> void:
	if Coop.guest(): return
	var item := mines[index]
	mines.remove_at(index)
	field.spent_mines[item.id] = true
	var model := _models[item.id]
	_models.erase(item.id)
	model.hide()
	var origin: Vector3 = item.pose.origin + item.pose.basis.y * 0.3
	for monster in get_tree().get_nodes_in_group(Groups.MONSTERS):
		if not monster is Node3D or not monster.has_method("take_damage") or not WorldEntities.same_world(self, monster): continue
		var amount := BarrelExplosion.falloff(origin.distance_to(monster.global_position), 1.0, RADIUS, MONSTER_DAMAGE)
		if amount > 0.0: monster.take_damage(amount)
	for player in Players.all(self):
		if player.has_method("blame"): player.blame(CAUSE)
	# The model stands for the source: the blast's own latch belongs to one mine.
	var changes := OutdoorChanges.at(get_parent()) if Coop.hosting() else null
	if changes != null:
		BarrelExplosion.damage(model, origin, rv, blast())
		changes.show_mine_blast(origin)
		Coop.tell(changes, &"spend_mine", [item.id, origin])
	else: BarrelExplosion.explode(model, origin, rv, blast(), Color("5b4a35"))
	model.queue_free()


static func blast() -> BarrelManSettings:
	var settings := BarrelManSettings.new()
	settings.blast_radius = RADIUS
	settings.player_damage = PLAYER_DAMAGE
	# Hurts badly but takes no limb: whoever steps on one is far from the printer.
	settings.player_full_damage_radius = -0.01
	settings.double_limb_radius = -0.01
	settings.shell_full_damage_radius = 1.5
	settings.shell_damage = SHELL_DAMAGE
	settings.engine_damage = ENGINE_DAMAGE
	return settings


## `bare` ones lie in sand or ash.
static func mesh(bare: bool) -> ArrayMesh:
	if _meshes.has(bare): return _meshes[bare]
	const RUST := Color("8a4e2c")
	const PAINT := Color("5a5d45")
	const BRASS := Color("b89a58")
	var earth := Color("b3aa8c") if bare else Color("85745a")
	var rng := RandomNumberGenerator.new()
	rng.seed = 90
	var shape := PropMesh.new()
	# Raked earth, sunk a little so it meets uneven ground.
	shape.prism(0.52, 0.27, 0.13, Transform3D(Basis.IDENTITY, Vector3(0, -0.05, 0)), earth, 13)
	for i in 8:
		var out := Vector2.from_angle(rng.randf_range(-PI, PI)) * rng.randf_range(0.3, 0.6)
		var size := rng.randf_range(0.05, 0.1)
		shape.box(Vector3(size, size * 0.6, size * 0.8), Transform3D(Basis(Vector3.UP, rng.randf_range(-PI, PI)), Vector3(out.x, 0.03, out.y)), earth.darkened(rng.randf_range(0.05, 0.25)))
	# The plate stands clear of the earth on the side the rain has washed out.
	var tilt := Transform3D(Basis(Vector3(0.6, 0, 0.8).normalized(), 0.2), Vector3(0.02, 0.045, 0))
	shape.prism(0.19, 0.19, 0.09, tilt, PAINT, 12, RUST)
	shape.prism(0.075, 0.06, 0.06, tilt.translated_local(Vector3(0, 0.07, 0)), RUST, 8, BRASS)
	var top := tilt * Vector3(0, 0.1, 0)
	for i in 3:
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 3.0)
		shape.beam(top, top + tilt.basis * (out * 0.07 + Vector3.UP * 0.17), 0.016, 0.016, BRASS)
	_meshes[bare] = shape.commit()
	return _meshes[bare]
