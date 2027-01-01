extends SceneTree
## Wrecks across the road: where they may stand, the gap or the way around they
## leave, and whether the production RV and its winch can shift them.
const Fixture := preload("res://tests/support/rv_handling_fixture.gd")
const Wait := preload("res://tests/support/test_wait.gd")
const Host := preload("res://tests/support/terrain_host.gd")
const DemoProfile := preload("res://tests/playgrounds/support/dispatch_demo_profile.gd")
const BlockadeProfile := preload("res://tests/support/blockade_profile.gd")
const SEEDS := 12
var failures: Array[String] = []
## Ground outline of the production RV around its rear axle, x across and y ahead.
var hull := Rect2()
var wheelbase := 0.0
## [seed, tile, blockade] of one drivable site per kind.
var sites: Dictionary[bool, Array] = {}

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not message in failures:
		failures.append(message)
		push_error("FAIL: " + message)

func run() -> void:
	await _measure()
	_survey()
	_demo()
	_bookmarks()
	await _rest()
	await _push()
	await _crash()
	await _haul()
	await _ledger()
	for closed: bool in sites: await _drive(closed)
	if failures.is_empty(): print("PASS: Road blockades: placement, gap width, closed share, way around, pushing, winching, impact damage and both drives")
	quit(int(not failures.is_empty()))

## The production world with blockades switched on: they are paused in play.
func _field(world_seed: int) -> WorldField:
	return WorldField.new(world_seed, BlockadeProfile.new())

func _seconds(seconds: float) -> void:
	for i in ceili(seconds * Engine.physics_ticks_per_second): await physics_frame

func _measure() -> void:
	var stage := _stage()
	var rv := Fixture.vehicle(stage, Vector3(0, 1.5, 0))
	await physics_frame
	var front := INF
	var rear := -INF
	for wheel: VehicleWheel3D in rv.find_children("Wheel_*", "VehicleWheel3D", true, false):
		front = minf(front, rv.to_local(wheel.global_position).z)
		rear = maxf(rear, rv.to_local(wheel.global_position).z)
	wheelbase = rear - front
	var box := AABB()
	for shape: CollisionShape3D in rv.find_children("*", "CollisionShape3D", true, false):
		if shape.disabled or shape.shape == null or not _solid(shape): continue
		var part := (rv.global_transform.affine_inverse() * shape.global_transform) * shape.shape.get_debug_mesh().get_aabb()
		box = part if box.size == Vector3.ZERO else box.merge(part)
	hull = Rect2(box.position.x, rear - box.end.z, box.size.x, box.size.z)
	print("BLOCKADE_RV hull=", hull, " wheelbase=", wheelbase)
	check(hull.size.x > 3.0 and hull.size.y > 9.0, "The production RV was measured")
	check(maxf(-hull.position.x, hull.end.x) <= RoadBlockades.HALF_WIDTH + 0.01 and hull.end.y <= RoadBlockades.NOSE + 0.01
		and -hull.position.y <= RoadBlockades.TAIL + 0.01 and absf(wheelbase - RoadBlockades.WHEELBASE) < 0.05, "The planner's RV covers the production RV")
	# The tablet finishes mounting a moment after the RV enters the tree.
	await _seconds(0.5)
	stage.free()

func _solid(shape: CollisionShape3D) -> bool:
	var body := shape.get_parent() as PhysicsBody3D
	return body != null and body.collision_layer & 1 != 0

func _stage() -> Node3D:
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	Fixture.ground(stage)
	return stage

## The RV outline at one point of a line, facing along `ahead`.
func _outline(at: Vector2, ahead: Vector2, margin := 0.0) -> PackedVector2Array:
	var half := RoadBlockades.HALF_WIDTH + margin
	var side := ahead.orthogonal() * half
	return PackedVector2Array([at + ahead * hull.end.y - side, at + ahead * hull.end.y + side, at + ahead * hull.position.y + side, at + ahead * hull.position.y - side])

