extends "res://world/roadside_pois/seeded/seeded_site.gd"
## Lost freight: a jackknifed lorry, dropped containers, or a lorry on its side.
const DECK := 1.15
const TONES: Array[StringName] = [&"freight_rust", &"freight_blue", &"freight_green", &"freight_grey"]
const CABS := [Color("74503f"), Color("566a70"), Color("6a715d"), Color("85837a")]


func _compose() -> void:
	BuildingKitMaterials.register(&"freight_rust", &"corrugated", Color("6f4b3e"))
	BuildingKitMaterials.register(&"freight_blue", &"corrugated", Color("50626a"))
	BuildingKitMaterials.register(&"freight_green", &"corrugated", Color("5b6552"))
	BuildingKitMaterials.register(&"freight_grey", &"corrugated", Color("74756f"))
	match layout:
		0: _jackknifed()
		1: _container_drop()
		2: _overturned()


func _tone() -> StringName:
	return TONES[rng.randi_range(0, TONES.size() - 1)]


func _jackknifed() -> void:
	const LENGTH := 8.4
	var body := pose(1.0, 0, -5.4, PI * 0.5 + rng.randf_range(-0.12, 0.06))
	trailer_gear(body, LENGTH, DECK)
	var lift := body * Transform3D(Basis.IDENTITY, Vector3(0, DECK, 0))
	freight_body(lift, LENGTH, 2.65, _tone(), {-1.0: rng.randf_range(1.9, 2.6)} if rng.randf() < 0.5 else {-1.0: 2.3, 1.0: 2.4})
	ramp(body, Vector3(0, 0, LENGTH * 0.5 + 2.9), Vector3(0, DECK + 0.14, LENGTH * 0.5 - 0.02), 1.6, &"steel")
	# The tractor folded round towards the road, still hitched at the kingpin.
	var cab := pose(0, 0, 0, PI * 0.5 + rng.randf_range(0.55, 1.05))
	cab.origin = body * Vector3(0, 0, -LENGTH * 0.5 + 0.85) - cab.basis.z * 1.6
	truck_cab(cab, CABS[rng.randi_range(0, 3)])
	# Load still aboard, and what slid out of the back.
	var stowed := body * Vector3(0.0, 0.0, -LENGTH * 0.5 + 1.0)
	furnish(CRATE_STACK, stowed.x * mirror, stowed.z, PI * 0.5, DECK + 0.14)
	cartons(body, -LENGTH * 0.5 + 2.2, DECK + 0.14)
	keep_clear([Vector2(7.6, -5.1), Vector2(8.8, -5.0), Vector2(9.8, -4.9)])
	crates(8.8, -2.6, rng.randi_range(3, 5), 2.0)
	pallets(10.8, -7.4, rng.randi_range(2, 5))
	furnish(CRATE_STACK, 5.2, -9.4, rng.randf_range(-0.4, 0.4))
	tyres(-9.2, -7.6, rng.randi_range(1, 4))
	drum(-1.6, -1.2, true)
	for i in 5: VignetteKit.traffic_cone(shape, pose(-6.0 + i * 2.6, 0, 3.6 + rng.randf_range(-0.6, 0.6)))
	litter(7.6, -3.4, 3.0, 14)
	stain(-4.0, -2.0, 0.9)
	weeds(1.0, -5.4, 3.4, 40)
	weeds(-5.2, -2.8, 2.0, 16)
	weeds(10.4, -7.6, 1.8, 12)
	var inside := body * Vector3(0, 0, 0.6)
	var mouth := body * Vector3(0, 0, 2.7)
	spot(inside.x * mirror, DECK + 0.14, inside.z, Vector3(mouth.x * mirror, DECK + 0.14, mouth.z))
	spot(6.4, 0.0, -1.4, Vector3(6.4, 0, -1.4))
	spot(11.2, 0.0, -4.6, Vector3(11.2, 0, -4.6))
	spot(1.6, 0.0, -9.4, Vector3(1.6, 0, -9.4))
	spot(-9.8, 0.0, -4.8)
	spot(-1.0, 0.0, 0.6)
	enemies([Vector2(-11, 1), Vector2(3, 1.4), Vector2(11.4, 2.4)])
	$BarrelDecoy.position = at(12.2, 0, -1.6)


