extends SceneTree
const Streamer := preload("res://tests/support/grid_streamer.gd")
const Wait := preload("res://tests/support/test_wait.gd")
const GiantRoute := preload("res://enemies/slender_speaker/slender_speaker_route.gd")
var failed := false

func _init() -> void:
	run.call_deferred()

func check(ok: bool, description: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + description)

func run() -> void:
	var layout := ChunkLayout.new()
	var profile := WorldProfile.new()
	var length := profile.chunk_length
	var initial := layout.window(Vector2i.ZERO, profile)
	var complete := {}
	var ids := {}
	for key in initial:
		var rect := layout.rect(key, profile)
		var center := rect.get_center()
		check(layout.at(Vector3(center.x, 0, center.y), profile) == key, "Signed key round trip")
		complete[key] = true
		for id in [TreeImpact.forest_id(key, 1), TreeImpact.shrub_id(key, 1)]:
			check(not ids.has(id), "Unique destruction id")
			ids[id] = true
	check(TreeImpact.valid_ledger(ids) and not TreeImpact.valid_ledger({"forest:1:1": true}), "Ledger requires both coordinates")
	var corner := AABB(Vector3(-1, 0, -1), Vector3(2, 2, 2))
	check(layout.covering(corner, profile).size() == 4, "Salvage straddling a corner pins all four floors")
	check(layout.corridor(Vector2i.ZERO, Vector2i(-1, 1)).size() == 3, "Diagonal pursuit retains both sides of the corner")
	var origin := Vector3(length / 2, 0, -length / 2)
	complete.erase(Vector2i(1, 1))
	complete[Vector2i(12, 12)] = true
	check(is_equal_approx(layout.clearance(origin, complete, profile), length / sqrt(2.0)), "A diagonal gap limits visibility despite a distant island")
	for step in layout.neighbours(Vector2i.ZERO):
		var next := layout.window(step, profile)
		var missing := next.filter(func(key): return key not in initial)
		check(missing.size() == (9 if step.x and step.y else 5), "Cardinal and diagonal window delta")
	var ahead := layout.rect(Vector2i(3, 0), profile)
	var eye := Vector2(length, -length / 2)
	var reach := WorldAtmosphereProfile.new().landscape_end
	check(is_equal_approx(ChunkLayout.arrival(ahead, eye, Vector2(20, 0), reach), (2 * length - reach) / 20), "Forward visibility deadline")
	check(is_inf(ChunkLayout.arrival(ahead, eye, Vector2(-20, 0), reach)), "Turn invalidates deadline")
	for empty in [true, false]:
		var world := Node3D.new()
		world.set_meta("entity_domain", true)
		root.add_child(world)
		current_scene = world
		var anchor := Node3D.new()
		anchor.position = origin
		world.add_child(anchor)
		var generator := Streamer.new()
		generator.empty = empty
		generator.player = anchor
		generator.profile.stream_radius = 1
		world.add_child(generator)
		# Rendered highway measurements suppress actors throughout streaming.
		# Exercise that branch here as well, without requiring a renderer.
		generator.restoring_entities = true
		generator._process(0.0)
		check(generator._wanted.size() == generator.active_chunks.size(), "Restore mode retains the full window without encounter previews")
		generator.restoring_entities = false
		if await Wait.generator_idle(self, generator):
			for map: RID in [world.get_world_3d().navigation_map, generator.giant_navigation_map]:
				for step in layout.neighbours(Vector2i.ZERO):
					var goal: Vector3 = origin + Vector3(step.x, 0, -step.y) * length
					goal.y = generator.field.height_at(goal.x, goal.z)
					var path := NavigationServer3D.map_get_path(map, origin, goal, true)
					check(not path.is_empty() and path[-1].distance_to(goal) < 2.0, "Navigation reaches %s empty=%s giant=%s" % [step, empty, map == generator.giant_navigation_map])
			_check_giant_seams(generator)
			if not empty:
				# The original triangle collider missed both points in a stationary world.
				var space := world.get_world_3d().direct_space_state
				for x in [78.00002, 108.0, 150.0, 0.0, -75.0]:
					var ray := PhysicsRayQueryParameters3D.create(Vector3(x, 4, -75), Vector3(x, -6, -75), 1)
					var hit := space.intersect_ray(ray)
					check(not hit.is_empty() and absf(hit.position.y - generator.field.height_at(x, -75)) < 0.01, "Ground ray at x=%s" % x)
				await encounter(generator, anchor)
				await revisit(generator, anchor)
		else: check(false, "Both navigation layers publish")
		world.queue_free()
		await process_frame
	if not failed: print("PASS: signed grid, dual navigation, fog encounter and release")
	quit(1 if failed else 0)