func _survey() -> void:
	var total := 0
	var closed := 0
	var length := 0.0
	var ids := {}
	var looks := {}
	var tightest := INF
	var widest := 0.0
	var began := Time.get_ticks_msec()
	for world_seed in range(1, SEEDS + 1):
		var world := _field(world_seed)
		for x in range(-2, 3):
			for y in range(-2, 3):
				for road in world.locations.roads(Vector2i(x, y)):
					if road.use == OpenRoad.Use.TRAIL:
						check(RoadBlockades.slot(world, road, 0).is_empty(), "Trails stay open")
						continue
					length += road.along[-1]
					for span in ceili(road.along[-1] / RoadBlockades.SPAN):
						var place := RoadBlockades.slot(world, road, span)
						if place.is_empty(): continue
						var cell := world.tiles.at(road.pose_at(place.s).origin, world.profile)
						var plan := ChunkGenerator.plan(world, cell)
						var made: Array = plan.roadside.events.blockades.filter(func(entry: Dictionary) -> bool: return entry.id == place.id)
						check(made.size() <= 1, "One plan per blockade")
						if made.is_empty(): continue
						var plot: Dictionary = made[0]
						check(not ids.has(plot.id), "One tile owns a blockade")
						ids[plot.id] = true
						total += 1
						if total % 12 == 1: check(plot == RoadBlockades.compose(_field(world_seed), road, place, plan.grid,
							OpenRoadside._cover.bind(world, cell, plan.grid, plan.roadside, plan)), "Same seed, same wrecks")
						for wreck: Dictionary in plot.wrecks:
							looks[[wreck.kind, wreck.lie, wreck.burnt]] = true
							for pair: Array in plan.roadside.poles:
								check(not Geometry2D.is_point_in_polygon(RoadBlockades._flat(pair[0].origin), wreck.footprint), "No pole runs through a wreck")
							for tree in world.trees(cell): check(not Geometry2D.is_point_in_polygon(RoadBlockades._flat(tree.point), wreck.footprint), "No tree grows through a wreck")
						_excluded(world, road, plot, plan)
						if plot.closed:
							closed += 1
							_around(world, road, plot, plan, cell)
						else:
							var opening := _through(road, plot)
							tightest = minf(tightest, opening)
							widest = maxf(widest, opening)
						if not sites.has(plot.closed) and _whole(world, road, plot, cell): sites[plot.closed] = [world_seed, cell, plot, road]
	var share := float(closed) / maxi(total, 1)
	print("BLOCKADES total=", total, " closed=", closed, " share=", share, " road_km=", length / 1000.0, " gap_m=", tightest, "..", widest, " looks=", looks.size(), " ms=", Time.get_ticks_msec() - began)
	check(total >= 60, "Enough blockades to judge")
	check(share > 0.14 and share < 0.27, "About one blockade in five closes the road")
	check(total / (length / 1000.0) < 1.5, "Most of the road stays free")
	check(looks.size() >= 6, "Vehicles, resting poses and fire vary")
	check(sites.size() == 2, "A drivable site of each kind")

## Bridges, the opening, stations, junctions, sites and other road events.
func _excluded(world: WorldField, road: OpenRoad, plot: Dictionary, plan: Dictionary) -> void:
	var middle := RoadBlockades._flat(road.pose_at(plot.s).origin)
	check(road.clear_of_crossings(plot.s, RoadBlockades.CLOSED_REACH), "No blockade at a bridge, culvert or ford")
	check(plot.s > RoadBlockades.CLOSED_REACH and plot.s < road.along[-1] - RoadBlockades.CLOSED_REACH, "Road ends stay open")
	for site in world.sites_near(road.pose_at(plot.s).origin, RoadBlockades.STATION_CLEARANCE):
		check(site.get("plan") != null, "The opening shelter keeps its road")
		if site.get("plan") == null: continue
		var away: float = site.plan.distance_to(middle)
		check(away >= RoadBlockades.SITE_CLEARANCE, "Sites keep their entrance")
		if site.plan.role == PoiDefinition.Role.ANCHOR: check(away >= RoadBlockades.STATION_CLEARANCE, "Station approaches stay open")
	for wreck: Dictionary in plot.wrecks:
		var at: Vector2 = wreck.at
		check(at.length() >= RoadSpawns.SAFE_DISTANCE - 20.0, "The opening route stays open")
		var near := world.locations.nearest(at)
		check(near.id == road.id and near.crossing == OpenRoad.Crossing.NONE, "Wrecks stand on their own road, off every crossing")
	var events: Dictionary = plan.roadside.events
	var own: Array = plot.wrecks.map(func(wreck: Dictionary) -> String: return wreck.id)
	for slot: String in ["wrecks", "strips", "barrels", "monsters"]:
		for event in events[slot]:
			if event is Dictionary and event.get("id", "") in own: continue
			var p: Vector3 = event if event is Vector3 else event.transform.origin
			check(RoadBlockades._flat(p).distance_to(middle) > RoadBlockades.QUIET * 0.6, "Other road events leave a blockade alone")

