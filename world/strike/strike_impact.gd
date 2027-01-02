class_name StrikeImpact
extends Node3D
## One round of the supervisor's strike: a burning trail, then either the blast or a dud standing in the ground.
## Only the look, the sound and a dud's body; StrikeControl decides where it falls and what it harms.

const ROUND := preload("res://assets/models/dispatch_network/warhead.glb")
const BLAST := preload("res://enemies/barrel_explosion_effect.gd")
const SPEED := 330.0
const SEEN := 0.42 ## Seconds before the hit that the round and its trail can be seen.
const LINGER := 3.0 ## Seconds that the trail hangs in the air.
const TRAIL := SPEED * SEEN ## The whole path on show.
const SUNK := 0.85 ## Metres of a dud's nose under the ground.
const ROUND_LENGTH := 2.4
const BLAST_SCALE := 2.5
const SET := 3.4 ## Metres the fireball is lowered into the crater.
const BOOM := preload("res://assets/audio/events/strike/blast.tres")
const DUD := preload("res://assets/audio/events/strike/dud.tres")
const SETTLED := 20.0

var crater: StrikeCrater
var time := -SEEN ## Zero at the hit.
var dud := false
var bare := false ## Bursts on a roof or a vehicle and leaves the ground alone.
var _back: Vector3 ## Unit vector from the target back up the flight path.
var _target: Vector3
var _round: Node3D
var _trail: MeshInstance3D
var _plume: CPUParticles3D
var _hit := false
var replica_id := 0
var each_machine := false


## `lead` is the wait until the hit; the ground is prepared now.
func setup(world_seed: int, at: Vector2, on_road: bool, as_dud: bool, ground: Callable, lead := SEEN) -> void:
	dud = as_dud
	time = -lead
	var dice := RandomNumberGenerator.new()
	dice.seed = world_seed ^ 0x5721
	var steep := deg_to_rad(dice.randf_range(20.0, 30.0))
	var heading := dice.randf() * TAU
	_back = Vector3(sin(heading) * sin(steep), cos(steep), cos(heading) * sin(steep))
	crater = StrikeCrater.new()
	crater.visible = false
	add_child(crater)
	crater.build(world_seed, at, on_road, dud, ground)
	_target = crater.position
	_round = ROUND.instantiate()
	add_child(_round)
	_trail = MeshInstance3D.new()
	var strip := PlaneMesh.new()
	strip.orientation = PlaneMesh.FACE_Z
	strip.size = Vector2(1, 1)
	strip.subdivide_depth = 47 # The trail widens along its length.
	_trail.mesh = strip
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/models/dispatch_network/strike_streak.gdshader")
	material.set_shader_parameter("turbulence", BLAST.TURBULENCE)
	material.set_shader_parameter("speed", SPEED)
	material.set_shader_parameter("path", TRAIL)
	material.set_shader_parameter("linger", LINGER)
	_trail.material_override = material
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.extra_cull_margin = 4.0
	add_child(_trail)
	_pose()


## Moves the hit onto something that stands in the way.
func strike_above(point: Vector3) -> void:
	bare = true
	dud = false
	_target = point


## Straight to what is left on the ground.
func finish() -> void:
	time = 60.0
	_hit = true
	crater.visible = true
	_pose()
	if dud:
		_stand()
		_smoke()


func advance(delta: float) -> void:
	if time > SETTLED: return
	time += delta
	if time >= 0.0 and not _hit: _strike()
	if _hit and time < crater.flight + 0.1: crater.throw(time)
	_pose()


## The replica can draw the flight before the host resolves the exact point of impact.
func approach(delta: float) -> void:
	if _hit: advance(delta)
	else: advance(clampf(-time - 0.001, 0.0, delta))


func _pose() -> void:
	var side := _back.cross(Vector3(0.31, 0, 0.95)).normalized()
	var facing := Basis(side, _back, side.cross(_back))
	_trail.visible = time >= -SEEN and time < LINGER
	if _trail.visible:
		_trail.transform = Transform3D(Basis(side, _back * TRAIL, side.cross(_back)), _target + _back * TRAIL * 0.5)
		(_trail.material_override as ShaderMaterial).set_shader_parameter("time", time)
	if not _hit:
		_round.visible = time >= -SEEN
		var nose := _target - _back * SPEED * time
		_round.transform = Transform3D(facing, nose)
	elif dud:
		# The tail shudders to a stop.
		var shake := 0.09 * exp(-time * 5.5) * sin(time * 62.0)
		_round.transform = Transform3D(Basis(side, shake) * facing, _target - _back * SUNK)
	else:
		_round.visible = false


