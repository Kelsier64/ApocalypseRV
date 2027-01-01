extends Node3D
class_name WorldGenerator
## Streams a square window of tiles around the player on the infinite plane.
## Indoor coordinates retain the outdoor anchor.
var outdoor_sites: Dictionary = {}
var dormant_items: Dictionary = {}
var destroyed_trees: Dictionary = {}
## Set by a checkpoint: boxes that road wrecks must leave free, see WorldField.kept_clear.
var kept_clear: Array = []
var generated_keys: Array[Vector2i] = []
var generated_giant_segments: Array[Vector2i] = []
var giant_navigation_map := RID()
## Giant ground without tree trunks, on the tiles around each giant only.
var charge_navigation_map := RID()
var _giant_plans: Dictionary = {}
## The lighthouse giant's plans and spent cells, both for the current night only.
var _lighthouse_plans: Dictionary = {}
var _lighthouse_spent: Dictionary = {}
var _lighthouse_night := -1
var restore_keys: Array[Vector2i] = []
var restoring_entities: bool = false
var active_chunks: Array = []
var field: WorldField
var poi_spawner := POISpawner.new()
var layout := ChunkLayout.new()
var visibility := preload("res://world/world_atmosphere_profile.tres").landscape_end
var _building := {}
## Builds the opening window a slice per frame, as streaming does, so the title can keep drawing.
var gradual_opening := false
var _opening_keys: Array[Vector2i] = []
var building: bool:
	get: return not _building.is_empty()
var _previous_anchor := Vector3.INF
var queued := {}
var _wanted := {}
var generation_times: Array[float] = []
var _cleanup_timer := 0.0
@export var player: Node3D
var _automatic_seed := true
@export var world_seed: int = -1:
	set(value):
		world_seed = value
		_automatic_seed = false
@export var profile: WorldProfile
var profile_error := ""

func _enter_tree() -> void:
	if giant_navigation_map.is_valid():
		NavigationServer3D.map_set_active(giant_navigation_map, true)
		NavigationServer3D.map_set_active(charge_navigation_map, true)
		_bind_giants.call_deferred()