## The real outline follows the line with the stated air, and the tightest slice is one RV wide, not two.
func _through(road: OpenRoad, plot: Dictionary) -> float:
	var line: PackedVector2Array = plot.line
	for i in range(1, line.size() - 1):
		var ahead := line[i - 1].direction_to(line[i + 1])
		for way: Vector2 in [ahead, -ahead]:
			var body := _outline(line[i], way, RoadBlockades.MARGIN - 0.05)
			for wreck: Dictionary in plot.wrecks:
				check(not RoadSpawns._footprints_overlap(body, wreck.footprint), "The gap takes the RV with air on both sides")
	var edge: float = OpenRoad.WIDTH[road.kind] * 0.5 + OpenRoad.SHOULDER
	var least := INF
	for u in range(-32, 33):
		least = minf(least, _openings(road, plot, u * 0.5, u * 0.5, edge)[0])
	check(least >= RoadBlockades.HALF_WIDTH * 2.0 + RoadBlockades.MARGIN and least < RoadBlockades.HALF_WIDTH * 4.0, "The gap is one RV wide")
	return least

## Free widths across the road between two stations, widest first.
func _openings(road: OpenRoad, plot: Dictionary, from: float, to: float, edge: float) -> Array[float]:
	var result: Array[float] = [0.0]
	var open := 0.0
	var v := -edge
	while v <= edge:
		var u := from
		var blocked := false
		while u <= to and not blocked:
			var p := RoadBlockades._at(road, plot.s + u, v)
			for wreck: Dictionary in plot.wrecks:
				if Geometry2D.is_point_in_polygon(p, wreck.footprint): blocked = true
			u += 0.2
		if blocked: open = 0.0
		else:
			open += 0.1
			result.append(open)
		v += 0.1
	result.sort()
	result.reverse()
	return result

