extends "res://world/megashelter/megashelter_room.gd"
## A continuous switchback. Both flights stand on the same side of the
## gallery, so their upper and lower ends share a landing on every storey.
const RISE := MegashelterFamilies.FLOOR
const START := -1.4
const TURN := -5.5
const WIDTH := 2.65

func assemble(level: int, last: bool, breach: bool) -> void:
	_built = true
	room_id = &"service_spine"
	footprint = Vector2(13.2, 2.9)
	clear_height = 4.1
	function_id = "landing"
	_prepare_room()
	_ceiling_services()
	var kit := BuildingKit.new()
	kit.slab(Rect2(-6.7, START, 13.4, 3.0), 0, &"slab")
	kit.wall(Vector2(-6.65, 1.6), Vector2(-6.65, -7.7), RISE, &"concrete")
	kit.wall(Vector2(6.65, -7.7), Vector2(6.65, 1.6), RISE, &"concrete")
	kit.wall(Vector2(-6.55, -7.65), Vector2(6.55, -7.65), RISE, &"concrete")
	kit.wall(Vector2(0.8, -7.55), Vector2(0.8, START), RISE, &"concrete")
	var openings := []
	if level == 0:
		openings.append(BuildingKit.door(2.7, Vector2(1.38, 2.7)))
		add_stair_access(Transform3D(Basis(Vector3.UP, PI/2), Vector3(-6.49, 0, 0)))
	elif breach:
		openings.append(BuildingKit.door(3.3, Vector2(4.5, 3.25)))
		_broken_edge(kit)
	kit.wall(Vector2(-6.55, 1.58), Vector2(6.55, 1.58), RISE, &"concrete",
		{"openings": openings, "plinth": &"steel", "inner_frame": true})
	if level == 0:
		kit.slab(Rect2(-4.54, 1.6, 1.38, 1.8), 0, &"steel")
		kit.slab(Rect2(0.8, -7.6, 5.8, 6.2), 0, &"slab")
		# Close the low, inaccessible space beneath the descending flight.
		kit.wall(Vector2(3.7, START), Vector2(6.6, START), 4.2, &"block")
		kit.wall(Vector2(3.7, TURN), Vector2(3.7, START), 4.2, &"block")
	if not last:
		kit.slab(Rect2(0.9, -7.6, 5.6, 2.1), RISE/2, &"slab")
		_flight(Vector3(2.3, 0, START), Vector3(2.3, RISE/2, TURN), 1)
		_flight(Vector3(5.1, RISE/2, TURN), Vector3(5.1, RISE, START), -1)
	else:
		_guard(Vector3(0.9, 0, START), Vector3(3.7, 0, START))
		kit.slab(Rect2(-6.7, -7.7, 13.4, 9.3), RISE, &"slab")
	# Close the head of the room below the next level, including its door lintel.
	kit.box(Vector3(-2.9, 4.05, -1.55), Vector3(7.4, 0.9, 0.24), &"concrete", {"solid": true})
	var jamb := 0.65 if level == 0 else 0.15
	for side: float in [-1, 1]:
		kit.box(Vector3(-2.9 + side * (3.65 - jamb/2), 1.8, -1.55),
			Vector3(jamb, 3.6, 0.25), &"concrete", {"solid": true})
	kit.build(self)
	_finish_batches()
	_batches.clear()


func _flight(low: Vector3, high: Vector3, side: float) -> void:
	_append_pieces(Transform3D.IDENTITY, StairPieces.flight(low, high, WIDTH, 14))
	var basis := StairPieces.slope(low, high)
	_collider((low + high) * 0.5 - basis.y * StairPieces.SLAB / 2,
		Vector3(WIDTH, StairPieces.SLAB, low.distance_to(high)), basis)
	var edge := Vector3.RIGHT * side * (WIDTH/2 - 0.08)
	_guard(low + edge, high + edge)
	_append_pieces(Transform3D.IDENTITY, StairPieces.wall_rail(low - edge, high - edge, -edge * 0.13))


func _guard(a: Vector3, b: Vector3) -> void:
	_append_pieces(Transform3D.IDENTITY, StairPieces.balustrade(a, b))
	_collider((a + b)/2 + Vector3.UP * 0.59, Vector3(0.1, 1.2, a.distance_to(b)), Basis.looking_at((b - a).normalized(), Vector3.UP))


## A missing front panel exposes the court below. Slab and returns meet the
## exterior cut; the middle stays open to a fall.
func _broken_edge(kit: BuildingKit) -> void:
	kit.slab(Rect2(-5.5, 1.6, 4.5, 0.95), 0, &"weathered")
	for side: float in [-1, 1]:
		var x := -3.25 + side * 2.25
		kit.box(Vector3(x, 1.6, 2.0), Vector3(0.18, 3.2, 1.0), &"weathered", {"solid": true})
		for i in 7:
			var length := 0.18 + 0.22 * sin(i * 4.7 + side) + 0.28
			var at := Vector3(x, 0.22 + i * 0.46, 2.1)
			kit.box(at, Vector3(length, 0.45, 0.66), &"weathered",
				{"basis": Basis(Vector3.BACK, length * side), "solid": true})
			var bars: Array[Dictionary] = []
			FITTINGS.pipe(bars, at, at + Vector3(-side * (length + 0.15), length - 0.45, -0.25), 0.022)
			_append_pieces(Transform3D.IDENTITY, bars)
