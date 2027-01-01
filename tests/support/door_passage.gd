extends RefCounted
## Whether a person gets past a relay station's door once its leaves stand open.
## Navigation leaves the leaves out, so only a walk with a body shows a rail or a
## bench that an open leaf closes off.
const STEP := 0.2
const WIDE := 16 ## Steps to either side.
const DEEP := 25
const RADIUS := 0.4
const LIFT := 0.3 ## The body steps over anything lower.
const ENOUGH := 60 ## Places beyond the leaves that show the way is clear.

## Names every door and side where open leaves cut off most of the floor behind it.
static func blocked(tree: SceneTree, station: ModularMegashelter) -> PackedStringArray:
	var found := PackedStringArray()
	var doors := station.floors.find_children("*", "StationDoor", true, false)
	var space := station.get_world_3d().direct_space_state
	for side: float in [-1.0, 1.0]:
		var was := doors.map(func(door: StationDoor) -> float: return door._turn)
		for door: StationDoor in doors: door._apply(door._swing() * side)
		for frame in 2: await tree.physics_frame
		for door: StationDoor in doors:
			var leaves: Array[RID] = []
			for leaf: CollisionObject3D in door.find_children("Leaf", "CollisionObject3D", true, false): leaves.append(leaf.get_rid())
			var into := signf(door._pivots[0].get_child(0).get_child(0).global_position.direction_to(door.global_position).dot(door.global_basis.z)) * -1.0
			var left := _reach(space, door, into, [])
			if left >= ENOUGH: continue
			var free := _reach(space, door, into, leaves) # A landing has less room to begin with.
			if left < free * 0.5: found.append("%s toward %+.0f: %d of %d" % [station.floors.get_path_to(door), into, left, free])
		for index in doors.size(): doors[index]._apply(was[index])
	for frame in 2: await tree.physics_frame
	return found

## Counts the places beyond the leaves' reach a body gets to from the threshold.
static func _reach(space: PhysicsDirectSpaceState3D, door: StationDoor, into: float, ignored: Array[RID]) -> int:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = CapsuleShape3D.new()
	query.shape.radius = RADIUS
	query.shape.height = 1.5
	query.collision_mask = 1
	query.exclude = ignored
	var beyond := door.size.x * (0.5 if door.size.x > 2.0 else 1.0) + 0.5
	var seen := {Vector2i.ZERO: true}
	var open: Array[Vector2i] = [Vector2i.ZERO]
	var count := 0
	while not open.is_empty() and count < ENOUGH:
		var cell: Vector2i = open.pop_back()
		var at := Vector3(cell.x * STEP, LIFT + 0.75, cell.y * STEP * into)
		query.transform = Transform3D(Basis.IDENTITY, door.to_global(at))
		if not space.intersect_shape(query, 1).is_empty(): continue
		if Vector2(at.x, at.z).length() > beyond: count += 1
		for way: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := cell + way
			if seen.has(next) or absi(next.x) > WIDE or next.y < 0 or next.y > DEEP: continue
			seen[next] = true
			open.append(next)
	return count
