extends "res://world/megashelter/station_room.gd"
## One storey of a relay station's stairs. The landing is on the +Z side, where
## the storey's door is; two flights turn on a half landing behind it.
const WIDTH := 3.2
const FLIGHT_X := 2.05
const FLIGHT_END := 2.2
const TREADS := 14
const WALL := 0.24

## `door`: what opens off the landing, as a width and height, or nothing.
func assemble_storey(level: int, top: bool, door: Vector2) -> void:
	_built = true
	room_id = &"stairwell"
	function_id = "stairwell"
	footprint = Vector2(StationLayout.SHAFT)
	clear_height = StationLayout.CLEAR if top else StationLayout.RISE
	_prepare_room()
	var half := footprint * 0.5
	_walls(half, door)
	_slab(FLIGHT_END, half.y, 0.0)
	if level == 0: _slab(-half.y, FLIGHT_END, 0.0)
	if top:
		_box(Vector3(0, clear_height + 0.125, 0), Vector3(footprint.x, 0.25, footprint.y), 0, true)
		_rail(Vector3(FLIGHT_X - WIDTH * 0.5 - 0.1, 0, FLIGHT_END), Vector3(half.x - WALL, 0, FLIGHT_END))
	else:
		var middle := StationLayout.RISE * 0.5
		_slab(-half.y, -FLIGHT_END, middle)
		_flight(Vector3(FLIGHT_X, 0, FLIGHT_END), Vector3(FLIGHT_X, middle, -FLIGHT_END))
		_flight(Vector3(-FLIGHT_X, middle, -FLIGHT_END), Vector3(-FLIGHT_X, StationLayout.RISE, FLIGHT_END))
		_rail(Vector3(-0.45, middle, -FLIGHT_END), Vector3(0.45, middle, -FLIGHT_END))
		_rail(Vector3(-0.45, StationLayout.RISE, FLIGHT_END), Vector3(0.45, StationLayout.RISE, FLIGHT_END))
		_piece(Vector3(0, middle + 1.9, -half.y + 0.4), Vector3(1.5, 0.12, 0.3), 2, "bevel")
	if level == 0: # Nothing reaches under the second flight.
		_box(Vector3(-FLIGHT_X, 1.2, 0.3), Vector3(WIDTH + 0.5, 2.4, 0.2), 0, true)
	_lamp(Vector3(0, minf(clear_height, StationLayout.RISE) - 0.5, half.y - 0.45))
	_finish_batches()
	_batches.clear()

func _walls(half: Vector2, door: Vector2) -> void:
	for side in 4:
		var pose := Transform3D(Basis(Vector3.UP, -PI * 0.5 * side), Vector3.ZERO)
		pose.origin = pose.basis * Vector3(0, 0, -(half.y if side % 2 == 0 else half.x))
		var openings: Array[Rect2] = []
		if side == 2 and door != Vector2.ZERO: openings.append(Rect2(-door.x * 0.5, 0, door.x, door.y))
		_wall(pose, footprint.x if side % 2 == 0 else footprint.y, openings, side)
		for opening in openings:
			for x: float in [opening.position.x - 0.07, opening.end.x + 0.07]: _piece_local(pose, Vector3(x, door.y * 0.5, 0.2), Vector3(0.16, door.y + 0.1, 0.34), 2)
			_piece_local(pose, Vector3(0, door.y + 0.08, 0.2), Vector3(door.x + 0.32, 0.17, 0.34), 2)

func _damaged_side(_side: int) -> bool:
	return false

func _openings(_side: int) -> Array[Rect2]:
	return []

func _slab(from: float, to: float, y: float) -> void:
	_box(Vector3(0, y - 0.125, (from + to) * 0.5), Vector3(footprint.x, 0.25, to - from), 0, true)

func _flight(low: Vector3, high: Vector3) -> void:
	_append_pieces(Transform3D.IDENTITY, StairPieces.flight(low, high, WIDTH, TREADS))
	var slope := StairPieces.slope(low, high)
	_collider((low + high) * 0.5 - slope.y * StairPieces.SLAB * 0.5, Vector3(WIDTH, StairPieces.SLAB, low.distance_to(high)), slope)
	var side := signf(low.x)
	var inner := Vector3(-side * (WIDTH * 0.5 - 0.06), 0, 0)
	_rail(low + inner, high + inner)
	var outer := Vector3(side * (WIDTH * 0.5 - 0.02), 0.96, 0)
	_append_pieces(Transform3D.IDENTITY, StairPieces.wall_rail(low + outer, high + outer, Vector3(side * 0.12, 0, 0)))

func _rail(a: Vector3, b: Vector3) -> void:
	_append_pieces(Transform3D.IDENTITY, StairPieces.balustrade(a, b))
	_collider((a + b) * 0.5 + Vector3.UP * 0.54, Vector3(0.085, 0.95, a.distance_to(b)), Basis.looking_at((b - a).normalized(), Vector3.UP))

func _lamp(at: Vector3) -> void:
	_piece(at, Vector3(0.9, 0.14, 0.24), 2, "bevel")
	var tube := MeshInstance3D.new()
	tube.name = "LampTube0"
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.74, 0.05, 0.14)
	tube.mesh = mesh
	tube.position = at - Vector3(0, 0.09, 0)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color("c3cfbf")
	glow.emission_enabled = true
	glow.emission = Color("c3cfbf")
	glow.emission_energy_multiplier = 1.6
	tube.material_override = glow
	_room_visuals.add_child(tube)
	var light := OmniLight3D.new()
	light.position = at - Vector3(0, 0.3, 0.25)
	light.light_color = Color("c3cfbf")
	light.light_energy = 2.4
	light.omni_range = 7.5
	light.shadow_enabled = true
	_room_visuals.add_child(light)
