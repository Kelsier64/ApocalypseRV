extends RefCounted
class_name SlenderSpeakerSpawns
## Each square encounter cell owns one roll and one candidate tile, independent
## of every other spawn RNG. Visited cells are kept in the checkpoint ledger.
const SCENE := "res://enemies/slender_speaker/slender_speaker.tscn"
const VISUAL_SCENE := preload("res://enemies/slender_speaker/slender_speaker_visual.tscn")
const SEGMENT_LENGTH := 1500.0
## No encounter rolls inside this horizontal radius of the opening station.
const SAFE_RADIUS := 1500.0
const CHANCE := 0.25
const FOREST_MIN_DISTANCE := 350.0
const FOREST_MAX_DISTANCE := 750.0
const ACTIVE_DISTANCE := 1050.0
const HEIGHT := 15.0
const RADIUS := 1.1
static var _visual_prepared := false

static func prepare_visual(parent: Node) -> void:
	if _visual_prepared or DisplayServer.get_name() == "headless": return
	# Render the real skinned model and its shadows during initial loading.
	# An isolated viewport needs neither the enemy's physics nor its audio.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(32, 32)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	parent.add_child(viewport)
	viewport.add_child(VISUAL_SCENE.instantiate())
	var camera := Camera3D.new()
	camera.position = Vector3(0, 8, -28)
	camera.rotation.y = PI
	camera.current = true
	viewport.add_child(camera)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -25, 0)
	light.shadow_enabled = true
	viewport.add_child(light)
	RenderingServer.frame_post_draw.connect(func():
		if is_instance_valid(viewport):
			_visual_prepared = true
			viewport.queue_free()
	, CONNECT_ONE_SHOT)

static func horizontal_distance_squared(a: Vector3, b: Vector3) -> float:
	return (a - b).slide(Vector3.UP).length_squared()

static func segment_at(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / SEGMENT_LENGTH), floori(-point.y / SEGMENT_LENGTH))

## Retry locally inside the chosen tile. No failed roll can turn into a
## delayed encounter when another tile is rebuilt or the player returns.
static func plan(field: WorldField, segment: Vector2i) -> Dictionary:
	var rng := field.regions.rng(segment, "slender_speaker_cell")
	if rng.randf() >= Difficulty.monster_chance(CHANCE): return {"segment": segment, "tile": null, "candidates": []}
	var cell := Rect2(segment.x * SEGMENT_LENGTH, -(segment.y + 1) * SEGMENT_LENGTH, SEGMENT_LENGTH, SEGMENT_LENGTH)
	var anchor := cell.position + Vector2(rng.randf(), rng.randf()) * cell.size
	var tile := field.tiles.at(Vector3(anchor.x, 0, anchor.y), field.profile)
	var bounds := field.tiles.rect(tile, field.profile).grow(-8.0)
	var candidates: Array[Vector3] = []
	for attempt in range(24):
		var p := bounds.position + Vector2(rng.randf(), rng.randf()) * bounds.size
		var point := Vector3(p.x, field.height_at(p.x, p.y), p.y)
		if static_valid(field, point): candidates.append(point)
	return {"segment": segment, "tile": tile, "candidates": candidates}

static func static_valid(field: WorldField, point: Vector3) -> bool:
	if not point.is_finite() or Vector2(point.x, point.z).distance_to(RelayDirectory.opening_point(field)) < SAFE_RADIUS: return false
	var sample := field.surface(point.x, point.z)
	if sample.biome.amount(&"speaker_habitat") < 0.5: return false
	return ground_valid(field, point, sample)

## Dry, walkable ground with room for a giant, away from roads and sites.
static func ground_valid(field: WorldField, point: Vector3, sample: Dictionary) -> bool:
	if is_finite(float(sample.water_height)) or sample.occupied: return false
	var road: Dictionary = sample.road
	if road.distance - road.width * 0.5 < 40.0 or field.normal_at(point.x, point.z).y < cos(deg_to_rad(35.0)): return false
	for site in field.sites_near(point, 20.0 + RADIUS):
		if field.court_distance(point.x, point.z, site) < 20.0: return false
		if site.has("bounds") and site.bounds.grow(RADIUS + 3.0).has_point(point): return false
	return true

static func forest_valid(field: WorldField, point: Vector3) -> bool:
	var nearby := 0
	var tile := field.tiles.at(point, field.profile)
	for key in field.tiles.span(tile, tile, 1):
		var trees := field.trees(key)
		for index in range(trees.size()):
			if field.destroyed_trees.has(TreeImpact.forest_id(key, index)): continue
			var tree: Dictionary = trees[index]
			var delta: Vector3 = tree.point - point
			delta.y = 0.0
			if delta.length() < RADIUS + 0.7: return false
			if delta.length() < 30.0: nearby += 1
	return nearby >= 3

static func valid_ledger(value: Variant) -> bool:
	if not value is Array: return false
	var seen := {}
	for segment in value:
		if not segment is Vector2i or not ChunkLayout.valid_key(segment) or seen.has(segment): return false
		seen[segment] = true
	return true
