extends SceneTree
## Exercise plans without streaming, then load a real destination selected by
## the same scanner used by a held compass.
const Role := PoiDefinition.Role
const Access := PoiDefinition.Access
const Wait := preload("res://tests/support/test_wait.gd")
var failures: Array[String] = []

class BadValley extends WorldField:
	func terrain(_p: Vector2) -> Dictionary:
		return {"valley": 0.0, "height": -7.0, "water_height": RIVER_LEVEL, "clearance": 0.0}

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and message not in failures: failures.append(message)

func run() -> void:
	_geometry()
	_domains()
	_distribution()
	preload("res://tests/support/relay_grounds_contracts.gd").run(check)
	await _compass()
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: open sites, access, grading, conflicts, domains, fallback, compass and live relay")
	quit(int(not failures.is_empty()))

func _geometry() -> void:
	var world := WorldField.new(42)
	var data := POIConfig.definition(&"maintenance")
	var axis := Vector2.ONE.normalized()
	var edge := Vector2(world.regions.profile.region_size * 0.5, 0)
	var a := SitePlan.new(42, "west", data, Access.WILD, edge - Vector2.RIGHT, axis, 0)
	var b := SitePlan.new(42, "east", data, Access.WILD, edge + Vector2.RIGHT, axis, 0)
	var c := SitePlan.new(42, "offset", data, Access.WILD, edge - Vector2.RIGHT + a.right * (a.footprint.size.x + 1), axis, 0)
	check(a.bounds.intersects(c.bounds) and not a.overlaps(c) and a.overlaps(b), "Rotate exact footprints")
	for reverse: bool in [false, true]:
		var planner := SitePlanner.new(world)
		var west: Array[SitePlan] = [a]
		var east: Array[SitePlan] = [b]
		planner._raw[Vector2i.ZERO] = west
		planner._raw[Vector2i.RIGHT] = east
		planner.plan(Vector2i.RIGHT if reverse else Vector2i.ZERO)
		check(planner.plan(Vector2i.ZERO).is_empty() and planner.plan(Vector2i.RIGHT) == east, "One stable winner across the seam")
	var valley := BadValley.new(42)
	var region := valley.regions.plan(valley.regions.relay_key(Vector2i.ZERO))
	var plans := valley.locations.plan(region.key)
	check(plans.size() == 2 and plans[0].building.origin == Vector3(region.station.x, region.grade, region.station.y)
		and plans[1].building.origin == Vector3(region.outpost.x, region.grade, region.outpost.y), "Blocked options retain both fallback endpoints")

func _domains() -> void:
	var sample := POIConfig.definition(&"maintenance").duplicate() as PoiDefinition
	for tag in ["region_tags", "terrain_tags", "biome_tags"]:
		sample.set(tag, PackedStringArray(["excluded"]))
		check(not SitePlanner.matches(sample, "Local", "meadow", "temperate"), "Enforce " + tag)
		sample.set(tag, PackedStringArray())
	var world := WorldField.new(42)
	var key := Vector2i.ZERO
	var before := _snapshot(world.locations.plan(key))
	# Zero the weight of a scavenging definition this region actually picks.
	var choice: PoiDefinition
	var ids := before.keys()
	ids.sort()
	for id in ids:
		var picked := POIConfig.definition(StringName(before[id][0]))
		if picked != null and picked.role == PoiDefinition.Role.SCAVENGE:
			choice = picked
			break
	check(choice != null, "Region 0,0 picks a scavenging definition")
	if choice == null: return
	var original := choice.weight
	choice.weight = 0
	var changed := WorldField.new(42)
	var after := _snapshot(changed.locations.plan(key))
	choice.weight = original
	var affected := 0
	for id in before:
		if before[id][0] == choice.definition_id:
			affected += 1
			check(not after.has(id) or after[id][0] != choice.definition_id, "Exclude zero-weight members")
		elif after.has(id) and after[id][0] == before[id][0]:
			check(before[id] == after[id], "A site that keeps its definition keeps its placement and rolls")
		# Weights only steer the definition pick; content streams follow the slot.
		if after.has(id):
			check(before[id].slice(3) == after[id].slice(3), "Changing a weight preserves loot and encounter rolls")
	check(affected > 0, "Weight fixture exercises a selected member")

func _snapshot(plans: Array[SitePlan]) -> Dictionary:
	var snapshot := {}
	for site in plans:
		snapshot[site.id] = [site.definition.definition_id, site.building, site.access,
			site.rng("loot", SitePlan.LOOT_VERSION).randi(), site.rng("enemies", SitePlan.ENCOUNTER_VERSION).randi()]
	return snapshot