func _exit_tree() -> void:
	if giant_navigation_map.is_valid():
		NavigationServer3D.map_set_active(giant_navigation_map, false)
		NavigationServer3D.map_set_active(charge_navigation_map, false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and giant_navigation_map.is_valid():
		NavigationServer3D.free_rid(giant_navigation_map)
		NavigationServer3D.free_rid(charge_navigation_map)
		giant_navigation_map = RID()
		charge_navigation_map = RID()

func resolve_seed() -> void:
	if _automatic_seed:
		world_seed = int(Time.get_unix_time_from_system()) ^ int(Time.get_ticks_usec())

func _create_field() -> WorldField:
	if restore_keys.is_empty() and is_instance_valid(player):
		restore_keys = layout.window(layout.at(player.global_position, profile), profile)
	ScatterCatalog.layers()
	return WorldField.new(world_seed, profile)

func _ready() -> void:
	if player == null:
		player = get_tree().get_first_node_in_group(Groups.PLAYER)
	if profile == null:
		profile = WorldProfile.new()
	profile_error = profile.validation_error()
	if not profile_error.is_empty():
		push_error("World profile rejected: " + profile_error)
		set_process(false)
		return
	resolve_seed()
	field = _create_field()
	giant_navigation_map = _create_giant_map()
	charge_navigation_map = _create_giant_map()
	field.destroyed_trees = destroyed_trees
	field.kept_clear = kept_clear
	# Thin scenery and independently baked tile edges must not quantize into
	# the same merge cell. Two distinct terrain detail vertices can be less
	# than a centimetre apart on the same contour.
	NavigationServer3D.map_set_merge_rasterizer_cell_scale(get_world_3d().navigation_map, 0.025)
	print("WORLD v%d seed=%d" % [profile.generation_version, world_seed])
	SlenderSpeakerSpawns.prepare_visual(self)
	var initial := layout.window(Vector2i.ZERO, profile) if restore_keys.is_empty() else restore_keys
	if gradual_opening: _opening_keys = initial.duplicate()
	else:
		for key in initial: _spawn_chunk(key)
	if get_parent() != null and not get_parent().has_node("OutdoorPresentation"):
		var presentation := OutdoorPresentation.new()
		presentation.name = "OutdoorPresentation"
		get_parent().add_child.call_deferred(presentation)

func tree_navigation_changed(source: ChunkGenerator, point: Vector3, tree_id: String) -> void:
	for entry in active_chunks:
		var chunk: ChunkGenerator = entry.node
		if chunk == source: continue
		var bounds := layout.rect(entry.key, profile).grow(5.0)
		if bounds.has_point(Vector2(point.x, point.z)):
			chunk.request_navigation_rebuild(tree_id)

func _process(delta: float) -> void:
	if not is_instance_valid(player): return
	var anchor := player.global_position
	var instances := get_parent().get_node_or_null("PoiInstances") as PoiInstanceManager
	if instances != null and not instances.active_id.is_empty():
		anchor = instances.stream_anchor
	var velocity := Vector3.ZERO
	if _previous_anchor.is_finite() and delta > 0.0: velocity = (anchor - _previous_anchor) / delta
	_previous_anchor = anchor
	_bind_giants()
	if not restoring_entities and not StartRun.quiet(get_parent()):
		_spawn_giant_segments(anchor)
		_spawn_lighthouse(anchor)
	var current := layout.at(anchor, profile)
	var window := layout.window(current, profile)
	var pinned := protected_keys(anchor)
	var loaded := {}
	for entry in active_chunks:
		loaded[entry.key] = true
		if restoring_entities or entry.key not in window: continue
		for required: Array in entry.node.walk_in_support_keys.values():
			for key: Vector2i in required:
				if key not in pinned: pinned.append(key)
	var previews: Array[Vector2i] = []
	if not restoring_entities: previews = _preview_keys(anchor, current)
	_wanted.clear()
	for key in pinned + window + previews: _wanted[key] = true
	for key in queued.keys():
		if not _wanted.has(key): queued.erase(key)
	var next: Variant = null
	var best := Vector3(INF, INF, INF)
	var point := Vector2(anchor.x, anchor.z)
	for key: Vector2i in _wanted:
		if loaded.has(key) or _building.has(key): continue
		if not queued.has(key): queued[key] = Time.get_ticks_usec()
		var bounds := layout.rect(key, profile)
		var priority := 0 if key == current or key in pinned else (1 if key in window else 2)
		var eta := ChunkLayout.arrival(bounds, point, Vector2(velocity.x, velocity.z), visibility)
		var distance := ChunkLayout.distance_to(bounds, point)
		var score := Vector3(priority, eta, distance)
		if score < best:
			best = score
			next = key
	if not building and next != null:
		_spawn_chunk(next, true, next not in window)
	for entry in active_chunks.duplicate():
		if entry.key in window and not restoring_entities and entry.node.actors_deferred:
			entry.node.activate_deferred_actors(entry.key not in generated_keys)
			if entry.key not in generated_keys: generated_keys.append(entry.key)
			_activate_walk_in_sites()
			restore_dormant_items(entry.key)
		elif not _wanted.has(entry.key):
			retire_chunk(entry)
	_activate_walk_in_sites()
	_cleanup_timer -= delta
	if _cleanup_timer <= 0.0:
		_cleanup_timer = 0.5
		_despawn_entities_behind(anchor)

## How much of the opening window stands, 0 to 1.
func opening_progress() -> float:
	if _opening_keys.is_empty(): return 1.0
	var built := active_chunks.filter(func(entry: Dictionary) -> bool: return entry.key in _opening_keys and entry.node.navigation_ready).size()
	return float(built) / _opening_keys.size()

func completed_scenery_clearance(eye: Vector3) -> float:
	if profile == null or profile.chunk_length <= 0.0 or not eye.is_finite(): return 0.0
	var complete := {}
	for entry in active_chunks: complete[entry.key] = true
	return layout.clearance(eye, complete, profile)

func protected_keys(anchor: Vector3) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var nearby := field.sites_at_tile(layout.at(anchor, profile))
	for site in nearby:
		if not site.has("bounds") or not site.bounds.has_point(anchor): continue
		for key in layout.covering(site.bounds, profile, 1):
			if key not in result: result.append(key)
	for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if not WorldEntities.same_world(self, rv) or rv.is_queued_for_deletion(): continue
		for key in layout.covering(AABB(rv.global_position, Vector3.ZERO).grow(10.0), profile):
			if key not in result: result.append(key)
	for giant in PressureSpawns.giants(self):
		if SlenderSpeakerSpawns.horizontal_distance_squared(anchor, giant.global_position) > SlenderSpeakerSpawns.ACTIVE_DISTANCE ** 2: continue
		var center := layout.at(giant.global_position, profile)
		for key in layout.corridor(layout.at(anchor, profile), center):
			if key not in result: result.append(key)
		for key in layout.span(center, center, 1):
			if key not in result: result.append(key)
	return result

func _preview_keys(anchor: Vector3, current: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var plan_for := _giant_plan_for_key if _giant_weather_allows_spawn() else _lighthouse_plan_for_key
	if PressureSpawns.giant_present(self): return result
	var reach := ceili(SlenderSpeakerSpawns.FOREST_MAX_DISTANCE / profile.chunk_length)
	for key in layout.span(current, current, reach):
		for point: Vector3 in plan_for.call(key).get("candidates", []):
			var distance := SlenderSpeakerSpawns.horizontal_distance_squared(anchor, point)
			if distance < SlenderSpeakerSpawns.FOREST_MIN_DISTANCE ** 2 or distance > SlenderSpeakerSpawns.FOREST_MAX_DISTANCE ** 2: continue
			if _covered(point): continue
			# Fill the approach before publishing the spawn cell.
			return layout.corridor(current, layout.at(point, profile))
	return result

func _new_chunk() -> ChunkGenerator:
	return ChunkGenerator.new()

func _spawn_chunk(key: Vector2i, gradual: bool = false, defer_actors: bool = false) -> void:
	if _building.has(key) or active_chunks.any(func(entry): return entry.key == key): return
	var chunk := _new_chunk()
	_building[key] = chunk
	chunk.key = key
	chunk.layout = layout
	chunk.timing = {"queued": queued.get(key, Time.get_ticks_usec()), "start": Time.get_ticks_usec()}
	queued.erase(key)
	# Saving a preview preserves its unpopulated state.
	chunk.actors_deferred = defer_actors or (restoring_entities and key not in generated_keys)
	add_child(chunk)
	chunk.set_meta("skip_actors", restoring_entities or key in generated_keys)
	await chunk.generate(field, poi_spawner, gradual)
	# Only the tile that owns the opening's root builds the shelter.
	var start_run := get_parent().get_node_or_null("StartRun")
	if start_run != null and profile.opening_shelter_id() == "starting_shelter":
		for child in chunk.get_children():
			if child is Node3D and child.get_meta("poi_id", "") == field.opening.id:
				start_run.bind_shelter(child, field.opening)
				break
	if not chunk.actors_deferred and key not in generated_keys: generated_keys.append(key)
	chunk.timing.scenery = Time.get_ticks_usec()
	active_chunks.append({"node": chunk, "key": key, "bounds": layout.rect(key, profile)})
	active_chunks.sort_custom(func(a, b): return a.key < b.key)
	_activate_walk_in_sites()
	if not restoring_entities and not chunk.actors_deferred:
		# A station brings back dozens of items; they get a frame of their own.
		if gradual and dormant_items.has(key): await get_tree().process_frame
		restore_dormant_items(key)
	var build_ms := chunk.build_ms
	var max_slice_ms := chunk.max_slice_ms
	generation_times.append(build_ms)
	if generation_times.size() > 64:
		generation_times.pop_front()
	print("TERRAIN tile=%d,%d build_ms=%.1f max_slice_ms=%.1f active=%d" % [key.x, key.y, build_ms, max_slice_ms, active_chunks.size()])
	_building.erase(key)

func _despawn_entities_behind(anchor: Vector3) -> void:
	for node in get_tree().get_nodes_in_group(Groups.MONSTERS):
		if not node is Node3D or not WorldEntities.same_world(self, node): continue
		if node is SlenderSpeaker or node is LighthouseGiant:
			if SlenderSpeakerSpawns.horizontal_distance_squared(anchor, node.global_position) > SlenderSpeakerSpawns.ACTIVE_DISTANCE ** 2:
				node.queue_free()
		elif (node.global_position - anchor).slide(Vector3.UP).length() > RoadSpawns.SAFE_DISTANCE and not _in_loaded_walk_in(node.global_position):
			node.queue_free()
	var container := WorldEntities.get_container(self)
	if container != null and container.is_inside_tree():
		var retiring: Array[Item] = []
		for child in container.get_children():
			# Monsters already use the symmetric current-position policy above.
			if child is Monster: continue
			if child is Node3D and layout.at(child.global_position, profile) not in _wanted and not _in_loaded_walk_in(child.global_position) and not _in_station(child.global_position):
				if child is Item:
					retiring.append(child)
				else: child.queue_free()
		_store_items(retiring)

func _in_station(point: Vector3) -> bool:
	var floors := StationFloors.holding(self, point)
	return floors != null and floors.tile() != null

func _in_loaded_walk_in(point: Vector3) -> bool:
	for entry in active_chunks:
		for site in entry.node.sites:
			if site.kind == "walk_in" and site.bounds.has_point(point): return true
	return false

func _activate_walk_in_sites() -> void:
	if restoring_entities: return
	var loaded := {}
	for entry in active_chunks:
		loaded[entry.key] = true
	for entry in active_chunks:
		var chunk: ChunkGenerator = entry.node
		if chunk.actors_deferred: continue
		for site: Dictionary in chunk.pending_walk_ins.duplicate():
			if not outdoor_sites.has(site.id):
				var required: Array = chunk.walk_in_support_keys.get(site.id, [])
				if not required.all(func(key: Vector2i): return loaded.has(key)): continue
			WalkInSites.activate(self, site, chunk)
			chunk.pending_walk_ins.erase(site)

func retire_chunk(entry: Dictionary) -> void:
	# Never retire a region while its asynchronous bake still owns the mesh.
	if not entry.node.navigation_ready or entry.node.charge_navigation_baking: return
	for site in entry.node.sites:
		if site.kind == "walk_in": WalkInSites.deactivate(self, site)
	entry.node.lay_out_goods()
	var retiring: Array = []
	var container := WorldEntities.get_container(self)
	for actor in container.get_children():
		if not actor is Item: continue
		if not _in_station(actor.global_position) and _in_loaded_walk_in(actor.global_position): continue
		if _item_key(actor) == entry.key: retiring.append(actor)
	_store_items(retiring)
	var start_run := get_parent().get_node_or_null("StartRun") as StartRun
	if start_run != null and is_instance_valid(start_run.shelter) and entry.node.is_ancestor_of(start_run.shelter):
		start_run.unbind_shelter()
	active_chunks.erase(entry)
	entry.node.queue_free()

func _item_key(item: Item) -> Vector2i:
	var position := item.global_position
	if item.is_fixed:
		var support := item.mount_support
		var visited := {}
		while is_instance_valid(support) and support is Item and not visited.has(support):
			visited[support] = true
			support = support.mount_support
		if support is StaticBody3D:
			position = support.global_position
			var ancestor := support.get_parent()
			while ancestor != null and ancestor != self:
				if ancestor is ChunkGenerator: return ancestor.key
				ancestor = ancestor.get_parent()
	# The floors of a station come with its own tile, also those beyond the seam.
	var floors := StationFloors.holding(self, position)
	if floors != null and floors.tile() != null: return floors.tile().key
	return layout.at(position, profile)

func _store_items(actors: Array) -> void:
	var accepted: Array[Item] = []
	for actor: Item in actors:
		var saved := WorldActorSnapshot.capture(actor)
		if saved.is_empty(): continue
		var key := _item_key(actor)
		if not dormant_items.has(key): dormant_items[key] = []
		dormant_items[key].append(saved)
		accepted.append(actor)
	for actor in accepted: actor.begin_world_transfer()
	for actor in accepted: actor.free()

func restore_dormant_items(index: Vector2i) -> void:
	if not dormant_items.has(index): return
	var records: Array = dormant_items[index]
	var actors: Array = []
	var container := WorldEntities.get_container(self)
	for saved: Dictionary in records: actors.append(WorldActorSnapshot.restore(saved, container))
	dormant_items.erase(index)
	WorldActorSnapshot.restore_supports(records, actors, WorldActorSnapshot.domain(self))

func _create_giant_map() -> RID:
	var map := NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(map, 0.275)
	NavigationServer3D.map_set_cell_height(map, 0.25)
	NavigationServer3D.map_set_merge_rasterizer_cell_scale(map, 0.1)
	NavigationServer3D.map_set_edge_connection_margin(map, 0.8)
	NavigationServer3D.map_set_active(map, true)
	return map

func _bind_giants() -> void:
	if not giant_navigation_map.is_valid(): return
	var hunting_grounds: Array[Vector2i] = []
	var kept: Array[Vector2i] = []
	# The lighthouse giant always walks around trees, so it needs no trunkless ground.
	for giant in get_tree().get_nodes_in_group(LighthouseGiant.GROUP):
		if WorldEntities.same_world(self, giant): giant.set_giant_navigation_map(giant_navigation_map)
	for giant in get_tree().get_nodes_in_group("slender_speaker"):
		if WorldEntities.same_world(self, giant) and giant.has_method("set_giant_navigation_map"):
			giant.set_giant_navigation_map(giant_navigation_map)
			giant.set_charge_navigation_map(charge_navigation_map)
			var center := layout.at(giant.global_position, profile)
			# The giant's own tile first; a wider ring keeps border walks from rebaking.
			hunting_grounds.append(center)
			hunting_grounds.append_array(layout.span(center, center, 1))
			kept.append_array(layout.span(center, center, 2))
	var baking := false
	var tiles: Dictionary[Vector2i, ChunkGenerator] = {}
	for entry in active_chunks:
		tiles[entry.key] = entry.node
		baking = baking or entry.node.charge_navigation_baking
		if entry.key not in kept: entry.node.want_charge_navigation(false)
	# One tile at a time leaves the bake threads to terrain streaming.
	for key in hunting_grounds:
		if baking: break
		if tiles.has(key): baking = tiles[key].want_charge_navigation(true)

func _giant_weather_allows_spawn() -> bool:
	# Read this outdoor world's simulated weather, not render-quality fog or
	# the target of a transition that has not yet produced visible mist.
	var clock := get_parent().get_node_or_null("WorldClock") as WorldClock
	return clock != null and clock.weather.sample().z >= WorldWeather.FOG_LIGHT

## One roll per encounter cell. The plan names the single tile that hosts
## its candidates, so every other tile of the cell returns nothing.
func _giant_plan_for_key(key: Vector2i) -> Dictionary:
	var segment := SlenderSpeakerSpawns.segment_at(layout.rect(key, profile).get_center())
	if segment in generated_giant_segments: return {}
	if not _giant_plans.has(segment):
		if _giant_plans.size() >= 64: _giant_plans.erase(_giant_plans.keys()[0])
		_giant_plans[segment] = SlenderSpeakerSpawns.plan(field, segment)
	var plan: Dictionary = _giant_plans[segment]
	return plan if plan.get("tile", null) == key else {}

## Relay coverage keeps giants out. A covered candidate fails like any other.
func _covered(point: Vector3) -> bool:
	var network := get_parent().get_node_or_null("DispatchNetwork") as DispatchNetwork
	return network != null and network.coverage_gap(point) <= 0.0

func _valid_giant_point(point: Vector3) -> bool:
	return not _covered(point) and SlenderSpeakerSpawns.static_valid(field, point) and SlenderSpeakerSpawns.forest_valid(field, point)

func _spawn_giant_segments(anchor: Vector3) -> void:
	if not giant_navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(giant_navigation_map) == 0: return
	for entry in active_chunks:
		if not entry.node.giant_navigation_ready: continue
		var plan := _giant_plan_for_key(entry.key)
		if plan.is_empty(): continue
		if not _giant_approach_ready(plan, entry.key, anchor): continue
		# Commit the encounter before choosing a location. Every failure is final
		# for this segment, including an active giant or a too-close player.
		var segment: Vector2i = plan.segment
		generated_giant_segments.append(segment)
		_giant_plans.erase(segment)
		# A dry-weather encounter is spent too: fog arriving later must not
		# replenish a visited segment. Existing/restored actors are unaffected.
		if not _giant_weather_allows_spawn(): continue
		if PressureSpawns.giant_present(self): continue
		var giant := _place_giant(SlenderSpeakerSpawns.SCENE, plan.candidates, anchor, _valid_giant_point,
			func(speaker: Node3D) -> void: speaker.serial = hash([world_seed, segment]))
		if giant != null:
			print("SLENDER_SPAWN segment=%s tile=%s distance=%.1fm point=%s" % [segment, entry.key, sqrt(SlenderSpeakerSpawns.horizontal_distance_squared(giant.global_position, anchor)), giant.global_position])

## Whether a planned cell is in range and its giant could walk here on loaded ground.
func _giant_approach_ready(plan: Dictionary, key: Vector2i, anchor: Vector3) -> bool:
	# A pinned tile can be loaded well before its encounter is in range.
	if not plan.candidates.is_empty() and plan.candidates.all(func(point: Vector3): return SlenderSpeakerSpawns.horizontal_distance_squared(point, anchor) > SlenderSpeakerSpawns.FOREST_MAX_DISTANCE ** 2): return false
	var corridor := layout.corridor(layout.at(anchor, profile), key)
	for active in active_chunks:
		if active.node.giant_navigation_ready: corridor.erase(active.key)
	return corridor.is_empty()

## Puts a giant on the first candidate that is far enough, valid and clear, or returns null.
func _place_giant(scene: String, candidates: Array, anchor: Vector3, valid: Callable, prepare := Callable()) -> Node3D:
	for candidate: Vector3 in candidates:
		var distance_squared := SlenderSpeakerSpawns.horizontal_distance_squared(candidate, anchor)
		if distance_squared < SlenderSpeakerSpawns.FOREST_MIN_DISTANCE ** 2 or distance_squared > SlenderSpeakerSpawns.FOREST_MAX_DISTANCE ** 2: continue
		if not valid.call(candidate): continue
		var nav_point := NavigationServer3D.map_get_closest_point(giant_navigation_map, candidate)
		if nav_point.distance_to(candidate) > 1.5: continue
		var spawn_point := nav_point + Vector3.UP * 0.1
		distance_squared = SlenderSpeakerSpawns.horizontal_distance_squared(spawn_point, anchor)
		if distance_squared < SlenderSpeakerSpawns.FOREST_MIN_DISTANCE ** 2 or distance_squared > SlenderSpeakerSpawns.FOREST_MAX_DISTANCE ** 2: continue
		if not valid.call(nav_point): continue
		var shape := CapsuleShape3D.new()
		shape.height = SlenderSpeakerSpawns.HEIGHT
		shape.radius = SlenderSpeakerSpawns.RADIUS
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape
		query.transform.origin = nav_point + Vector3.UP * (SlenderSpeakerSpawns.HEIGHT * 0.5 + 0.12)
		query.collision_mask = 1
		if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(): continue
		var container := WorldEntities.get_container(self)
		if container == null: return null
		var giant: Node3D = load(scene).instantiate()
		giant.position = container.to_local(spawn_point)
		giant.set_giant_navigation_map(giant_navigation_map)
		if prepare.is_valid(): prepare.call(giant)
		container.add_child(giant)
		return giant
	return null

func _lighthouse_weather_allows() -> bool:
	return LighthouseGiantSpawns.weather_allows(get_parent().get_node_or_null("WorldClock") as WorldClock)

## One roll per encounter cell and night, only while the night is clear.
func _lighthouse_plan_for_key(key: Vector2i) -> Dictionary:
	if not _lighthouse_weather_allows(): return {}
	var night := LighthouseGiantSpawns.night_of(get_parent().get_node("WorldClock"))
	if night != _lighthouse_night:
		_lighthouse_night = night
		_lighthouse_plans.clear()
		_lighthouse_spent.clear()
	var segment := SlenderSpeakerSpawns.segment_at(layout.rect(key, profile).get_center())
	if _lighthouse_spent.has(segment): return {}
	if not _lighthouse_plans.has(segment): _lighthouse_plans[segment] = LighthouseGiantSpawns.plan(field, segment, night)
	var plan: Dictionary = _lighthouse_plans[segment]
	return plan if plan.get("tile", null) == key else {}

func _valid_lighthouse_point(point: Vector3) -> bool:
	return not _covered(point) and LighthouseGiantSpawns.static_valid(field, point) and LighthouseGiantSpawns.clear_of_trees(field, point)

## As for the Slender Speaker, a cell in range is spent whether or not it can place its giant.
func _spawn_lighthouse(anchor: Vector3) -> void:
	if not _lighthouse_weather_allows() or not giant_navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(giant_navigation_map) == 0: return
	for entry in active_chunks:
		if not entry.node.giant_navigation_ready: continue
		var plan := _lighthouse_plan_for_key(entry.key)
		if plan.is_empty() or not _giant_approach_ready(plan, entry.key, anchor): continue
		_lighthouse_spent[plan.segment] = true
		if PressureSpawns.giant_present(self): continue
		var giant := _place_giant(LighthouseGiantSpawns.SCENE, plan.candidates, anchor, _valid_lighthouse_point)
		if giant != null: print("LIGHTHOUSE_SPAWN segment=%s night=%d point=%s" % [plan.segment, _lighthouse_night, giant.global_position])
