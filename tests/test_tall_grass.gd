extends SceneTree
## Grass taller than a person: seeded stands, the ground kept free of it, hiding
## from the Slender Speaker, and the track an RV leaves.
const GIANT := preload("res://enemies/slender_speaker/slender_speaker.tscn")
const LIGHTHOUSE := preload("res://enemies/lighthouse_giant/lighthouse_giant.tscn")
const PLAYER := preload("res://player/player.tscn")
const VEHICLE := preload("res://rv/new_rv.tscn")
const TERRAIN_HOST := preload("res://tests/support/terrain_host.gd")
const OPEN_SITES := preload("res://tests/support/open_sites.gd")
const SEED := 7
const STANDING := GrassStands.Cover.STANDING
var failures: Array[String] = []
var field: WorldField

func _init() -> void: run.call_deferred()

func check(ok: bool, message: String) -> void:
	if ok or message in failures: return
	failures.append(message)
	push_error("FAIL: " + message)

func run() -> void:
	BiomeCatalog.biomes()
	field = WorldField.new(SEED)
	_pattern()
	var home := _placement()
	if home != Vector2i.MAX: await _live(home)
	if failures.is_empty(): print("PASS: tall grass placement, exclusions, hiding and RV tracks")
	quit(0 if failures.is_empty() else 1)

func _pattern() -> void:
	var again := GrassStands.new(WorldField.new(SEED).regions)
	var other := GrassStands.new(WorldField.new(SEED + 1).regions)
	var counts := {GrassStands.Cover.NONE: 0, GrassStands.Cover.LANE: 0, STANDING: 0}
	var same := true
	var changed := false
	var kept := 0
	for j in 150:
		for i in 150:
			var p := Vector2(900 + i * 3.0, -900 - j * 3.0)
			var kind := field.grass.pattern(p, 1.0)
			counts[kind] += 1
			same = same and kind == again.pattern(p, 1.0)
			changed = changed or kind != other.pattern(p, 1.0)
			if kind == STANDING and field.grass.pattern(p + Vector2(GrassStands.STEP, 0), 1.0) == STANDING: kept += 1
			check(field.grass.pattern(p, 0.0) == GrassStands.Cover.NONE, "Unsuitable ground grows no tall grass")
	check(same and changed, "Stands come from the world seed")
	check(counts[STANDING] > 0 and counts[GrassStands.Cover.LANE] > 0, "Stands hold trodden lanes and gaps")
	check(counts[GrassStands.Cover.NONE] > counts[STANDING], "Most suitable ground stays open")
	check(kept > counts[STANDING] * 0.85, "Tall grass stands together instead of scattering")

func _wanted(p: Vector2) -> bool:
	return field.grass.pattern(p, GrassStands.suitability(field, p)) != GrassStands.Cover.NONE