func _distribution() -> void:
	var world := WorldField.new(42)
	var seen := {}
	var definitions := {}
	var samples := {}
	var placed: Array[SitePlan] = []
	for y in range(-5, 6):
		for x in range(-5, 6):
			var key := Vector2i(x, y)
			var region := world.regions.plan(key)
			var plans := world.locations.plan(key)
			samples[key] = _snapshot(plans)
			var relays := 0
			for site in plans:
				var root3 := site.building.origin
				var p := Vector2(root3.x, root3.z)
				check(world.regions.at(p) == key and not seen.has(site.id), "Unique regional owner")
				seen[site.id] = true
				definitions[site.definition.definition_id] = true
				if site.access == Access.FIXED: continue
				if site.role == Role.ANCHOR: relays += 1
				if region.access == RegionPlanner.Access.WILDERNESS: check(site.access == Access.WILD, "No wilderness roads")
				check(site.access & site.definition.access_modes != 0, "Definition permits access")
				check(site.role != Role.DEEP or site.access != Access.ROADSIDE, "No roadside bunker")
				for other in placed:
					if other.center.distance_squared_to(site.center) < (2 * SitePlanner.REACH) ** 2:
						check(not site.overlaps(other, SitePlan.FADE), "Independent foundations")
				placed.append(site)
				var relay := site.definition.exterior == PoiDefinition.Exterior.RELAY
				# RelayEarth gives a station's lot back to the hills outside its walls, court and drive.
				var level: Array[Vector2] = [p, site.parking, site.connection]
				if not relay: level.append_array([site.center,
					site.center + site.right * site.footprint.size.x * 0.5 - site.front * site.footprint.size.y * 0.5])
				for point in level:
					var ground := world.surface(point.x, point.y)
					# Sand may bury a relay's lot, but only dusts its parking and approach.
					var buried := 0.0 if not relay else 0.25 if point in [site.parking, site.connection] else 4.5
					var sunk := RelayGrounds.SUNK if relay and point == p else 0.0 # Sand stays under the floors.
					check(ground.reserved and not is_finite(ground.water_height) and ground.valley >= 72
						and ground.height > root3.y - 0.001 - sunk and ground.height < root3.y + 0.001 + buried, "Flat dry foundation, approach and yard")
			check(relays == int(region.relay), "Every slot has one relay")
	for data: PoiDefinition in POIConfig.DEFINITIONS:
		if data.access_modes == Access.FIXED: continue
		check(definitions.has(data.definition_id), "Catalog coverage " + str(data.definition_id))
	var keys := samples.keys()
	keys.reverse()
	for key: Vector2i in keys:
		check(_snapshot(world.locations.plan(key)) == samples[key], "Reverse query after eviction")
	var low := WorldProfile.new()
	low.connected_density = 0
	low.wild_density = 0
	var sparse := WorldField.new(42, low)
	for key: Vector2i in keys:
		for site in sparse.locations.plan(key):
			check(site.role == Role.ANCHOR or site.id.ends_with(":outpost"), "Zero optional density leaves only mandatory sites")
	print("SITES regions=", samples.size(), " placed=", placed.size(), " reads=", world.locations.peak_reads, " ring=", world.locations.peak_ring)

func _compass() -> void:
	var world := WorldField.new(42)
	var locator := BuildingLocator.new(world.scanner_field())
	var key := world.regions.relay_key(Vector2i.ZERO)
	var relay := world.locations.relay(world.regions.plan(key))
	var point := relay.building.origin
	for direction: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
		var at := point + direction * 75
		check(locator.nearest(at, 76).get("id") == relay.id and locator.nearest(at, 74).is_empty(), "Four bearings and scan limit")
	var a := relay.spawn_data()
	var b := relay.spawn_data()
	b.id = "a"
	b.building.origin += Vector3.RIGHT * 20
	check(BuildingLocator.nearest_site([a, b], point + Vector3.RIGHT * 10).id == b.id, "Stable tie")
	var across := point + Vector3.RIGHT * world.regions.profile.region_size * 0.7
	check(locator.nearest(across).get("id") == relay.id, "Unloaded cross-region target")
	var scan := locator.field as WorldField
	for i in SitePlanner.LIMIT + 2:
		var far := scan.regions.relay_key(Vector2i(0, (i + 1) * scan.regions.profile.relay_group_side))
		locator.nearest(_center(scan.regions.center(far)), 500)
	check(locator.nearest(across).get("id") == relay.id and scan.forest_cache.is_empty(), "Scanner eviction never builds a chunk")
	var stage := preload("res://tests/playgrounds/grid_streaming_playground.tscn").instantiate()
	stage.destination = relay.parking
	root.add_child(stage)
	check(await Wait.until(self, func(): return stage.driving, 60000, true), "Relay preview is drivable")
	var count := 0
	for entry in stage.stream.active_chunks:
		for child in entry.node.get_children():
			if child.get_meta("poi_id", "") != relay.id: continue
			count += 1
			check(child.global_transform.is_equal_approx(relay.building), "Live building matches scanner")
			check(child.get_node("Entrance").entry_requested.has_connections(), "Interior door registered")
	check(count == 1, "Exactly one live relay")
	stage.queue_free()
	await process_frame
	await process_frame

func _center(p: Vector2) -> Vector3:
	return Vector3(p.x, 0, p.y)
