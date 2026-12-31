class_name OpeningWalk
## The door court and roadside turnaround are reserved even on a mined approach.

static func positions(home: SitePlan) -> Dictionary:
	var dice := home.rng("last_strike", 1)
	var side := home.right * (-1.0 if dice.randf() < 0.5 else 1.0)
	var body := home.door_court + home.front * dice.randf_range(-1.0, 3.0) + side * dice.randf_range(0.3, 1.25)
	return {"body": body, "cargo": body - side * 0.67 + home.front * 0.17,
		"crater": body + side * 3.85, "dud": home.parking - home.right * 5.6 + home.front * dice.randf_range(-3.0, 2.0)}


static func place(parent: Node3D, field: WorldField, fresh: bool) -> void:
	var home: SitePlan = field.opening.plan
	var spots := positions(home)
	# Both circles are level. The court has a visual layer of paving above
	# its collider. Sample once instead of querying terrain for every vertex.
	var road := field.height_at(spots.dud.x, spots.dud.y)
	var pavement := home.building.origin.y + RelayApron.TOP
	var dud := StrikeImpact.new()
	dud.name = "Dud"
	parent.add_child(dud)
	dud.setup(field.world_seed, spots.dud, true, true, func(_x, _z): return [road, Vector3.UP], 0.0)
	dud.finish()
	var crater := StrikeCrater.new()
	crater.name = "Strike"
	parent.add_child(crater)
	crater.build(field.world_seed, spots.crater, true, false, func(_x, _z): return [pavement, Vector3.UP])
	if not fresh: return
	var container := WorldEntities.get_container(parent)
	var body := preload("res://props/corpse.tscn").instantiate() as CorpseProp
	body.kind = "player"
	body.item_name = "Player remains"
	body.position = _above(field, spots.body, 0.32)
	body.basis = home.building.basis * Basis(Vector3.UP, home.rng("driver_pose", 1).randf_range(-0.45, 0.45)) * Basis(Vector3.RIGHT, -PI / 2)
	container.add_child(body)
	body._initialize()
	body.scrap_yields[ItemNames.UNKNOWN_MATERIAL] = Vector2.ONE * CorpseProp.PLAYER_ANOMALOUS_YIELD
	var demand := RelayDirectory.dispatch(field, WorldField.DISPATCH).opening_item()
	for recipe in RecipeCatalog.all():
		if recipe.display_name != demand: continue
		var item: Item = load(recipe.scene_path).instantiate()
		item.freeze = true
		item.position = Vector3(spots.cargo.x, pavement - item.get_placement_bounds().position.y, spots.cargo.y)
		item.basis = home.building.basis
		container.add_child(item)
		return


static func _above(field: WorldField, spot: Vector2, clearance: float) -> Vector3:
	return Vector3(spot.x, field.height_at(spot.x, spot.y) + clearance, spot.y)