## Nothing wide enough on the road, and a line beside it that holds up against the finished tile.
func _around(world: WorldField, road: OpenRoad, plot: Dictionary, plan: Dictionary, cell: Vector2i) -> void:
	var edge: float = OpenRoad.WIDTH[road.kind] * 0.5 + OpenRoad.SHOULDER
	check(_openings(road, plot, -4.0, 4.0, edge)[0] < hull.size.x * 0.6, "A closed road has no hole for the RV")
	var solid: Array[Vector3] = []
	for key in [cell] + world.tiles.neighbours(cell):
		for tree in world.trees(key): solid.append(Vector3(tree.point.x, tree.point.z, tree.radius))
	for layer in ScatterCatalog.layers():
		if layer.solid:
			for entry: Dictionary in plan.scatter[layer.id]: solid.append(Vector3(entry.pose.origin.x, entry.pose.origin.z, layer.radius))
	for pair: Array in plan.roadside.poles: solid.append(Vector3(pair[0].origin.x, pair[0].origin.z, 0.15))
	for lamp: Transform3D in plan.roadside.lamps: solid.append(Vector3(lamp.origin.x, lamp.origin.z, 0.15))
	for post: Dictionary in plan.roadside.markers: solid.append(Vector3(post.pose.origin.x, post.pose.origin.z, 0.05))
	for shrub: Transform3D in plan.brush: solid.append(Vector3(shrub.origin.x, shrub.origin.z, 0.1))
	var line: PackedVector2Array = plot.line
	for i in range(1, line.size() - 1):
		var ahead := line[i - 1].direction_to(line[i + 1])
		var body := _outline(line[i], ahead)
		for wreck: Dictionary in plot.wrecks: check(not RoadSpawns._footprints_overlap(body, wreck.footprint), "The way around clears the wrecks")
		for item in solid:
			var to := Vector2(item.x, item.y) - line[i]
			if to.length() > 14.0: continue
			var out := Vector2(maxf(absf(to.dot(ahead.orthogonal())) - RoadBlockades.HALF_WIDTH, 0.0), maxf(maxf(to.dot(ahead) - hull.end.y, hull.position.y - to.dot(ahead)), 0.0))
			check(out.length() >= item.z, "No tree, rock, pole or post on the way around")
		var track := ahead.orthogonal() * RoadBlockades.TRACK
		var a := world.surface(line[i].x - track.x, line[i].y - track.y)
		var b := world.surface(line[i].x + track.x, line[i].y + track.y)
		var front := line[i] + ahead * wheelbase
		var c := world.surface(front.x, front.y)
		check(not is_finite(a.water_height) and not is_finite(b.water_height) and not is_finite(c.water_height), "The way around is dry")
		check(absf(a.height - b.height) / (RoadBlockades.TRACK * 2.0) < 0.21, "The way around does not tip the RV")
		check(absf(c.height - (a.height + b.height) * 0.5) / wheelbase < 0.13, "First gear climbs the way around")

func _whole(world: WorldField, road: OpenRoad, plot: Dictionary, cell: Vector2i) -> bool:
	var home := world.tiles.rect(cell, world.profile).grow(-6.0)
	return home.has_point(plot.line[0]) and home.has_point(plot.line[-1])

## The playground bookmarks face a gap and a closed road on seed 42.
func _bookmarks() -> void:
	var marks := preload("res://tests/playgrounds/grid_streaming_playground.gd").BOOKMARKS
	var world := _field(42)
	for title: String in ["Wreck gap", "Blocked road"]:
		var at: Vector2 = marks[title]
		var road := world.road_query(at.x, at.y)
		var ahead: Vector2 = at + road.direction * 28.0
		var cell := world.tiles.at(Vector3(ahead.x, 0, ahead.y), world.profile)
		var near: Array = ChunkGenerator.plan(world, cell).roadside.events.blockades.filter(func(plot: Dictionary) -> bool:
			return plot.closed == (title == "Blocked road") and plot.wrecks[0].at.distance_to(ahead) < 25.0)
		check(road.distance < 1.0 and near.size() == 1, "Bookmark faces its blockade: " + title)

func _demo() -> void:
	var profile: WorldProfile = DemoProfile.new()
	var world := WorldField.new(2, profile)
	for x in range(-1, 2):
		for y in range(-1, 2):
			for road in world.locations.roads(Vector2i(x, y)):
				for span in ceili(road.along[-1] / RoadBlockades.SPAN):
					check(RoadBlockades.slot(world, road, span).is_empty(), "The demo route stays open")

func _wreck(stage: Node3D, at: Vector3, yaw := 0.0, look := {}) -> RoadWreck:
	var wreck := RoadWreck.create(look)
	stage.add_child(wreck)
	wreck.settle(Transform3D(Basis(Vector3.UP, yaw), at))
	return wreck