## Ground walkable on both sides of a tile border must also connect across it.
func _check_giant_seams(generator: Streamer) -> void:
	var map := generator.giant_navigation_map
	var side := generator.profile.chunk_length
	var crossings := 0
	var cut := 0
	for entry in generator.active_chunks:
		for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
			if not generator.active_chunks.any(func(other): return other.key == entry.key + step): continue
			var rect: Rect2 = entry.bounds
			for along in range(4, int(side) - 3, 2):
				var border := Vector3(rect.end.x, 0, rect.position.y + along) if step.x else Vector3(rect.position.x + along, 0, rect.position.y)
				var across := Vector3.RIGHT if step.x else Vector3.FORWARD
				var ends: Array[Vector3] = []
				for offset: float in [-0.7, 0.7]:
					var point := border + across * offset
					point.y = generator.field.height_at(point.x, point.z)
					var surface := GiantRoute.surface(map, point)
					if (surface - point).slide(Vector3.UP).length() < 0.05: ends.append(surface)
				if ends.size() < 2: continue
				crossings += 1
				var path := NavigationServer3D.map_get_path(map, ends[0], ends[1], true)
				var length := 0.0
				for i in range(1, path.size()): length += (path[i] - path[i - 1]).slide(Vector3.UP).length()
				if path.is_empty() or path[-1].distance_to(ends[1]) > 0.5 or length > 5.0: cut += 1
	check(crossings > 0 and cut <= crossings * 0.05, "Giant navigation connects along tile borders (%d of %d cut)" % [cut, crossings])

func encounter(generator: Streamer, anchor: Node3D) -> void:
	generator.fog = true
	var spawned := await Wait.until(self, func(): return get_first_node_in_group("slender_speaker") != null, 30000, true)
	check(spawned, "Distant candidate gets collision and navigation")
	if not spawned: return
	var giant := get_first_node_in_group("slender_speaker") as SlenderSpeaker
	giant.set_physics_process(false)
	var key := generator.layout.at(giant.position, generator.profile)
	await _check_charge_ground(generator, giant, key)
	check(key not in generator.generated_keys and giant.position.distance_to(anchor.position) > generator.visibility, "Preview has no ordinary actors")
	# Keep the target visible to locomotion regardless of perception tuning.
	var dt := 1.0 / Engine.physics_ticks_per_second
	for i in range(Engine.physics_ticks_per_second * 8):
		await physics_frame
		giant._move_swept(giant._navigate(anchor.position, giant.settings.chase_speed, dt), dt)
		if generator.layout.at(giant.position, generator.profile) != key: break
	check(generator.layout.at(giant.position, generator.profile) == key + Vector2i.LEFT, "Giant follows a real path across the X seam")
	check(key in generator.protected_keys(anchor.position), "Pursuit protects neighbouring floor")
	anchor.position = giant.position + Vector3.LEFT * (SlenderSpeakerSpawns.ACTIVE_DISTANCE + 1)
	generator._despawn_entities_behind(anchor.position)
	check(giant.is_queued_for_deletion() and key not in generator.protected_keys(anchor.position), "Out-of-range giant releases floor")
	check(await Wait.until(self, func(): return generator.active_chunks.all(func(entry): return entry.node.charge_navigation == null), 30000, true), "Trunkless ground goes with its giant")
	anchor.position = Vector3(75, 0, -75)
	check(await Wait.until(self, func(): return not generator.building and generator.queued.is_empty() and generator.active_chunks.size() == 9, 30000, true), "All extra cells retire")