## Tiles where the pattern alone would grow over a road, a site or water, plus
## the tile with the widest stand, which is returned.
func _placement() -> Vector2i:
	var wanted := {"road": {}, "site": {}, "water": {}, "open": {}}
	for key: Vector2i in OPEN_SITES.spiral(14):
		var rect := field.tiles.rect(key, field.profile)
		var hits := {"road": 0, "site": 0, "water": 0, "open": 0}
		for road in field.locations.roads_in(rect):
			for p: Vector2 in road.points:
				if rect.has_point(p) and _wanted(p): hits.road += 1
		for site in field.locations.touching(key):
			var lot := Rect2(site.bounds.position.x, site.bounds.position.z, site.bounds.size.x, site.bounds.size.z)
			for i in 24:
				var p := lot.position + lot.size * Vector2(i % 6 / 5.0, i / 6 / 3.0)
				if rect.has_point(p) and site.distance_to(p) < GrassStands.SITE_CLEARANCE and _wanted(p): hits.site += 1
		for i in 36:
			var p := rect.position + (Vector2(i % 6, i / 6) + Vector2(0.5, 0.5)) * rect.size / 6.0
			if not _wanted(p): continue
			hits["water" if is_finite(field.terrain(p).water_height) else "open"] += 1
		for reason: String in hits:
			if hits[reason] > 0: wanted[reason][key] = hits[reason]
	var tiles: Array[Vector2i] = []
	for reason: String in wanted:
		var ranked: Array = wanted[reason].keys()
		ranked.sort_custom(func(a, b): return wanted[reason][a] > wanted[reason][b])
		for key: Vector2i in ranked.slice(0, 2):
			if key not in tiles: tiles.append(key)
	var cut := {"road": 0, "site": 0, "water": 0}
	var best := Vector2i.MAX
	var most := 0
	for key in tiles:
		var plan := ChunkGenerator.plan(field, key)
		var grass: GrassStands.Plan = plan.grass
		if grass == null: continue
		var standing := 0
		for cell in grass.cover.size():
			var p := grass.origin + Vector2(cell % grass.side + 0.5, cell / grass.side + 0.5) * grass.step
			if grass.cover[cell] == GrassStands.Cover.NONE:
				# Sample only cells the pattern wanted, to see what took them out.
				if cell % 3 or field.grass.pattern(p, GrassStands.suitability(field, p)) == GrassStands.Cover.NONE: continue
				var why := field.surface(p.x, p.y)
				if is_finite(why.water_height): cut.water += 1
				elif why.road.distance < why.road.width * 0.5 + GrassStands.ROAD_CLEARANCE: cut.road += 1
				elif _site_distance(key, p) < GrassStands.SITE_CLEARANCE: cut.site += 1
				continue
			if grass.cover[cell] == STANDING: standing += 1
			if cell % 5: continue
			var sample := field.surface(p.x, p.y)
			check(not sample.reserved and not sample.occupied, "Tall grass keeps off reserved ground at %s" % p)
			check(not is_finite(sample.water_height), "Tall grass keeps out of water at %s" % p)
			# The clearance is read from the terrain lattice, one step coarse.
			check(sample.road.distance > sample.road.width * 0.5 + GrassStands.ROAD_CLEARANCE * 0.5, "Tall grass keeps off roads at %s" % p)
			check(_site_distance(key, p) >= GrassStands.SITE_CLEARANCE, "Tall grass keeps off sites at %s" % p)
			check(maxf(absf(p.x), absf(p.y)) >= field.profile.region_size * 0.5, "The opening region grows no tall grass")
			check(sample.biome.amount(&"tall_grass_stands") > 0.0, "Only suited biomes grow tall grass")
		for batch in grass.batches:
			for i in batch.count:
				var tall := Vector3(batch.buffer[i * 12 + 1], batch.buffer[i * 12 + 5], batch.buffer[i * 12 + 9])
				if tall.normalized().y > 0.99: check(tall.y >= GrassStands.HEIGHT.x and tall.y <= GrassStands.HEIGHT.y, "Standing stems keep their height range")
		if standing > most:
			most = standing
			best = key
	check(best != Vector2i.MAX, "Seed %d grows tall grass" % SEED)
	for reason: String in cut: check(cut[reason] > 0, "The fixture has a stand cut short by a %s" % reason)
	if best != Vector2i.MAX:
		var fresh := ChunkGenerator.plan(WorldField.new(SEED), best)
		var known := ChunkGenerator.plan(field, best)
		check(fresh.grass.cover == known.grass.cover and fresh.grass.slots == known.grass.slots, "A fresh world plans the same stand")
		for i in known.grass.batches.size(): check(fresh.grass.batches[i].buffer == known.grass.batches[i].buffer, "A fresh world plants the same stems")
	print("TALL_GRASS tiles=%d cut=%s best=%s standing=%d" % [tiles.size(), cut, best, most])
	return best

func _site_distance(key: Vector2i, p: Vector2) -> float:
	var nearest := INF
	for site in field.locations.touching(key): nearest = minf(nearest, site.distance_to(p))
	return nearest

func _tile(world: Node3D, key: Vector2i) -> ChunkGenerator:
	var chunk := ChunkGenerator.new()
	chunk.set_meta("skip_actors", true)
	chunk.key = key
	world.add_child(chunk)
	await chunk.generate(field, POISpawner.new(), false)
	return chunk

