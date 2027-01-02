extends SceneTree
## The old line in front of some relay stations: where trenches, mines, craters
## and tall grass may lie, and what they do to a person, a giant and the RV.
const TERRAIN_HOST := preload("res://tests/support/terrain_host.gd")
const PLAYER := preload("res://player/player.tscn")
const LIGHTHOUSE := preload("res://enemies/lighthouse_giant/lighthouse_giant.tscn")
const VEHICLE := preload("res://rv/new_rv.tscn")
const DemoProfile := preload("res://tests/playgrounds/support/dispatch_demo_profile.gd")
const SEEDS := 96
var failures: Array[String] = []
var field: WorldField
var grounds: RelayGrounds

func check(condition: bool, message: String) -> void:
	if condition: return
	failures.append(message)
	push_error("FAIL: " + message)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_layouts()
	_staged()
	if grounds != null: await _live()
	if failures.is_empty(): print("PASS: relay front")
	quit(0 if failures.is_empty() else 1)

func _layouts() -> void:
	var kept := 0
	var room := 0
	var covered := 0
	var dead := 0
	var craters := 0
	for value in SEEDS:
		var world := WorldField.new(value)
		var region := world.regions.plan(world.regions.relay_key(Vector2i.ZERO))
		var site := world.locations.relay(region)
		var at := world.grounds(site)
		var front := at.front
		var abandoned := world.relay_abandoned(site.id)
		check(abandoned or at.cover.is_empty(), "Only dead stations have tall grass to hide in")
		if site.walk > 0.0 and abandoned:
			dead += 1
			covered += int(not at.cover.is_empty())
		for stand in at.cover:
			check(at.gap(Vector2(stand.x, stand.y)) > 0.0 and site.walk_distance(at.world(Vector2(stand.x, stand.y))) > stand.z, "Tall grass stands beside the way in")
			for point in at.line.live: check(not at.covered(point, 0.0), "No live wire hides in the grass")
		var length := site.door_court.distance_to(site.connection)
		if site.walk > 0.0 and length >= RelayFront.LONG: room += 1
		if front.runs.is_empty():
			check(front.mines.is_empty() and front.craters.is_empty(), "Mines and craters belong to an old line")
			continue
		kept += 1
		craters += front.craters.size()
		check(length >= RelayFront.LONG, "Only a long walk has an old line")
		var again := WorldField.new(value)
		var copy := again.grounds(again.locations.relay(again.regions.plan(region.key))).front
		check(copy.runs == front.runs and copy.mines == front.mines and copy.craters == front.craters and copy.timber == front.timber, "An old line repeats from the seed")
		check(front.mines.size() >= RelayFront.MINES.x / 2, "The open ground holds mines (seed %d: %d)" % [value, front.mines.size()])
		for mine in front.mines:
			check(front.distance(mine) > RelayFront.LIP, "No mine lies in a trench")
			check(front._off_way(mine) >= RelayFront.SAFE, "One way through stays free of mines, wide enough for the RV")
			check(at.gap(mine) > 2.0 and not at.covered(mine, 0.0), "Mines keep off the court and the turn and never hide in grass")
			for breach in at.remains.breaches: check(breach.distance_to(mine) > 1.0, "No mine lies in a breach")
		for crater in front.craters: check(front.distance(crater) > RelayFront.REACH + StrikeCrater.REACH, "Craters keep away from the trenches")
		for i in front.way.size() - 1:
			for step in 11:
				check(front.dig(front.way[i].lerp(front.way[i + 1], step / 10.0)) > -0.3, "The way without mines never drops into a trench (seed %d)" % value)
		if grounds == null and abandoned:
			field = world
			grounds = at
	print("RELAY_FRONT kept=%d room=%d cover=%d/%d craters=%d" % [kept, room, covered, dead, craters])
	check(kept > 5 and kept < room, "Some long walks keep an old line (%d of %d)" % [kept, room])
	check(covered > dead * 0.35, "Many walks to dead stations have cover (%d of %d)" % [covered, dead])
	check(craters > kept * 2, "The shelling left craters")
	check(grounds != null, "The sample holds a dead station behind an old line")

## A staged scene grows grass at a station on the air, by the same rules.
func _staged() -> void:
	var world := WorldField.new(2, DemoProfile.new())
	var site := world.locations.relay(world.regions.plan(DemoProfile.HOME))
	var at := world.grounds(site)
	check(not world.relay_abandoned(site.id) and not at.cover.is_empty(), "The demo's first station is on the air and has tall grass")
	check(not at.remains.breaches.is_empty() and not at.line.live.is_empty(), "Its walk has a breached fence and a live wire")
	for point in at.line.live: check(not at.covered(point, 0.0), "No live wire hides in the demo's grass")
	for stand in at.cover: check(site.walk_distance(at.world(Vector2(stand.x, stand.y))) > stand.z, "The demo's grass stands beside the way in")

func _ground(at: Vector2) -> Vector3:
	var p := grounds.world(at)
	var query := PhysicsRayQueryParameters3D.create(Vector3(p.x, 200, p.y), Vector3(p.x, -50, p.y), 1)
	var hit := root.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("position", Vector3.INF)

