extends Monster
class_name Crawler
## The world encounter owns the crossing and pursuit. Checkpoint instances stay idle.

const PURSUIT_SPEED := 6.7
const PURSUIT_MASK := 3
var pursuing := false
var _pursuit_path := PackedVector3Array()
var _pursuit_index := 0
var _repath_in := 0.0
@onready var _pursuit_body: CollisionShape3D = $PursuitBody

func _ready() -> void:
	current_health = max_health
	set_physics_process(false)


func begin_pursuit() -> void:
	pursuing = true
	collision_mask = PURSUIT_MASK


func pursue(player: CharacterBody3D, destination: Vector3, sees_player: bool, delta: float) -> bool:
	var heading := _pursuit_heading(destination, sees_player and not is_on_wall(), delta)
	if not heading.is_zero_approx(): global_rotation.y = atan2(-heading.x, -heading.z)
	velocity.x = heading.x * PURSUIT_SPEED
	velocity.z = heading.z * PURSUIT_SPEED
	velocity.y = -0.5 if is_on_floor() else maxf(-24.0, velocity.y - gravity * delta)
	move_and_slide()
	var real_velocity := get_real_velocity()
	velocity.x = real_velocity.x
	velocity.z = real_velocity.z
	for index in get_slide_collision_count():
		if get_slide_collision(index).get_collider() == player: return true
	if not sees_player or global_position.distance_squared_to(player.global_position) > 9.0: return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _pursuit_body.shape
	query.transform = _pursuit_body.global_transform
	query.collision_mask = player.collision_layer
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 8):
		if hit.collider == player: return true
	return false


func _pursuit_heading(destination: Vector3, direct: bool, delta: float) -> Vector3:
	var toward := (destination - global_position).slide(Vector3.UP)
	if direct:
		_repath_in = 0.0
		return toward.normalized()
	_repath_in -= delta
	if _repath_in <= 0.0:
		_repath_in = nav_repath_interval
		var map := get_world_3d().navigation_map
		_pursuit_path.clear()
		_pursuit_index = 0
		if NavigationServer3D.map_get_iteration_id(map) > 0:
			_pursuit_path = NavigationServer3D.map_get_path(map, global_position, destination, true)
	while _pursuit_index < _pursuit_path.size():
		var offset := (_pursuit_path[_pursuit_index] - global_position).slide(Vector3.UP)
		if offset.length_squared() > 0.16: return offset.normalized()
		_pursuit_index += 1
	return toward.normalized() if toward.length() > 0.35 else Vector3.ZERO