func _container_drop() -> void:
	var west := pose(-7.4, 0, -4.8, rng.randf_range(0.05, 0.3))
	container(west, _tone(), {-1.0: 1.8, 1.0: 2.5})
	container(west * pose(rng.randf_range(-0.2, 0.2), 2.66, rng.randf_range(-0.4, 0.2), rng.randf_range(-0.14, 0.14)), _tone(), {-1.0: 0.0, 1.0: 0.0})
	container(pose(0.6, 0, -8.4, PI * 0.5 + rng.randf_range(-0.05, 0.05)), _tone(), {-1.0: 0.0, 1.0: 0.0})
	var east := pose(8.4, 0, -4.6, rng.randf_range(-0.5, -0.2))
	container(east, _tone(), {1.0: 2.2} if rng.randf() < 0.5 else {-1.0: 1.5, 1.0: 2.4})
	pallets(-1.8, -4.6, rng.randi_range(3, 7))
	pallets(0.2, -4.0, rng.randi_range(1, 4))
	keep_clear([Vector2(-6.6, -0.6), Vector2(7.2, -0.8), Vector2(6.4, 0.4)])
	crates(3.0, -4.4, rng.randi_range(2, 4), 1.4)
	var stowed := west * Vector3(0, 0, -2.3)
	furnish(CRATE_STACK, stowed.x * mirror, stowed.z, 0.0, 0.14)
	cartons(east, -2.45, 0.14)
	drum(3.4, 1.0, rng.randf() < 0.5)
	drum(-3.4, -0.4)
	tyres(12.0, 0.2, rng.randi_range(2, 5))
	if rng.randf() < 0.5: truck_cab(pose(-11.0, 0, 2.6, rng.randf_range(-0.4, 0.2) + PI * 0.5), CABS[rng.randi_range(0, 3)])
	litter(-0.6, -3.6, 4.0, 16)
	stain(3.0, 0.6, 0.8)
	for spot_at: Vector2 in [Vector2(-7.4, -4.8), Vector2(0.6, -8.4), Vector2(8.4, -4.6)]: weeds(spot_at.x, spot_at.y, 3.6, 34)
	for body: Transform3D in [west, east]:
		var inside := body * Vector3(0, 0, -0.4)
		var mouth := body * Vector3(0, 0, 1.5)
		spot(inside.x * mirror, 0.14, inside.z, Vector3(mouth.x * mirror, 0.14, mouth.z))
	spot(0.6, 0.0, -2.0, Vector3(0.6, 0, -2.0))
	spot(4.6, 0.0, -1.4, Vector3(4.6, 0, -1.4))
	spot(-3.6, 0.0, -6.2)
	spot(12.6, 0.0, -6.6)
	enemies([Vector2(-11.8, -8.8), Vector2(0, 2), Vector2(12, 3)])
	$BarrelDecoy.position = at(5.4, 0, 1.6)


func _overturned() -> void:
	const LENGTH := 7.6
	const HEIGHT := 2.65
	# Rolled onto its left side: local -X points down and the roof faces the road.
	var yaw := PI * 0.5 + rng.randf_range(-0.12, 0.12)
	var roll := Transform3D(Basis(Vector3.BACK, PI * 0.5 * mirror), Vector3.ZERO)
	var ground := pose(1.0, 1.235, -6.0, yaw)
	var body := ground * roll
	trailer_gear(body, LENGTH, DECK)
	var tear := rng.randf_range(-1.6, 0.4)
	freight_body(body * Transform3D(Basis.IDENTITY, Vector3(0, DECK, 0)), LENGTH, HEIGHT, _tone(), {-1.0 * mirror: PI * 0.5}, Vector2(tear, tear + 1.7))
	truck_cab(pose(-6.6, 1.235, -5.4, yaw + rng.randf_range(0.2, 0.5)) * roll, CABS[rng.randi_range(0, 3)])
	keep_clear([Vector2(1.85 + tear, -1.4), Vector2(1.85 + tear, -0.4), Vector2(5.7, -3.5), Vector2(6.8, -3.4)])
	crates(7.8, -3.4, rng.randi_range(3, 5), 2.0)
	crates(1.0, 0.2, rng.randi_range(2, 3), 1.6)
	pallets(10.8, -7.8, rng.randi_range(1, 3))
	drum(5.4, 0.2, true)
	drum(-3.2, 0.6, true)
	shape.rubble(at(-6.6, 0, -2.0), 1.4, 10, DARK.lightened(0.15), rng, 0.25)
	# The torn sheet lies where it landed, among the load.
	shape.jagged(Vector3(2.3, 0.05, 1.7), pose(tear * 0.8, 0.1, 0.2, 0.4, Vector3(0.05, 0, 0.04)), RUST, rng, 0.05)
	litter(4.6, -2.0, 4.4, 20)
	stain(-6.0, -2.4, 1.2)
	weeds(1.0, -7.6, 3.4, 34)
	weeds(-6.6, -6.0, 2.2, 18)
	spot(2.6, 0.06, -3.5, Vector3(2.6, 0.06, -3.5))
	spot(6.2, 0.0, -7.0, Vector3(6.2, 0, -7.0))
	spot(9.8, 0.0, -1.0, Vector3(9.8, 0, -1.0))
	spot(-2.4, 0.0, -1.2, Vector3(-2.4, 0, -1.2))
	spot(3.4, 0.0, -9.6, Vector3(3.4, 0, -9.6))
	spot(-10.6, 0.0, -2.6)
	spot(3.0, 0.0, 1.6)
	enemies([Vector2(-11, 2), Vector2(4, 3), Vector2(12, 1.6)])
	$BarrelDecoy.position = at(11.8, 0, -4.2)