func _live(key: Vector2i) -> void:
	var world := TERRAIN_HOST.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	var chunk := await _tile(world, key)
	var grass := chunk.get_node_or_null("TallGrass") as TallGrass
	check(grass != null, "The tile builds its stand")
	if grass == null: return
	check(grass.find_children("*", "CollisionObject3D", true, false).is_empty(), "Stems never stop a wheel or a body")

	var player: CharacterBody3D = PLAYER.instantiate()
	player.set_physics_process(false)
	world.add_child(player)
	var giant: SlenderSpeaker = GIANT.instantiate()
	giant.set_physics_process(false)
	world.add_child(giant)
	for i in 3: await physics_frame
	var spot := _hide_and_seek(grass, player, giant)
	check(spot.is_finite(), "The stand has a spot a giant can look into")
	if not spot.is_finite(): return
	player.crouching = false
	check(giant.can_see_player(player), "Standing in tall grass stays visible")
	player.sprinting = true
	check(giant.can_see_player(player), "Running through tall grass stays visible")
	player.sprinting = false
	player.crouching = true
	check(TallGrass.conceals(player) and not giant.can_see_player(player), "Crouching in tall grass hides from the giant")
	var searchlight: LighthouseGiant = LIGHTHOUSE.instantiate()
	searchlight.set_physics_process(false)
	world.add_child(searchlight)
	searchlight.global_transform = giant.global_transform
	# Both giants share this place, so the Speaker's body must not block the beam.
	var solid := giant.collision_layer
	giant.collision_layer = 0
	await physics_frame
	player.crouching = true
	check(not searchlight.can_see(player, player.execution_contact_position()), "Crouching in tall grass hides from the searchlight")
	player.crouching = false
	check(searchlight.can_see(player, player.execution_contact_position()), "The searchlight finds someone standing in tall grass")
	searchlight.queue_free()
	giant.collision_layer = solid
	await physics_frame
	player.crouching = true
	giant.quarry = player
	check(giant.can_see_player(player), "A staged giant that always knows its quarry is not fooled")
	giant.quarry = null
	player.global_position.y += 3.0
	check(not TallGrass.conceals(player), "Crouching above the stems hides nobody")
	player.global_position = spot

	# The step sound follows the same stand.
	var steps: Node = player.get_node("Footsteps")
	steps.step()
	check(steps.rustling, "A step inside the stand rustles")

	# A real RV parked over the spot lays it flat: no cover, no rustle.
	var rig: Node3D = VEHICLE.instantiate()
	world.add_child(rig)
	var chassis: Chassis = rig if rig is Chassis else rig.find_children("*", "Chassis", true, false)[0]
	chassis.freeze = true
	var beside := _standing_near(grass, spot, TallGrass.TRACK.x + 1.5)
	chassis.global_transform = Transform3D(Basis.IDENTITY, spot + Vector3.UP * 0.9)
	for i in 3: await physics_frame
	check(not grass.is_standing(spot), "Stems under the RV go down")
	check(beside.is_finite() and grass.is_standing(beside), "Stems beside the RV stay up")
	check(_lies_flat(grass, spot), "A run-over stem lies flat")
	check(not TallGrass.conceals(player), "Flattened grass hides nobody")
	rig.free()
	check(giant.can_see_player(player), "The giant sees a survivor crouched on the track")
	steps.step()
	check(not steps.rustling, "Flattened grass is quiet")

	# Streaming the tile out and back keeps the track.
	player.global_position = spot + Vector3.UP * 50.0
	chunk.free()
	chunk = await _tile(world, key)
	grass = chunk.get_node("TallGrass")
	check(not grass.is_standing(spot) and _lies_flat(grass, spot), "The track survives streaming")
	check(grass.is_standing(beside), "The rest of the stand returns")

	# Distance bands: every blade nearby, half the tufts far away.
	var node: MultiMeshInstance3D = grass._nodes.filter(func(entry): return entry != null)[0]
	var center := node.position + node.multimesh.custom_aabb.get_center()
	grass.update_detail(center)
	var near_mesh := node.multimesh.mesh
	check(near_mesh == TallGrass.mesh(0) and node.multimesh.visible_instance_count == -1, "Nearby stands draw every blade")
	grass.update_detail(center + Vector3.RIGHT * TallGrass.THIN_DISTANCE * 1.2)
	check(node.multimesh.mesh.get_faces().size() < near_mesh.get_faces().size() * 0.5 and node.multimesh.visible_instance_count < node.multimesh.instance_count, "Distant stands draw fewer, simpler tufts")
	world.free()

func _lies_flat(grass: TallGrass, spot: Vector3) -> bool:
	var slot := grass.plan.slots[grass.plan.cell(spot.x, spot.z)]
	var row := slot % GrassStands.SLOT * 12
	var rows := grass.plan.batches[slot / GrassStands.SLOT].buffer
	var stem := Vector3(rows[row + 1], rows[row + 5], rows[row + 9])
	return grass.chunk.grid.probe(spot.x, spot.z) and absf(stem.normalized().dot(grass.chunk.grid.normal)) < 0.4

func _ground(grass: TallGrass, p: Vector2) -> Vector3:
	return Vector3(p.x, grass.chunk.grid.height, p.y) if grass.chunk.grid.probe(p.x, p.y) else Vector3.INF

## Any standing cell at least `gap` to the side of a point.
func _standing_near(grass: TallGrass, spot: Vector3, gap: float) -> Vector3:
	for step in 12:
		for side in [-1.0, 1.0]:
			var at := _ground(grass, Vector2(spot.x + side * (gap + step * GrassStands.STEP), spot.z))
			if at.is_finite() and grass.is_standing(at): return at
	return Vector3.INF

## Puts the player inside the stand and the giant where it sees them standing.
func _hide_and_seek(grass: TallGrass, player: CharacterBody3D, giant: SlenderSpeaker) -> Vector3:
	var plan := grass.plan
	for cell in range(0, plan.cover.size(), 7):
		if plan.cover[cell] != STANDING or plan.slots[cell] < 0: continue
		var p := plan.origin + Vector2(cell % plan.side + 0.5, cell / plan.side + 0.5) * plan.step
		var at := _ground(grass, p)
		if not at.is_finite(): continue
		player.global_position = at
		player.crouching = true
		if not TallGrass.conceals(player) or not _standing_near(grass, at, TallGrass.TRACK.x + 1.5).is_finite(): continue
		player.crouching = false
		for turn in 8:
			var from := _ground(grass, p + Vector2.from_angle(turn * TAU / 8.0) * 14.0)
			if not from.is_finite(): continue
			giant.global_position = from
			giant.look_at(Vector3(at.x, from.y, at.z))
			giant.force_update_transform()
			player.force_update_transform()
			giant._sample("idle_play", 0.0)
			if giant.can_see_player(player): return at
	return Vector3.INF
