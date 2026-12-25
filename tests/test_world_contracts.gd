extends SceneTree
## Sampled world detail, off-road sites, building locators, the building kit,
## and megashelter exteriors. Landforms and atmosphere run in test_world_terrain.
const TERRAIN_HOST = preload("res://tests/support/terrain_host.gd")
const WORLD_DETAIL_CONTRACTS = preload("res://tests/support/world_detail_contracts.gd")
const OFFROAD_CONTRACTS = preload("res://tests/support/offroad_site_contracts.gd")
const MILE_END_CONTRACTS = preload("res://tests/support/mile_end_contracts.gd")
const BUILDING_LOCATOR_CONTRACTS = preload("res://tests/support/building_locator_contracts.gd")
const MEGASHELTER_CONTRACTS = preload("res://tests/support/megashelter_contracts.gd")
var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error("FAIL: " + message)

func run() -> void:
	var world: Node3D = TERRAIN_HOST.new()
	root.add_child(world)
	current_scene = world
	await WORLD_DETAIL_CONTRACTS.run(self, world, check)
	await OFFROAD_CONTRACTS.run(self, world, check)
	await MILE_END_CONTRACTS.run(self, world, check)
	await preload("res://tests/support/orbit_plaza_contracts.gd").run(self, world, check)
	await preload("res://tests/support/seeded_site_contracts.gd").run(self, world, check)
	await preload("res://tests/support/bunker_entrance_contracts.gd").run(self, world, check)
	BUILDING_LOCATOR_CONTRACTS.run(check)
	await preload("res://tests/support/building_kit_contracts.gd").run(self, world, check)
	await _check_roadside_kit_collisions(world)
	_check_roadside_mesh_cache(world)
	await MEGASHELTER_CONTRACTS.run(self, world, check)
	world.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: world detail, wild sites, fuel stations, building locators and megashelter exteriors satisfy sampled contracts")
	quit(0 if failures.is_empty() else 1)


func _check_roadside_kit_collisions(world: Node3D) -> void:
	var camp := preload("res://world/roadside_kit/camp.tscn").instantiate() as Node3D
	var sign_panel := preload("res://world/roadside_kit/sign.tscn").instantiate() as Node3D
	camp.position = Vector3.UP * 400
	sign_panel.position = camp.position + Vector3.RIGHT * 10
	world.add_child(camp)
	world.add_child(sign_panel)
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	var tent := camp.get_child(0) as MeshInstance3D
	var radius: float = tent.mesh.bottom_radius
	var slice := tent.global_position
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(slice + Vector3.BACK * radius * 1.5, slice))
	check(not hit.is_empty() and is_equal_approx(hit.position.z - slice.z, radius * 0.5),
		"Tent ray at half height reaches the sloped face instead of the old box edge")
	var skirt := slice + Vector3.BACK * radius * 0.75
	var miss := space.intersect_ray(PhysicsRayQueryParameters3D.create(skirt + Vector3.RIGHT * radius, skirt - Vector3.RIGHT * radius))
	check(miss.is_empty(), "Tent collision leaves air outside the sloped face")
	var panel := sign_panel.get_child(1) as MeshInstance3D
	var off_post: Vector3 = panel.global_position + Vector3.RIGHT * panel.mesh.size.x * 0.25
	var sign_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(off_post + Vector3.BACK, off_post + Vector3.FORWARD))
	check(not sign_hit.is_empty(), "The sign panel blocks a ray clear of its post")
	camp.queue_free()
	sign_panel.queue_free()
	await process_frame


func _check_roadside_mesh_cache(world: Node3D) -> void:
	var parent := Node3D.new()
	world.add_child(parent)
	var size := Vector3(0.19, 0.21, 1.0)
	var first := RoadsideKit.part(parent, size, Vector3.ZERO, Color.WHITE)
	check(first.mesh == RoadsideKit.part(parent, size, Vector3.ZERO, Color.WHITE).mesh,
		"Identically sized roadside parts share their mesh")
	for index in range(RoadsideKit.MAX_CACHED_MESHES):
		size.z += 0.25
		RoadsideKit.part(parent, size, Vector3.ZERO, Color.WHITE).free()
	check(RoadsideKit.meshes.size() <= RoadsideKit.MAX_CACHED_MESHES,
		"Varying roadside part sizes do not retain meshes indefinitely")
	check(first.mesh.get_aabb().size.is_equal_approx(Vector3(0.19, 0.21, 1.0)),
		"Live parts keep their original geometry after cache eviction")
	parent.free()