func _live() -> void:
	var world := TERRAIN_HOST.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	var front := grounds.front
	var box := AABB(grounds.site.building.origin, Vector3.ZERO)
	for point: Vector2 in front.runs[0]:
		var p := grounds.world(point)
		box = box.expand(Vector3(p.x, 0, p.y))
	var fields: Array[MineField] = []
	var planned := 0
	var craters := 0
	for key in field.tiles.covering(box.grow(30.0), field.profile):
		var chunk := ChunkGenerator.new()
		chunk.set_meta("skip_actors", true)
		chunk.key = key
		world.add_child(chunk)
		await chunk.generate(field, POISpawner.new(), false)
		for child in chunk.get_children():
			if child is MineField:
				fields.append(child)
				planned += child.mines.size()
				child.set_physics_process(false)
			craters += int(child is StrikeCrater)
	check(planned >= front.mines.size() * 0.7, "The tiles lay the planned mines (%d of %d)" % [planned, front.mines.size()])
	var player: CharacterBody3D = PLAYER.instantiate()
	world.add_child(player)
	player.set_physics_process(false)
	for i in 3: await physics_frame
	await _hide(world, player)
	await _mines(world, player, fields)

## Every open stretch of the trench hides a crouching person and lets them out again.
func _hide(world: Node3D, player: CharacterBody3D) -> void:
	var front := grounds.front
	var giant: LighthouseGiant = LIGHTHOUSE.instantiate()
	giant.set_physics_process(false)
	world.add_child(giant)
	await physics_frame
	var lamp := giant.beam.global_position.y - giant.global_position.y
	var spots := 0
	var hidden := 0
	var seen := 0
	var shielded := 0
	var out := 0
	var blast := DispatchNetwork.rules().blast()
	for i in range(1, front.runs[0].size() - 1):
		var middle := front.runs[0][i].lerp(front.runs[0][i + 1], 0.5)
		if front.dig(middle) > -RelayFront.DEPTH * 0.9: continue
		spots += 1
		var along := front.runs[0][i].direction_to(front.runs[0][i + 1])
		var aside := along.orthogonal()
		var low := _ground(middle)
		var top := _ground(middle + aside * RelayFront.LIP)
		check(top.y - low.y > 1.2, "The trench is deep enough to crouch in (%.2f m)" % (top.y - low.y))
		player.global_position = low + Vector3.UP * (player.global_position.y - player.feet_position().y + 0.03)
		player.crouching = true
		player._apply_body_collision()
		for frame in 45: await process_frame # The body sinks into the crouch.
		# Only directions that show the open spoil count, so no hill does the trench's work.
		var trench := player.global_position
		var spoil := _ground(middle + aside * RelayFront.LIP) + trench - low
		for turn in 16:
			var far := _ground(middle + Vector2.from_angle(TAU * turn / 16.0) * 75.0)
			# Straight along the trench anything sees in, and the building is no place for a giant.
			if absf(Vector2.from_angle(TAU * turn / 16.0).dot(aside)) < 0.5 or not far.is_finite() or far.y > low.y + 12.0: continue
			giant.global_position = far
			for frame in 2: await process_frame
			player.global_position = spoil
			player.force_update_transform()
			if not giant.can_see(player, player.execution_contact_position()): continue
			seen += 1
			player.global_position = trench
			player.force_update_transform()
			hidden += int(not giant.can_see(player, player.execution_contact_position()))
		player.global_position = trench
		await physics_frame
		for side: float in [-1.0, 1.0]:
			var up := grounds.world(middle + aside * side * 8.0)
			var origin := _ground(middle + aside * side * 8.0) + Vector3.UP * 0.6
			var excluded: Array[RID] = []
			var sample := BarrelExplosion._visible_surface(giant, player, origin, excluded, true)
			shielded += int(sample.get("distance", INF) >= blast.blast_radius)
		# Walk up one of the two walls.
		player.crouching = false
		player._apply_body_collision()
		for side: float in [-1.0, 1.0]:
			player.global_position = low + Vector3.UP * (player.global_position.y - player.feet_position().y + 0.05)
			var goal := grounds.world(middle + aside * side * (RelayFront.LIP + 1.5))
			for frame in 150:
				var way := Vector3(goal.x - player.global_position.x, 0, goal.y - player.global_position.z)
				if way.length() < 0.4: break
				player.velocity = way.normalized() * 3.0 + Vector3.UP * (player.velocity.y - 0.3 if not player.is_on_floor() else -0.5)
				player.move_and_slide()
				await physics_frame
			if Vector2(goal.x - player.global_position.x, goal.y - player.global_position.z).length() < 0.6:
				out += 1
				break
	giant.queue_free()
	print("RELAY_FRONT_TRENCH spots=%d hidden=%d shielded=%d seen=%d out=%d lamp=%.1f" % [spots, hidden, shielded, seen, out, lamp])
	check(spots >= 2, "The long trench has open stretches")
	check(seen > spots * 2 and hidden > seen * 0.5, "Crouching in a trench hides from most distant places a giant sees its spoil from (%d of %d)" % [hidden, seen])
	check(shielded >= spots * 2 * 0.75, "A trench wall stops the blast of a near miss (%d of %d)" % [shielded, spots * 2])
	check(out == spots, "Whoever falls in walks out again (%d of %d)" % [out, spots])