## Around a giant, a second map holds the same ground without tree trunks.
func _check_charge_ground(generator: Streamer, giant: SlenderSpeaker, key: Vector2i) -> void:
	var tiles := generator.layout.span(key, key, 1)
	var ground := func() -> Array:
		return generator.active_chunks.filter(func(entry): return entry.node.charge_navigation != null).map(func(entry): return entry.key)
	check(await Wait.until(self, func(): return tiles.all(func(tile): return tile in ground.call()), 60000, true), "Trunkless ground covers the giant's tile and its neighbours")
	check(ground.call().size() == tiles.size(), "Tiles away from the giant bake no trunkless ground (%d)" % ground.call().size())
	var maps: Array[RID] = [generator.giant_navigation_map, generator.charge_navigation_map]
	for i in 10: await physics_frame
	var trees := generator.field.trees(key)
	var opened := 0
	for tree: Dictionary in trees:
		var trunk: Vector3 = tree.point
		if GiantRoute.covers(maps[0], trunk) and (GiantRoute.surface(maps[0], trunk) - trunk).slide(Vector3.UP).length() < 0.05: continue
		if (GiantRoute.surface(maps[1], trunk) - trunk).slide(Vector3.UP).length() < 0.05: opened += 1
	check(trees.size() > 0 and opened >= trees.size() * 0.95, "Trunks block the weaving map only (%d of %d)" % [opened, trees.size()])
	# Straight through the trees and over a tile border, the charge route is the shorter one.
	var from := giant.position
	var to := from + Vector3(-1, 0, 0) * generator.profile.chunk_length + Vector3(0, 0, 30)
	to.y = generator.field.height_at(to.x, to.z)
	var lengths: Array[float] = []
	for map in maps:
		var path := NavigationServer3D.map_get_path(map, GiantRoute.surface(map, from), GiantRoute.surface(map, to), true)
		check(not path.is_empty() and (path[-1] - to).slide(Vector3.UP).length() < 2.0, "Giant route crosses the border, charge=%s" % (map == maps[1]))
		var length := 0.0
		for i in range(1, path.size()): length += (path[i] - path[i - 1]).slide(Vector3.UP).length()
		lengths.append(length)
	check(lengths[1] <= lengths[0] + 0.1 and lengths[1] < (to - from).slide(Vector3.UP).length() * 1.02, "The charge runs straight: %.1f m, weaving %.1f m" % [lengths[1], lengths[0]])
	giant.phase = SlenderSpeaker.Phase.CHASE
	check(giant._travel_map(to, 0.0) == maps[1], "A hunting giant uses the trunkless ground in the streamed world")
	giant._charge_check_seconds = 0.0
	check(giant._travel_map(from + Vector3.LEFT * generator.profile.chunk_length * 4.0, 0.0) == maps[0], "A goal beyond the trunkless ground keeps the weaving map")
	giant.phase = SlenderSpeaker.Phase.PATROL

func revisit(generator: Streamer, anchor: Node3D) -> void:
	var container := WorldEntities.get_container(generator)
	var item := preload("res://props/scrap.tscn").instantiate() as Item
	container.add_child(item)
	item.position = Vector3(-75, 3, -75)
	var identity := item.persistent_id
	var key := generator.layout.at(item.position, generator.profile)
	var original := anchor.position
	var tree_id := TreeImpact.forest_id(key, 0)
	generator.field.destroyed_trees[tree_id] = true
	anchor.position.x += generator.profile.chunk_length
	await physics_frame
	check(await Wait.until(self, func(): return generator.dormant_items.has(key), 10000, true), "Negative column owns its dormant item")
	anchor.position = original
	check(await Wait.until(self, func(): return generator.queued.is_empty() and not generator.building and generator.dormant_items.is_empty() and generator.active_chunks.size() == 9, 30000, true), "Turn cancels stale work and restores the original window")
	check(await Wait.generator_idle(self, generator), "Both maps republish after return")
	var matches := container.get_children().filter(func(child): return child is Item and child.persistent_id == identity)
	check(matches.size() == 1, "X-only return restores an item once")
	var owners := generator.active_chunks.filter(func(entry): return entry.key == key)
	check(owners.size() == 1 and not owners[0].node._tree_index_starts.has(tree_id), "Rebuilt cell omits the destroyed trunk from navigation")
