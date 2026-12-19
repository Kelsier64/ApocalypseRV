extends RefCounted
## Pure terrain sampling: the field answers every query the same way whatever
## order the tiles were requested in, and different seeds give different land.
const SEEDS := [0, 42, 99173, -61]
## Far-flung sample points, including negative coordinates and tile corners.
const POINTS := [Vector2(0, 0), Vector2(150, -150), Vector2(-631, 1203), Vector2(2399, -4200),
	Vector2(-6000, -7941), Vector2(10103, 12000), Vector2(-60000, -60000), Vector2(180075, -180075)]

static func scene_profile(scene: PackedScene) -> WorldProfile:
	var instance := scene.instantiate()
	var settings: WorldProfile = instance.get_node("WorldGenerator").profile
	instance.free()
	return settings

static func profile() -> WorldProfile:
	return scene_profile(load("res://world/main_world.tscn")).duplicate() as WorldProfile

static func run(check: Callable) -> void:
	var signatures: Array = []
	for seed_value: int in SEEDS:
		var field := WorldField.new(seed_value, profile())
		var reverse := WorldField.new(seed_value, profile())
		# Ask far-first before comparing in order to catch cache and order drift.
		for index in range(POINTS.size() - 1, -1, -1): _snapshot(reverse, POINTS[index])
		var signature: Array = []
		var stable := true
		for point: Vector2 in POINTS:
			var sample := _snapshot(field, point)
			stable = stable and sample == _snapshot(reverse, point)
			signature.append(sample)
		check.call(stable, "Seed %d: terrain, roads and water are independent of request order" % seed_value)
		signatures.append(signature)
	for index in range(1, signatures.size()):
		check.call(signatures[index] != signatures[0], "Different seeds produce different terrain")

static func _snapshot(field: WorldField, point: Vector2) -> Array:
	var result := []
	for offset: Vector2 in [Vector2.ZERO, Vector2(37, -11), Vector2(-75, 75)]:
		var p := point + offset
		var sample := field.surface(p.x, p.y)
		result.append([sample.height, sample.water_height, sample.road.distance, sample.road.get("id", ""), sample.reserved])
	result.append(field.trees(field.tiles.at(Vector3(point.x, 0, point.y), field.profile)).size())
	return result