func _teammate_mine(world: Node3D, player: CharacterBody3D, patch: MineField, fuse: Vector3, lift: float) -> void:
	var mate: CharacterBody3D = PLAYER.instantiate()
	mate.controls = RemoteControls.new()
	world.add_child(mate)
	mate.set_physics_process(false)
	var model := Node3D.new()
	patch.add_child(model)
	patch._models["teammate"] = model
	patch.mines.append({"id": "teammate", "pose": Transform3D(Basis.IDENTITY, fuse)})
	await physics_frame # The other body has left the spot.
	mate.global_position = fuse + Vector3.UP * (lift + 0.2)
	for frame in 40:
		mate.velocity = Vector3.DOWN * 2.0
		mate.move_and_slide()
		await physics_frame
		if field.spent_mines.has("teammate"): break
	check(field.spent_mines.has("teammate") and mate.current_player_health < mate.max_player_health, "A teammate's step sets a mine off under them")
	check(player.current_player_health == player.max_player_health, "It spares the player who is far away")
	mate.queue_free()

func _mines(world: Node3D, player: CharacterBody3D, fields: Array[MineField]) -> void:
	fields.sort_custom(func(a: MineField, b: MineField) -> bool: return a.mines.size() > b.mines.size())
	var patch := fields[0]
	check(patch.mines.size() >= 3, "One tile holds enough mines to try")
	if patch.mines.size() < 3: return
	var away := patch.global_position + Vector3(0, 500, 0)
	var lift: float = player.global_position.y - player.feet_position().y
	# A foot.
	var id: String = patch.mines[0].id
	var fuse: Vector3 = patch.mines[0].pose.origin
	check(patch.touched(fuse + Vector3(0.9, 0, 0), fuse + Vector3(0.9, 0, 0), MineField.TREAD) < 0, "A step beside a mine is safe")
	check(patch.touched(fuse + Vector3.UP, fuse + Vector3.UP, MineField.TREAD) < 0, "Jumping over a mine is safe")
	var health: float = player.current_player_health
	player.damage_cooldown = 0.0
	player.global_position = fuse + Vector3.UP * (lift + 0.2)
	patch.set_physics_process(true)
	for frame in 40:
		player.velocity = Vector3.DOWN * 2.0
		player.move_and_slide()
		await physics_frame
		if field.spent_mines.has(id): break
	check(field.spent_mines.has(id), "Stepping on a mine sets it off")
	check(player.current_player_health < health and player.current_player_health > 0.0, "A mine hurts badly but does not kill a healthy person")
	check(player.body_state.has_part(&"left_leg") and player.body_state.has_part(&"right_leg"), "A mine takes no limb")
	player.global_position = away
	player.current_player_health = health
	await _teammate_mine(world, player, patch, fuse, lift)
	# Something thrown.
	var next: Dictionary = patch.mines[0]
	var stone := load("res://props/battery.tscn").instantiate() as RigidBody3D
	world.add_child(stone)
	stone.global_position = next.pose.origin + Vector3.UP * 2.5
	for frame in 90:
		await physics_frame
		if field.spent_mines.has(next.id): break
	check(field.spent_mines.has(next.id), "An item thrown on a fuse sets it off")
	stone.queue_free()
	# A tire.
	var last: Dictionary = patch.mines[0]
	var rig: Node3D = VEHICLE.instantiate()
	world.add_child(rig)
	var chassis: Chassis = rig if rig is Chassis else rig.find_children("*", "Chassis", true, false)[0]
	var wheel: VehicleWheel3D = chassis.installed_wheels[0]
	var offset := chassis.global_position - wheel.global_position
	chassis.global_position = last.pose.origin + Vector3(offset.x, offset.y + wheel.wheel_radius + 0.35, offset.z)
	var armed := patch.mines.duplicate()
	patch.mines.clear()
	for frame in 240:
		await physics_frame
		if frame > 60 and wheel.is_in_contact(): break
	check(wheel.is_in_contact(), "The RV stands on the ground")
	last.pose.origin = wheel.get_contact_point()
	patch.mines.assign(armed)
	for frame in 5: await physics_frame
	check(field.spent_mines.has(last.id), "A tire sets a mine off")
	check(range(4).any(func(slot: int) -> bool: return chassis.wheel_health[slot] <= 0.0), "The tire that rolled over it is flat")
	rig.queue_free()
	# Gone for good.
	var chunk := patch.get_parent() as ChunkGenerator
	var rebuilt := ChunkGenerator.new()
	rebuilt.field = field
	MineField.build(rebuilt, ChunkGenerator.plan(field, chunk.key).remains.front.mines)
	var fresh := rebuilt.get_node_or_null("MineField") as MineField
	check(fresh != null and fresh.mines.all(func(item: Dictionary) -> bool: return not field.spent_mines.has(item.id)), "A mine that went off stays gone when its tile returns")
	rebuilt.free()