## Every pose rests where it was put, and a person cannot shove one.
func _rest() -> void:
	var stage := _stage()
	var wrecks: Array[RoadWreck] = []
	for kind in RoadWreck.SCENES.size():
		for lie: RoadWreck.Lie in RoadWreck.Lie.values():
			if kind == RoadWreck.Kind.TRACTOR and lie != RoadWreck.Lie.WHEELS: continue # Never generated.
			wrecks.append(_wreck(stage, Vector3(kind * 8.0, 0.03, lie * 8.0), 0.3, {"kind": kind, "lie": lie}))
	await _seconds(0.5)
	var starts: Array[Transform3D] = []
	for wreck in wrecks:
		check(wreck.sleeping, "Wrecks start asleep")
		starts.append(wreck.global_transform)
		wreck.sleeping = false
	await _seconds(3.0)
	for i in wrecks.size():
		check(wrecks[i].global_position.distance_to(starts[i].origin) < 0.15 and wrecks[i].global_basis.y.dot(starts[i].basis.y) > 0.99, "Wrecks lie still when woken")
	var player := Fixture.player(stage, Vector3(0, 0.1, 4.5))
	await _seconds(0.3)
	var before := wrecks[0].global_position
	Input.action_press("move_forward")
	await _seconds(2.0)
	Input.action_release("move_forward")
	print("SHOVE player=", player.global_position, " wreck_m=", wrecks[0].global_position.distance_to(before))
	check(player.global_position.z < 4.0 and wrecks[0].global_position.distance_to(before) < 0.05, "A person on foot cannot shove a wreck")
	stage.free()
	await process_frame

func _parked(stage: Node3D) -> Chassis:
	var rv := PlaygroundStage.parked_rv(stage, Vector3(0, 1.5, 0))
	rv.allow_test_controls = true
	await _seconds(1.5)
	return rv

func _push() -> void:
	for yaw: float in [PI * 0.5, 0.0]:
		var stage := _stage()
		var rv: Chassis = await _parked(stage)
		var wreck := _wreck(stage, Vector3(0.3, 0.02, -10.0), yaw)
		var start := wreck.global_position
		var health: float = rv.get_engine().health
		rv.set_engine_running(true)
		rv.set_handbrake(false)
		rv.set_gear(1)
		rv.control_override = {"throttle": 1.0}
		var top := 0.0
		for i in 5 * Engine.physics_ticks_per_second:
			await physics_frame
			top = maxf(top, rv.linear_velocity.length())
		var moved := wreck.global_position.distance_to(start)
		var worn: float = health - rv.get_engine().health
		print("PUSH yaw=", yaw, " wreck_m=", moved, " rv_top=", top, " engine_loss=", worn)
		check(moved > 4.0, "First gear pushes a wreck off its spot")
		check(worn < health * 0.03, "Pushing slowly hardly hurts the engine")
		stage.free()
		await process_frame

## Damage follows the shared rule: nothing at a crawl, more with speed.
func _crash() -> void:
	var losses: Array[float] = []
	for speed: float in [2.0, 10.0, 18.0]:
		var stage := _stage()
		var rv: Chassis = await _parked(stage)
		_wreck(stage, Vector3(0, 0.02, -12.0), PI * 0.5)
		var health: float = rv.get_engine().health
		rv.set_handbrake(false)
		rv.linear_velocity = Vector3.FORWARD * speed
		await _seconds(5.0 if speed < 5.0 else 2.0)
		losses.append(health - rv.get_engine().health)
		stage.free()
		await process_frame
	print("CRASH engine_loss=", losses)
	check(is_zero_approx(losses[0]) and losses[1] > 0.5 and losses[2] > losses[1] * 2.0, "Hitting a wreck hurts by the speed it costs")

