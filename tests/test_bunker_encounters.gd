extends SceneTree

const Placement := preload("res://world/instances/interior_content_placement.gd")
const SEEDS := [1, 2, 4, 9, 11, 13, 22, 42]
var statue_seeds: Array[int] = []
var failures: Array[String] = []
var species := {}
var missed_all := false
var overprints := 0


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, detail: String) -> void:
	if not ok:
		failures.append(detail)
		push_error("FAIL: " + detail)


func _run() -> void:
	for seed_value: int in SEEDS:
		await _check_seed(seed_value)
	check(overprints > 0 and overprints < SEEDS.size(), "Some fixed seeds hold an Overprint and some do not")
	var share: float = PoiInterior.PROFILE.content_rules.overprint_awake_share
	var up := range(400).filter(func(seed_value: int) -> bool: return InteriorContentGenerator.overprint_awake({"seed": seed_value}, share)).size()
	check(absf(up / 400.0 - share) < 0.1, "The share of Overprints that start awake follows its setting (%d of 400)" % up)
	check(species.size() == 2, "Fixed seeds cover Black Apparition and Raker encounters")
	check(1 in statue_seeds and 9 in statue_seeds and statue_seeds.size() < SEEDS.size(),
		"Fixed rolls include statues and layouts without one, got statues in %s" % [statue_seeds])
	await _check_barrel_outcome(0.0)
	await _check_barrel_outcome(1.0)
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
		_check_overprint(inside, seed_value) # Before the player comes in, when those that are awake move.
		_check_actors(inside, seed_value)
		_check_barrels(inside, seed_value)
		var saved := inside.snapshot()
		check(CheckpointSchema.poi_error({"bunker": saved}).is_empty(), "Seed %d serializes valid content" % seed_value)
		if seed_value in [2, 9, 11, 22]:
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
		if not (actor is Monster or actor is BlackApparition) or actor is BarrelMan: continue
		if actor is BronzeStatue:
			statue_seeds.append(seed_value)
			check(placement.can_approach(actor.global_position, 0.25), "Statue is reachable")
			if seed_value == 1:
				check(inside.entities.get_children().any(func(other: Node) -> bool:
					var enemy := other is Monster or other is BlackApparition or other is Overprint
					return other != actor and enemy and other.global_position.distance_to(actor.global_position) < 10.0),
					"Seed 1 places the statue within 10 m of another enemy")
			continue
		species[actor.scene_file_path] = true
		encountered += 1
		var room: PoiRoom
		for candidate in inside.rooms:
			if candidate.occupancy().grow(0.01).has_point(candidate.to_local(actor.global_position)):
				room = candidate
				break
		check(room != null and room != inside.rooms[0], "Seed %d has no encounter in the entry" % seed_value)
		if room == null: continue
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
	for actor in inside.entities.get_children():
		if not actor is Overprint: continue
		var expected_phases := [Overprint.Phase.PATROLLING, Overprint.Phase.LISTENING] if inside.overprint_starts_awake() else [Overprint.Phase.ASLEEP]
		check(actor.phase in expected_phases, "Seed %d has its Overprint up or asleep as rolled when the player comes in" % seed_value)
	player.free()
	missed_all = missed_all or expected == 0


func _check_overprint(inside: PoiInterior, seed_value: int) -> void:
	var found := inside.entities.get_children().filter(func(actor: Node) -> bool: return actor is Overprint)
	var rolled := InteriorContentGenerator.holds_overprint(inside.layout, Difficulty.monster_chance(inside.profile.content_rules.overprint_chance))
	var expected := rolled and Overprint.find_bed(inside) != null
	check(found.size() == int(expected), "Seed %d holds an Overprint only when it rolled one and has room for it" % seed_value)
	check(inside.has_node("OverprintTraces") == expected, "Seed %d has hand marks only where an Overprint lives" % seed_value)
	if found.is_empty(): return
	overprints += 1
	var deepest := InteriorLayout.floor_count(inside.layout) - 1
	check(deepest > 0 and inside.floor_at(found[0].global_position) == deepest, "Seed %d beds it down on the deepest of several floors" % seed_value)
	check(found[0].capture_bunker_state().woken == inside.overprint_starts_awake(), "Seed %d has it start awake only when it rolled so" % seed_value)
	check(inside.rooms.any(func(room: PoiRoom) -> bool: return BunkerLighting.is_dark(room) and room.occupancy().has_point(room.to_local(found[0].global_position + Vector3.UP))),
		"Seed %d hides it in the dark" % seed_value)
	var beds := OverprintBed.new(inside)
	for index in inside.rooms.size():
		if not inside.room_contains(index, found[0].global_position + Vector3.UP * 0.3): continue
		var gap := OverprintBed.gap(found[0].spine.points, beds.doorways_into(index))
		check(gap >= OverprintBed.DOOR_GAP, "Seed %d keeps its sleeping body out of the doorways, %.1f m away" % [seed_value, gap])


## Every barrel stands alone in a room that rolled one, and is what that room rolled.
## Returns how many rooms hold one. The jackpot may also be an Oil Barrel.
func _check_barrels(inside: PoiInterior, seed_value: int) -> int:
	var rolls := {}
	for roll in InteriorContentGenerator.new(inside).barrel_rolls(): rolls[roll.room] = roll
	var found := {}
	for actor in inside.entities.get_children():
		if not (actor is OilBarrel and actor.scene_file_path == OilBarrel.OIL_BARREL_SCENE or actor is BarrelMan): continue
		if actor is Item and actor.persistent_id == inside.content.cargo_id: continue
		var index := inside.rooms.find_custom(func(room: PoiRoom) -> bool: return room.occupancy().grow(0.01).has_point(room.to_local(actor.global_position)))
		check(rolls.has(index) and rolls[index].present, "Seed %d has a barrel only where a room rolled one" % seed_value)
		check(not found.has(index), "Seed %d puts at most one barrel in a room" % seed_value)
		found[index] = true
		if not rolls.has(index): continue
		check(rolls[index].mimic == (actor is BarrelMan), "Seed %d room %d holds the kind of barrel it rolled" % [seed_value, index])
		var foot: Vector3 = actor.global_position if actor is BarrelMan else actor.global_transform * actor.get_floor_placement_origin()
		check(absf(foot.y - inside.rooms[index].global_position.y) < 0.05, "Seed %d stands its barrel on the floor" % seed_value)
	return found.size()


## Force a barrel into every suitable room, all real or all Barrel Men.
func _check_barrel_outcome(barrel_man_chance: float) -> void:
	var rules := InteriorProfiles.BUNKER.content_rules
	var authored := Vector2(rules.barrel_chance, rules.barrel_man_chance)
	rules.barrel_chance = 1.0
	rules.barrel_man_chance = barrel_man_chance
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var inside := PoiInterior.new()
	viewport.add_child(inside)
	var built := await inside.build(SEEDS[0])
	check(built, "Build a bunker with forced barrels")
	if built:
		var wanted := InteriorContentGenerator.new(inside).barrel_rolls().size()
		var placed := _check_barrels(inside, SEEDS[0])
		check(wanted > 0 and placed == wanted, "All %d suitable rooms fit a barrel, got %d" % [wanted, placed])
		var saved := inside.snapshot()
		inside.free()
		inside = PoiInterior.new()
		viewport.add_child(inside)
		check(await inside.build(SEEDS[0], saved) and inside.snapshot() == saved, "Barrels and Barrel Men survive a return visit")
	rules.barrel_chance = authored.x
	rules.barrel_man_chance = authored.y
	viewport.queue_free()
	await process_frame