func _strike() -> void:
	_hit = true
	crater.visible = not bare
	if dud:
		_round.visible = true
		_stand()
		_smoke()
		_dust(18, 1.4, 2.0, 5.0, 0.9)
		get_node("/root/Sfx").play(DUD, self, _target, 0.0, each_machine)
		return
	var blast := BLAST.new()
	blast.boom = SoundEvent.new() if each_machine else BOOM
	blast.blast_scale = BLAST_SCALE
	blast.position = _target + Vector3.UP * 0.6
	add_child(blast)
	if each_machine: get_node("/root/Sfx").play(BOOM, self, _target + Vector3.UP * 0.6, 0.0, true)
	# The oil barrel's own scraps do not belong here.
	for scrap in blast.fragments: scrap.mesh.queue_free()
	blast.fragments.clear()
	if bare: return
	# A barrel burns above its drum; a round bursts in the ground.
	for part: Node3D in blast.get_children():
		if not part.name in ["FuelFire", "RollingSoot"]: part.position.y += SET
	blast.position.y -= SET
	_dust(64, 2.6, 4.0, 15.0, 2.5)


static func _cloud(color: Color, density: float) -> ShaderMaterial:
	var material := BLAST._cloud_material(color, density)
	material.set_shader_parameter("heat", 0.0)
	return material


## Earth thrown straight up.
func _dust(count: int, seconds: float, slow: float, fast: float, size: float) -> void:
	var column := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(1.4, 1.4)
	column.mesh = quad
	column.material_override = _cloud(Color("5a4a38"), 0.75)
	column.emitting = false
	column.one_shot = true
	column.explosiveness = 0.95
	column.amount = count
	column.lifetime = seconds
	column.direction = Vector3.UP
	column.spread = 24.0
	column.initial_velocity_min = slow
	column.initial_velocity_max = fast
	column.damping_min = 1.0
	column.damping_max = 4.0
	column.gravity = Vector3(0, -7.0, 0)
	column.angle_max = 180.0
	column.scale_amount_min = size * 0.6
	column.scale_amount_max = size * 1.3
	column.color_ramp = BLAST._alpha([0.95, 0.8, 0.35, 0.0])
	column.position = _target + Vector3.UP * 0.3
	column.finished.connect(column.queue_free)
	add_child(column)
	column.emitting = true


## A thin plume from the motor that failed.
func _smoke() -> void:
	var plume := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.5, 0.5)
	plume.mesh = quad
	plume.material_override = _cloud(Color("54524e"), 0.42)
	plume.amount = 16
	plume.lifetime = 3.2
	plume.preprocess = 0.0 if time < 1.0 else 4.0
	plume.direction = Vector3.UP
	plume.spread = 9.0
	plume.initial_velocity_min = 0.35
	plume.initial_velocity_max = 0.6
	plume.gravity = Vector3(0.12, 0.10, 0.05)
	plume.angle_max = 180.0
	plume.scale_amount_min = 0.7
	plume.scale_amount_max = 1.1
	var growth := Curve.new()
	growth.max_value = 3.0
	growth.add_point(Vector2(0, 0.5))
	growth.add_point(Vector2(1, 2.6))
	plume.scale_amount_curve = growth
	plume.color_ramp = BLAST._alpha([0.0, 0.8, 0.45, 0.0])
	plume.position = _target + _back * (ROUND_LENGTH - SUNK)
	add_child(plume)
	_plume = plume


## Keep the full-size obstacle and its smoke with the crater until the rocket leaves.
func _stand() -> void:
	var body := PlantedStrikeDud.new()
	body.name = "PlantedDud"
	body.item_name = "Strike Dud"
	body.is_large = true
	body.is_fixed = true
	body.freeze = true
	var shape := CollisionShape3D.new()
	var tube := CylinderShape3D.new()
	tube.radius = 0.27
	tube.height = ROUND_LENGTH
	shape.shape = tube
	body.add_child(shape)
	var fins := BoxShape3D.new()
	fins.size = Vector3(0.94, 0.645, 0.04)
	for angle in [-PI / 4.0, PI / 4.0]:
		var fin := CollisionShape3D.new()
		fin.shape = fins
		fin.rotation.y = angle
		fin.position.y = 0.8225
		body.add_child(fin)
	_pose()
	body.transform = _round.transform.translated_local(Vector3.UP * ROUND_LENGTH * 0.5)
	body.removing.connect(_clear_dud, CONNECT_ONE_SHOT)
	add_child(body)


func _clear_dud() -> void:
	_round.hide()
	_plume.queue_free()
