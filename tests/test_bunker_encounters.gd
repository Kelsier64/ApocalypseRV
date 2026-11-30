extends SceneTree

# Covers a miss, direct placement, multiple fallbacks and the largest room budget.
const SEEDS := [1, 2, 4, 22, 35]
const REPLAY_SEED := 2
var failures: Array[String] = []

func _init() -> void:
	_run.call_deferred()

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures.append(detail)
		push_error("FAIL: " + detail)

func _run() -> void:
	for seed_value: int in SEEDS:
		var encounters := await _build_encounters(seed_value)
		if seed_value == REPLAY_SEED:
			var replay := await _build_encounters(seed_value)
			check(encounters == replay, "Rebuilding seed %d preserves encounter IDs, species and positions" % seed_value)
	if failures.is_empty(): print("PASS: bunker encounter rolls, fallback placement and deterministic replay")
	quit(int(not failures.is_empty()))

func _build_encounters(seed_value: int) -> Array[Dictionary]:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var inside := PoiInterior.new()
	viewport.add_child(inside)
	var built := await inside.build(seed_value)
	check(built, "Build bunker seed %d" % seed_value)
	var encounters: Array[Dictionary] = []
	if built:
		var entry := inside.spawn_transform().origin
		for actor in inside.entities.get_children():
			if not actor is Monster: continue
			check(actor.global_position.distance_to(entry) >= BunkerContent.ENCOUNTER_SPAWN_DISTANCE,
				"Seed %d keeps monsters clear of the entrance" % seed_value)
			encounters.append({"id": actor.get_meta("bunker_actor_id"), "scene": actor.scene_file_path, "position": actor.global_position})
		var expected := _successful_rolls(inside)
		check(encounters.size() == expected, "Seed %d spawns all %d successful rolls, got %d" % [seed_value, expected, encounters.size()])
	viewport.queue_free()
	await process_frame
	return encounters

func _successful_rolls(inside: PoiInterior) -> int:
	var distances := InteriorLayout.distances(inside.layout)
	var eligible := BunkerContent.eligible_rooms(inside.layout).filter(func(index: int) -> bool:
		return distances[index] >= BunkerContent.ENCOUNTER_ROOM_DISTANCE)
	var limits := BunkerContent.ENCOUNTER_OPPORTUNITY_RANGE
	var budget := clampi(inside.rooms.size() / BunkerContent.ENCOUNTER_ROOMS_PER_ROLL, limits.x, limits.y)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(inside.layout.seed) ^ BunkerContent.ENCOUNTER_ROLL_SALT
	var successes := 0
	for opportunity in mini(eligible.size(), budget):
		successes += int(rng.randf() < BunkerContent.ENCOUNTER_CHANCE)
	return successes