func _haul() -> void:
	var stage := _stage()
	var rv: Chassis = await _parked(stage)
	var wreck := _wreck(stage, Vector3(-1.4, 0.02, -15.0), PI * 0.5)
	var player := Fixture.player(stage, Vector3(0, 1.2, 12))
	await _seconds(0.3)
	var winch := rv.winch
	player.interaction._winch = winch
	player.global_position = wreck.global_position + Vector3(0, 0.05, 2.4)
	await _seconds(0.2)
	winch.take(player)
	player.camera.look_at(wreck.global_position + Vector3(0, 0.8, 0))
	player.interaction.force_raycast_update()
	check(player.interaction.get_collider() == wreck, "The hook reaches the wreck")
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = &"interact"
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
		await physics_frame
	check(winch.linked(), "E hooks the winch to a wreck")
	if winch.linked():
		player.global_position = Vector3(-3.2, 1.2, -3.5)
		await _seconds(0.2)
		var start := wreck.global_position
		var place := rv.global_position
		var charge := rv.current_power
		var peak := 0.0
		winch.toggle_motor(player)
		for i in 8 * Engine.physics_ticks_per_second:
			await physics_frame
			peak = maxf(peak, winch.tension)
		var moved := wreck.global_position.distance_to(start)
		print("HAUL wreck_m=", moved, " rv_m=", place.distance_to(rv.global_position), " peak_n=", peak, " charge=", charge - rv.current_power)
		check(winch.linked() and moved > 2.0, "The winch drags a wreck to the RV")
		check(place.distance_to(rv.global_position) < 0.5 and rv.handbrake, "The parked RV holds while it pulls")
		check(peak < RecoveryWinch.MAX_FORCE * 0.5 and rv.current_power < charge, "The pull is well within the motor and costs charge")
	stage.free()
	await process_frame

## A shifted wreck stays where it was left when its tile comes back, and none is built inside a restored vehicle.
func _ledger() -> void:
	var stage := _stage()
	var field := _field(1)
	var entry := {"transform": Transform3D(Basis.IDENTITY, Vector3(0, 0.02, 0)), "id": "test:wreck", "scene": RoadWreck.SCENES[0]}
	var data := {"wrecks": [entry], "strips": []}
	var tile := func() -> RoadWreck:
		var chunk := ChunkGenerator.new()
		chunk.field = field
		stage.add_child(chunk)
		RoadSpawns.build_static(chunk, data)
		return chunk.get_node_or_null("RoadWreck")
	var first: RoadWreck = tile.call()
	await _seconds(0.2)
	first.global_position += Vector3(5, 0, 0)
	await _seconds(0.2)
	var left := first.global_position
	first.get_parent().free()
	var second: RoadWreck = tile.call()
	check(second.global_position.distance_to(left) < 0.05 and left.x > 4.0, "A shifted wreck stays shifted when its tile returns")
	second.get_parent().free()
	field.moved_wrecks.clear()
	field.kept_clear = [[Transform3D(Basis.IDENTITY, Vector3(1, 1, 0)), Vector3(2, 2, 6)]]
	check(tile.call() == null, "No wreck is built inside a restored vehicle")
	stage.free()
	await process_frame

## Creatures walk around a wreck, and through its old spot once it has been dragged away.
func _paths(chunk: ChunkGenerator, plot: Dictionary) -> void:
	var map := chunk.get_world_3d().navigation_map
	var ids: Array = plot.wrecks.map(func(entry: Dictionary) -> String: return entry.id)
	var wreck: RoadWreck = chunk.get_children().filter(func(node: Node) -> bool: return node is RoadWreck and node.id in ids)[0]
	var spot := wreck.global_position
	var away := func() -> float:
		var near := NavigationServer3D.map_get_closest_point(map, spot)
		return Vector2(near.x - spot.x, near.z - spot.z).length()
	var ready := await Wait.navigation_ready(self, [chunk])
	await _seconds(0.3)
	var before: float = away.call()
	wreck.global_position += Vector3.UP * 0.1 + wreck.global_basis.x * 9.0
	wreck.sleeping = false
	var cleared := await Wait.until(self, func() -> bool: return away.call() < 0.5, 20000, true)
	print("PATHS ready=", ready, " before_m=", before, " after_m=", away.call())
	check(ready and before > 0.7 and cleared, "Paths avoid a wreck and reopen after it is moved")

