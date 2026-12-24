extends SceneTree

const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const Placement := preload("res://world/instances/interior_content_placement.gd")
const SEEDS := [1, 2, 4, 11, 13, 22, 42]
var failures: Array[String] = []
var species := {}
var missed_all := false


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, detail: String) -> void:
	if not ok:
		failures.append(detail)
		push_error("FAIL: " + detail)


func _run() -> void:
	for seed_value: int in SEEDS:
		await _check_seed(seed_value)
	check(species.size() == 3, "Fixed seeds cover all three species")
	check(missed_all, "At least one fixed seed has no encounters")
	if failures.is_empty(): print("PASS: bunker encounter rolls, placement and snapshot replay")
	quit(int(not failures.is_empty()))


func _check_seed(seed_value: int) -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var inside := PoiInterior.new()
	viewport.add_child(inside)
	var built := await inside.build(seed_value)
	check(built, "Build bunker seed %d" % seed_value)
	if built:
		var floor_count := InteriorLayout.floor_count(inside.layout)
		check(inside.generators.size() == mini(2, floor_count), "One generator on each of the first two existing floors")
		for level in inside.generators.size():
			var generator := inside.generators[level]
			check(inside.floor_at(generator.global_position) == level, "The generator belongs to its own floor")
		_check_navigation(inside, seed_value)
		_check_actors(inside, seed_value)
		var saved := inside.snapshot()
		check(CheckpointSchema.poi_error({"bunker": saved}).is_empty(), "Seed %d serializes valid content" % seed_value)
		if seed_value in [2, 11]:
			inside.free()
			inside = PoiInterior.new()
			viewport.add_child(inside)
			var restored := await inside.build(seed_value, saved)
			check(restored and inside.snapshot() == saved, "Restoring seed %d preserves all actors and content state" % seed_value)
	viewport.queue_free()
	await process_frame


## Stairs stack two walkable levels. A bake that joins them lets monsters path up
## through a landing from the recess below it.
func _check_navigation(inside: PoiInterior, seed_value: int) -> void:
	var mesh := inside.navigation.navigation_mesh
	var vertices := mesh.get_vertices()
	var steepest := 0.0
	for index in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(index)
		for i in polygon.size():
			var edge := vertices[polygon[i]] - vertices[polygon[(i + 1) % polygon.size()]]
			if absf(edge.y) > mesh.agent_height * 0.5: steepest = maxf(steepest, atan2(absf(edge.y), Vector2(edge.x, edge.z).length()))
	check(rad_to_deg(steepest) <= mesh.agent_max_slope + 5.0, "Seed %d has no navigation shortcut between stacked levels, steepest %.0f°" % [seed_value, rad_to_deg(steepest)])


func _check_actors(inside: PoiInterior, seed_value: int) -> void:
	var distances := InteriorLayout.distances(inside.layout)
	var farthest := 0.0
	for index in InteriorContentGenerator.eligible_rooms(inside.layout, inside.profile):
		farthest = maxf(farthest, distances[index])
	var opportunities := InteriorContentGenerator.new(inside).encounter_opportunities(distances, farthest)
	var expected := opportunities.filter(func(roll): return roll.success).size()
	var encountered := 0
	var placement := Placement.new(inside, RandomNumberGenerator.new())
	for actor in inside.entities.get_children():
		if not (actor is Monster or actor is BlackApparition): continue
		species[actor.scene_file_path] = true
		encountered += 1
		var room: PoiRoom
		for candidate in inside.rooms:
			if candidate.occupancy().grow(0.01).has_point(candidate.to_local(actor.global_position)):
				room = candidate
				break
		check(room != null and room != inside.rooms[0], "Seed %d has no encounter in the entry" % seed_value)
		if room == null: continue
		if actor is BarrelMan:
			var drums := Furniture.oil_drum_group(room)
			check(drums.size() == 2 and actor.global_position.is_equal_approx((drums[0].global_position + drums[1].global_position) * 0.5),
				"Barrel Man takes the middle slot of a real drum row")
			check(placement.can_approach(actor.global_position + actor.global_basis.z * 0.8, 0.65), "The drum row is reachable")
		else:
			check(room.get_meta(&"bunker_dark", false), "Black Apparition and Raker start in dark rooms")
			check(placement.can_approach(actor.global_position, 0.55), "The encounter is reachable")
		if actor is Raker:
			var distance: float = actor.wander_target_position.distance_to(actor.global_position)
			check(distance >= actor.wander_min_distance - 0.001 and distance <= actor.wander_max_distance + 0.001,
				"Raker's first wander target is relative to its generated spawn")
		if actor is BlackApparition:
			check(actor.placed_in_bunker and actor.phase == BlackApparition.Phase.OBSERVING, "Black Apparition starts preplaced and observing")
	check(encountered == expected, "Seed %d spawns all %d successful rolls, got %d" % [seed_value, expected, encountered])
	var player := CharacterBody3D.new()
	inside.add_child(player)
	inside.bind_player(player, null, int(inside.layout.seed), 1)
	check(not inside.has_node("BlackApparitionEncounter"), "Bunkers omit the apparition timer")
	player.free()
	missed_all = missed_all or expected == 0