## The production RV over the finished tile: through a gap, or past a closed road.
func _drive(closed: bool) -> void:
	var site: Array = sites[closed]
	var field := _field(site[0])
	var plot: Dictionary = site[2]
	var line: PackedVector2Array = plot.line
	var host := Host.new()
	root.add_child(host)
	current_scene = host
	var chunk := ChunkGenerator.new()
	chunk.key = site[1]
	chunk.set_meta("skip_actors", true)
	host.add_child(chunk)
	await chunk.generate(field, POISpawner.new(), false)
	var wrecks: Array = chunk.get_children().filter(func(node: Node) -> bool: return node is RoadWreck)
	check(wrecks.size() >= plot.wrecks.size(), "The tile builds its wrecks")
	for wreck: RoadWreck in wrecks:
		check(wreck.name.begins_with("RoadWreck"), "Wrecks keep a name a staged scene can sweep")
		check(wreck.global_basis.y.y > 0.95 and absf(wreck.global_position.y - field.height_at(wreck.global_position.x, wreck.global_position.z)) < 0.25, "Wrecks lie on the ground, right side up")
	var first := 6
	var ahead := line[first].direction_to(line[first + 3])
	var basis := Basis(Vector3.UP, atan2(-ahead.x, -ahead.y))
	var axle := Vector3(line[first].x, field.height_at(line[first].x, line[first].y), line[first].y)
	var rv := PlaygroundStage.parked_rv(host, axle + Vector3.UP * 1.6)
	var rear := -INF
	for wheel: VehicleWheel3D in rv.find_children("Wheel_*", "VehicleWheel3D", true, false): rear = maxf(rear, rv.to_local(wheel.global_position).z)
	rv.global_transform = Transform3D(basis, axle + Vector3.UP * 1.6 - basis * Vector3(0, 0, rear))
	rv.reset_physics_interpolation()
	rv.allow_test_controls = true
	await _seconds(2.0)
	for wreck: RoadWreck in wrecks: wreck.sleeping = false
	await _seconds(1.0)
	var starts: Array = wrecks.map(func(wreck: RoadWreck) -> Vector3: return wreck.global_position)
	var hits: Array[float] = []
	rv.vehicle_impact.connect(func(_kind: Variant, _loss: float, damage: float) -> void: hits.append(damage))
	rv.set_engine_running(true)
	rv.set_handbrake(false)
	rv.set_gear(1)
	var goal := line.size() - 6
	var at := first
	var lean := 0.0
	for i in 60 * Engine.physics_ticks_per_second:
		var here := rv.to_global(Vector3(0, 0, rear))
		var flat := Vector2(here.x, here.z)
		while at < line.size() - 1 and flat.distance_to(line[at]) > flat.distance_to(line[at + 1]): at += 1
		if at >= goal: break
		var target := line[mini(at + 6, line.size() - 1)]
		if at + 6 >= line.size(): target = line[-1] + line[-2].direction_to(line[-1]) * (at + 7 - line.size())
		var local := rv.to_local(Vector3(target.x, here.y, target.y)) - Vector3(0, 0, rear)
		var turn := atan(wheelbase * -2.0 * local.x / Vector2(local.x, local.z).length_squared())
		var speed := rv.linear_velocity.length()
		var limit := lerpf(rv.max_steering, rv.max_steering * 0.3, clampf(speed / rv.max_speed, 0.0, 1.0))
		rv.control_override = {"throttle": clampf((2.5 - speed) * 0.8, 0.0, 1.0), "brake": clampf((speed - 3.2) * 0.3, 0.0, 1.0), "steering": clampf(turn / limit, -1.0, 1.0)}
		lean = maxf(lean, rad_to_deg(rv.global_basis.y.angle_to(Vector3.UP)))
		await physics_frame
	var shifted := 0.0
	for i in wrecks.size(): shifted = maxf(shifted, wrecks[i].global_position.distance_to(starts[i]))
	await _paths(chunk, plot)
	print("DRIVE closed=", closed, " seed=", site[0], " at=", line[line.size() / 2], " reached=", at, "/", goal, " hits=", hits, " shifted=", shifted, " lean_deg=", lean)
	check(at >= goal, "The RV drives around a closed road" if closed else "The RV drives through a gap")
	check(shifted < 0.05, "It touches no wreck on the way")
	host.queue_free()
	await process_frame
	await process_frame
