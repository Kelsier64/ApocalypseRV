extends RefCounted
## Closed exterior plans and shared build ownership. Relay placement is in
## test_open_sites.
const PLAN = preload("res://world/megashelter/megashelter_plan.gd")
const KIT = preload("res://world/megashelter/megashelter_kit.gd")
const ROOM = preload("res://world/megashelter/megashelter_room.gd")
const WAIT = preload("res://tests/support/test_wait.gd")
const NAV_SURFACE = preload("res://tests/support/nav_surface_probe.gd")

static func run(tree: SceneTree, world: Node3D, check: Callable) -> void:
	var ground_kinds := {}
	var wall_variants := {}
	var repair_geometry := {}
	var wall_detail_totals := {"lower":0,"upper":0,"walls":0,"spalls":0}
	for seed_value in range(64):
		var plan: Dictionary = PLAN.generate(seed_value)
		_check_wall_details(plan,wall_variants,repair_geometry,wall_detail_totals,check)
		_check_plan(plan,seed_value,check)
		_check_ground_details(plan,ground_kinds,check)
		_check_detail_geometry(plan,check)
		check.call(plan == PLAN.generate(seed_value),"Growth seed %d reproduces every module and collider" % seed_value)
	check.call(ground_kinds.size() == 4,"Megashelter sampled ground dressing includes all four service assemblies")
	check.call(wall_variants.has(4) and wall_variants.has(5) and wall_variants.has(6),"Megashelter sampled facades retain the original maintenance cover variants")
	check.call(repair_geometry.size() == 6,"Megashelter sampled facades include all six replacement repair assemblies")
	var varied_repairs := 0
	for signatures: Dictionary in repair_geometry.values():
		if signatures.size() > 1: varied_repairs += 1
	check.call(varied_repairs == 6,"Megashelter repairs vary their actual geometry within every assembly kind")
	check.call(wall_detail_totals.lower > 0 and wall_detail_totals.upper > 0 and wall_detail_totals.spalls > 0,"Megashelter sampled facades retain repairs across wall heights and exposed concrete damage")
	_check_seed_diversity(check)
	_check_custom_heights(check)
	_check_families(check)
	_check_ruins(ground_kinds,check)
	_check_fracture(check)
	for seed_value in range(10): _check_build(PLAN.generate(seed_value),check)
	for seed_value in range(5): _check_build(PLAN.generate(seed_value,null,-1,true),check)

static func _check_plan(plan: Dictionary, seed_value: int, check: Callable) -> void:
	var label := "Megashelter seed %d: " % seed_value
	check.call(plan.version == PLAN.PROFILE.CONTENT_VERSION and plan.seed == seed_value and plan.family == PLAN.family_of(seed_value) and not plan.has("template") and (plan.family != 0 or plan.growth_steps.size() >= 2), label + "versioned plan retains its seed, its family and a grown assembly without a template ID")
	var stepped: bool = plan.family == 0
	check.call(plan.structure in range(5) and plan.style in range(3), label + "structural treatment and facade style use separate valid choices")
	var sizes := MegashelterProfile.new()
	check.call(not stepped or (int(plan.width) in sizes.widths and int(plan.depth) in sizes.depths and plan.height in sizes.heights), label + "default dimensions retain the configured envelope choices")
	var building: AABB = plan.building_bounds
	var site: AABB = plan.site_bounds
	var maximum := POIConfig.definition(&"modular_megashelter").building_bounds
	check.call(building.position.is_finite() and building.size.is_finite() and building.size.x > 0.0 and building.size.y > 0.0 and building.size.z > 0.0 and maximum.encloses(building) and plan.width <= 64.0 and plan.depth <= 48.0 and plan.height <= 81.0, label + "structural dimensions and facade extents fit the declared maximum")
	check.call(site.encloses(building) and site.has_point(plan.access_point), label + "site bounds contain the structure and front approach")
	check.call(not plan.volumes.is_empty() and not plan.modules.is_empty() and not plan.collision_boxes.is_empty(), label + "plan contains structural, visual and physical members")
	var enclosed := true
	var supported := true
	var non_overlapping := true
	var footprint_area := 0.0
	for volume: AABB in plan.volumes:
		footprint_area += volume.size.x * volume.size.z
		enclosed = enclosed and volume.size.x > 0.0 and volume.size.y > 0.0 and volume.size.z > 0.0 and building.grow(0.001).encloses(volume) and volume in plan.collision_boxes
		# Structural masses are closed solid boxes. Upper blocks must touch an
		# underlying mass; decorative ribs and service fittings are separate.
		var contact := volume.position.y <= 0.01
		for lower: AABB in plan.volumes:
			if lower == volume: continue
			non_overlapping = non_overlapping and not lower.grow(-0.001).intersects(volume.grow(-0.001))
			if absf(lower.end.y - volume.position.y) < 0.01 and _contains_xz(lower, volume): contact = true
			# Overhangs, bridges and galleries hold on to a mass below or beside them.
			if not stepped and lower.position.y < volume.position.y and lower.grow(0.01).intersects(volume): contact = true
		# A polygonal deck carries its upper storeys without being a box itself.
		if plan.family == PLAN.FAMILIES.find(&"flak") and plan.modules.any(func(module: Dictionary) -> bool: return module.kind == "polygon" and absf(module.transform.origin.y + module.size.y - volume.position.y) < 0.01): contact = true
		supported = supported and contact
	check.call(enclosed and supported and non_overlapping, label + "closed structural masses meet without overlap, fully support upper footprints and retain complete collision")
	if stepped: check.call(_connected_ground_footprint(_grounded(plan.volumes)), label + "structural wings form one connected footprint through shared faces")
	if stepped: check.call(footprint_area < float(plan.width * plan.depth) - 0.01, label + "the footprint leaves genuine exterior space instead of filling one rectangular slab")
	var unique: Dictionary = {}
	var modules_valid := true
	var solid_modules_valid := true
	var solid_kinds: Dictionary = {}
	for module: Dictionary in plan.modules:
		var pose: Transform3D = module.transform
		var size: Vector3 = module.size
		var id := str(module.id)
		modules_valid = modules_valid and not id.is_empty() and not unique.has(id) and not str(module.kind).is_empty() and module.variant is int and pose.is_finite() and size.is_finite() and size.x > 0.0 and size.y > 0.0 and size.z > 0.0
		var pieces: Array[Dictionary] = KIT.pieces(module.kind, size, module.variant,module.get("repair_variant",-1))
		modules_valid = modules_valid and module.kind in PLAN.KINDS and not pieces.is_empty()
		for piece: Dictionary in pieces:
			var piece_pose := pose * Transform3D(piece.get("basis",Basis.IDENTITY),piece.center)
			modules_valid = modules_valid and piece.center.is_finite() and piece.size.is_finite() and piece.size.x > 0.0 and piece.size.y > 0.0 and piece.size.z > 0.0 and building.grow(0.01).encloses(piece_pose * AABB(-piece.size * 0.5, piece.size))
		if module.kind in ["pier", "roof_plant", "drain"]:
			solid_kinds[module.kind] = true
			solid_modules_valid = solid_modules_valid and module.get("solid", false)
		if module.get("solid", false):
			solid_modules_valid = solid_modules_valid and _collides(plan, module)
		unique[id] = true
	check.call(modules_valid, label + "module identities, transforms and bounds are finite, unique and enclosed")
	check.call(solid_modules_valid and (solid_kinds.has("roof_plant") or not stepped) and solid_kinds.has("drain"), label + "structural fittings and service equipment retain their complete solid module collision envelopes")
	var collision_enclosed := true
	for box: AABB in plan.collision_boxes:
		collision_enclosed = collision_enclosed and box.size.x > 0.0 and box.size.y > 0.0 and box.size.z > 0.0 and building.grow(0.01).encloses(box)
	for turned: Dictionary in plan.turned_boxes:
		collision_enclosed = collision_enclosed and is_equal_approx(turned.transform.basis.y.y, 1.0) and building.grow(0.01).encloses(turned.transform * AABB(-turned.size * 0.5, turned.size))
	check.call(collision_enclosed, label + "closed-door collision remains inside declared bounds")
	_check_facade_and_equipment_clearance(plan, label, check)
	_check_entrance_clearance(plan, label, check)
	_check_doors(plan, label, check)

## Axis-aligned parts collide as their bounds, turned ones as an upright box in their own frame.
static func _collides(plan: Dictionary, module: Dictionary) -> bool:
	if PLAN.module_bounds(module) in plan.collision_boxes: return true
	var middle: Vector3 = module.transform * Vector3(0, module.size.y * 0.5, -module.size.z * 0.5)
	return plan.turned_boxes.any(func(turned: Dictionary) -> bool:
		return turned.transform.basis.is_equal_approx(module.transform.basis) and AABB(-turned.size * 0.5, turned.size).has_point(turned.transform.affine_inverse() * middle))

static func _check_entrance_clearance(plan: Dictionary, label: String, check: Callable) -> void:
	var portal := AABB()
	for module: Dictionary in plan.modules:
		if module.kind == "entrance": portal = PLAN.module_bounds(module)
	var blocked := false
	for module: Dictionary in plan.modules:
		# The authored closed leaves/header are intentional. Foreign reinforcement
		# beams must clear the entire portal, not just the distant access marker.
		if module.kind == "beam" and module.get("solid", false):
			blocked = blocked or PLAN.module_bounds(module).intersects(portal.grow(-0.01))
	check.call(portal.size.x > 0.0 and not blocked, label + "structural beams leave the full entrance portal clear")

## The leaves and their fittings stay behind the solid that closes the portal,
## and the way in stays on the side a dead station's growth leaves open.
static func _check_doors(plan: Dictionary, label: String, check: Callable) -> void:
	var entrance: Dictionary = plan.modules.filter(func(module: Dictionary) -> bool: return module.kind == "entrance")[0]
	var closing := AABB()
	for box: AABB in plan.collision_boxes:
		if box.has_point(entrance.transform * Vector3(0, 1, -entrance.size.z)) and box.size.x < entrance.size.x: closing = box
	var behind := closing.has_volume()
	var openings: Array[AABB] = []
	var leaves: Array[AABB] = []
	for piece: Dictionary in KIT.pieces(entrance.kind, entrance.size, entrance.variant):
		var bounds: AABB = entrance.transform * Transform3D(piece.get("basis", Basis.IDENTITY), piece.center) * AABB(-piece.size * 0.5, piece.size)
		var local: AABB = Transform3D(piece.get("basis", Basis.IDENTITY), piece.center) * AABB(-piece.size * 0.5, piece.size)
		if piece.shade == 0.0: openings.append(local)
		elif piece.material == 1: leaves.append(local)
		if bounds.position.x >= closing.position.x - 0.01 and bounds.end.x <= closing.end.x + 0.01 and bounds.end.y <= closing.end.y + 0.02:
			behind = behind and bounds.end.z <= closing.end.z + 0.001
	check.call(behind, label + "doors and their fittings stay behind the portal's closing collider")
	check.call(openings.size() == 1 and openings[0].end.x < RelayGrounds.PATH_RIGHT and signf(openings[0].end.x) == signf(ROOM.PEDESTRIAN_DOOR_X), label + "one pedestrian door stands on the open side, matching the reception inside")
	# A leaf swung on its hinge gets deeper and narrower than the shut one.
	var shut := openings.size() == 1 and leaves.any(func(leaf: AABB) -> bool:
		return leaf.size.z < 0.15 and leaf.size.x > openings[0].size.x * 0.85 and leaf.size.y > openings[0].size.y * 0.9 and leaf.position.z > openings[0].end.z and absf(leaf.get_center().x - openings[0].get_center().x) < 0.05)
	check.call(shut, label + "the pedestrian door is shut in its frame")

static func _check_ground_details(plan: Dictionary, seen_kinds: Dictionary, check: Callable) -> void:
	var label := "Megashelter seed %d: " % int(plan.seed)
	var kinds := ["service_cabinet","pipe_manifold","intake_hood","wall_salvage"]
	var fan_free := true
	var by_id := {}
	var dressing_bounds: Array[AABB] = []
	for module: Dictionary in plan.modules:
		by_id[module.id] = module
		fan_free = fan_free and module.kind != "service_fan"
		if module.kind in kinds or module.kind == "portal_canopy": dressing_bounds.append(PLAN.module_bounds(module))
	check.call(fan_free,label + "generated ground dressing omits the disabled service fan")
	var obstacles: Array[AABB] = []
	for bounds: AABB in plan.collision_boxes:
		if bounds not in dressing_bounds: obstacles.append(bounds)
	var portal := AABB(Vector3(plan.access_point.x-6.5,0,float(plan.depth)/2+1.9),Vector3(13,9.1,8.1))
	var anchors: Array[Vector3] = []
	var mounted := true
	var clear := true
	var approachable := true
	var canopy_count := 0
	for module: Dictionary in plan.modules:
		if module.kind == "portal_canopy":
			canopy_count += 1
			mounted = mounted and module.get("solid",false) and PLAN.module_bounds(module) in plan.collision_boxes and is_equal_approx(module.transform.origin.y,9.02)
			continue
		if module.kind not in kinds: continue
		seen_kinds[module.kind] = true
		var bounds := PLAN.module_bounds(module)
		var anchor: Dictionary = by_id.get(module.get("decoration_anchor",""),{})
		if anchor.is_empty():
			mounted = false
			continue
		var expected: Transform3D = anchor.transform * Transform3D(Basis.IDENTITY,Vector3(0,0,module.size.z+0.02))
		mounted = mounted and anchor.kind in ["wall","rib_wall"] and (anchor.variant < 4 or anchor.variant == 7) and absf(anchor.transform.origin.y) < 0.01 and module.transform.is_equal_approx(expected) and module.get("solid",false) and bounds in plan.collision_boxes and bounds.position.y >= -0.01 and bounds.end.y <= 7.11
		for previous: Vector3 in anchors: clear = clear and previous.distance_to(anchor.transform.origin) >= 7.49
		anchors.append(anchor.transform.origin)
		clear = clear and not bounds.intersects(portal) and module.has("clearance_bounds")
		if module.has("clearance_bounds"):
			var clearance: AABB = module.clearance_bounds
			var local_bounds: AABB = module.transform.affine_inverse() * bounds
			var local_clearance: AABB = module.transform.affine_inverse() * clearance
			clear = clear and clearance.position.is_finite() and clearance.size.is_finite() and clearance.size.x > 0 and clearance.size.y > 0 and clearance.size.z > 0 and bounds.grow(0.001).encloses(clearance)
			clear = clear and absf(local_clearance.position.x-local_bounds.position.x) < 0.001 and absf(local_clearance.position.y-local_bounds.position.y) < 0.001 and local_clearance.end.is_equal_approx(local_bounds.end) and local_clearance.position.z <= -module.size.z+0.361
			for obstacle: AABB in obstacles: clear = clear and not clearance.grow(0.119).intersects(obstacle)
		approachable = approachable and module.has("approach_bounds")
		if module.has("approach_bounds"):
			var approach: AABB = module.approach_bounds
			var expected_approach: AABB = module.transform * AABB(Vector3(-module.size.x/2,0,0.2),Vector3(module.size.x,3,7))
			approachable = approachable and approach.position.is_equal_approx(expected_approach.position) and approach.size.is_equal_approx(expected_approach.size)
			# Check the final plan, including fixtures appended after this one.
			for obstacle: AABB in plan.collision_boxes:
				if obstacle != bounds: approachable = approachable and not approach.intersects(obstacle)
		obstacles.append(bounds)
	check.call(mounted and not anchors.is_empty() and canopy_count == 1,label + "ground service assemblies attach to backed ground bays and retain solid bounds below 7.1m; one canopy sits on the portal header")
	check.call(clear,label + "ground service assemblies clear the reserved entrance, structural obstacles and neighbouring fittings")
	check.call(approachable,label + "each ground service assembly retains a clear seven-metre walk-up apron after every fixture is placed")

static func _check_wall_details(plan: Dictionary, seen_variants: Dictionary, repair_geometry: Dictionary, totals: Dictionary, check: Callable) -> void:
	var baseline_variants := true
	var repair_assignments := true
	var baseline_covers := 0
	var repair_count := 0
	for module: Dictionary in plan.modules:
		if module.kind not in ["wall","rib_wall"]:
			repair_assignments = repair_assignments and not module.has("repair_variant")
			continue
		totals.walls += 1
		baseline_variants = baseline_variants and module.variant in range(8)
		seen_variants[int(module.variant)] = true
		if module.variant in [3,7]: totals.spalls += 1
		if module.variant not in [4,5,6]:
			repair_assignments = repair_assignments and not module.has("repair_variant")
			continue
		baseline_covers += 1
		if module.transform.origin.y <= 18.0: totals.lower += 1
		else: totals.upper += 1
		if not module.has("repair_variant"): continue
		var repair_variant: int = module.get("repair_variant",-1)
		repair_assignments = repair_assignments and repair_variant >= 8
		if repair_variant < 8: continue
		repair_count += 1
		var repair_kind := (repair_variant-8)%6
		if not repair_geometry.has(repair_kind): repair_geometry[repair_kind] = {}
		# Exclude the backing wall/rib and appearance metadata: only repair
		# geometry should establish variation within an assembly kind.
		var pieces := KIT.pieces(module.kind,module.size,module.variant,repair_variant)
		var geometry: Array = []
		for piece: Dictionary in pieces.slice(2 if module.kind == "rib_wall" else 1):
			geometry.append([piece.center,piece.size,piece.get("basis",Basis.IDENTITY),piece.get("shape","box")])
		repair_geometry[repair_kind][str(geometry)] = true
	check.call(baseline_variants,"Megashelter seed %d retains the original eight facade variants" % int(plan.seed))
	check.call(repair_assignments and repair_count <= baseline_covers,"Megashelter seed %d replaces only existing cover bays and retains their original variants" % int(plan.seed))

static func _check_detail_geometry(plan: Dictionary, check: Callable) -> void:
	var chips_valid := true
	var normals_valid := true
	var spalls_present := true
	var grounded := true
	var forecourt_valid := true
	var pieces: Array[Dictionary] = []
	for module: Dictionary in plan.modules:
		if module.kind in ["wall","rib_wall"]:
			for piece: Dictionary in KIT.pieces(module.kind,module.size,module.variant,module.get("repair_variant",-1)):
				if piece.get("shape","") == "spall": pieces.append(piece)
		if module.kind != "wall_salvage": continue
		var has_spall := false
		for piece: Dictionary in KIT.pieces(module.kind,module.size,module.variant):
			if piece.get("shape","") == "spall":
				pieces.append(piece)
				has_spall = true
			if piece.get("shape","") == "chip":
				pieces.append(piece)
				if piece.center.y < 0.5:
					grounded = grounded and absf(piece.center.y-piece.size.y*0.5) < 0.001
		spalls_present = spalls_present and has_spall
	var forecourt_pose := Transform3D(Basis.IDENTITY,Vector3(plan.access_point.x,0,float(plan.depth)*0.5+5.2))
	for piece: Dictionary in MegashelterDetails.forecourt(int(plan.seed)):
		var pose := forecourt_pose*Transform3D(piece.get("basis",Basis.IDENTITY),piece.center)
		forecourt_valid = forecourt_valid and (plan.site_bounds as AABB).encloses(pose*AABB(-piece.size*0.5,piece.size))
		forecourt_valid = forecourt_valid and piece.center.y+piece.size.y*0.5 <= 0.0401
		if piece.get("shape","") in ["chip","paver"]: pieces.append(piece)
	for piece: Dictionary in pieces:
		var batch := KIT.Batch.new()
		batch.add_piece(Transform3D.IDENTITY,piece)
		var pose := Transform3D(piece.get("basis",Basis.IDENTITY),piece.center)
		for vertex: Vector3 in batch.vertices:
			chips_valid = chips_valid and vertex.is_finite() and AABB(-piece.size*0.5,piece.size).grow(0.0001).has_point(pose.affine_inverse()*vertex)
		normals_valid = normals_valid and not batch.vertices.is_empty() and batch.normals.size() == batch.vertices.size()
		for normal: Vector3 in batch.normals:
			normals_valid = normals_valid and normal.is_finite() and absf(normal.length()-1.0) < 0.001
	check.call(chips_valid and grounded,"Megashelter spalls, chips and pavers stay inside declared bounds and fallen wall debris rests on the ground")
	check.call(normals_valid and spalls_present,"Megashelter fractured surfaces have finite unit normals and broken walls retain their original spalls")
	check.call(forecourt_valid,"Megashelter entrance paving and its edge debris fit the declared site bounds")
	var corrosion_values := {}
	var corrosion_valid := true
	for sample in range(16):
		var module_id := "facade:%d" % sample
		var amount := MegashelterDetails.corrosion_amount(int(plan.seed),module_id)
		corrosion_valid = corrosion_valid and is_finite(amount) and amount >= 0.12 and amount <= 0.95
		corrosion_valid = corrosion_valid and amount == MegashelterDetails.corrosion_amount(int(plan.seed),module_id)
		corrosion_values[amount] = true
	var steel_piece := {"center":Vector3.ZERO,"size":Vector3.ONE,"material":2,"shade":1.0,"steel_corrosion":0.37}
	var steel_batch := KIT.Batch.new()
	steel_batch.add_piece(Transform3D.IDENTITY,steel_piece)
	var alpha_valid := not steel_batch.colors.is_empty()
	for color: Color in steel_batch.colors: alpha_valid = alpha_valid and absf(color.a-0.37) < 0.0001
	steel_piece.erase("steel_corrosion")
	var original_batch := KIT.Batch.new()
	original_batch.add_piece(Transform3D.IDENTITY,steel_piece)
	alpha_valid = alpha_valid and not original_batch.colors.is_empty()
	for color: Color in original_batch.colors: alpha_valid = alpha_valid and color.a == 0.0
	check.call(corrosion_valid and corrosion_values.size() > 1,"Megashelter facade corrosion varies reproducibly within its declared range")
	check.call(alpha_valid,"Megashelter steel batches preserve supplied corrosion and leave unmodified steel at zero")

## What each silhouette promises from the road, over the seeds of every family.
static func _check_families(check: Callable) -> void:
	for family in PLAN.FAMILIES.size():
		var name: StringName = PLAN.FAMILIES[family]
		var shapes := {}
		var recognisable := true
		var open := true
		var readable := true
		var low := true
		var fitted := true
		var plant := 0
		for sample in 40:
			var plan: Dictionary = PLAN.generate(PLAN.seed_for(sample * 31, family))
			shapes[str([plan.volumes, plan.rounds])] = true
			var ground: Array = plan.volumes.filter(func(volume: AABB) -> bool: return volume.position.y < 0.01)
			var raised: Array = plan.volumes.filter(func(volume: AABB) -> bool: return volume.position.y > 0.01)
			match name:
				&"silo": recognisable = recognisable and plan.rounds.size() >= 3
				&"flak": recognisable = recognisable and plan.modules.filter(func(module: Dictionary) -> bool: return module.kind == "nest").size() == 4 and not plan.overhead.is_empty()
				&"topheavy":
					var widest := 0.0
					for volume: AABB in raised: widest = maxf(widest, volume.size.x)
					recognisable = recognisable and widest >= ground[0].size.x * 1.4
				&"twin": recognisable = recognisable and not raised.is_empty() and raised.all(func(bridge: AABB) -> bool: return bridge.position.y >= ground[2].end.y + 4.5)
			# Growth stays behind the entrance wall and below the body.
			if family > 0:
				for annex: Dictionary in plan.growth_steps:
					low = low and annex.rect.end.y * 4 < plan.depth * 0.5 and annex.height <= plan.height * 0.4
			# The RV turns on the court, whatever stands beside or over it.
			var court := Vector2(plan.access_point.x, plan.depth * 0.5 + RelayGrounds.COURT + 4.0)
			for rect: Rect2 in plan.footprint:
				open = open and court.distance_to(court.clamp(rect.position, rect.end)) > RelayGrounds.COURT + 1.0
			for box: AABB in plan.collision_boxes:
				if box.position.y < 6.0 and box.end.z > plan.depth * 0.5 + 11.0: open = false
			# Nothing solid stands between the road and the painted code.
			var sheet := AABB(plan.code_point + Vector3(-StationCode.WIDTH, -StationCode.HEIGHT * 0.45, 1.6), Vector3(StationCode.WIDTH * 2.0, StationCode.HEIGHT * 0.9, 30))
			for box: AABB in plan.collision_boxes: readable = readable and not box.intersects(sheet)
			# Dressing a cast member may not swell the box the player bumps into.
			for module: Dictionary in plan.modules:
				if module.kind not in ["soffit", "haunch", "fin", "nest", "silo_chute", "silo_hatch", "silo_riser"]: continue
				var part := PLAN._local_bounds(module)
				var room := AABB(Vector3(-module.size.x * 0.5, 0, -module.size.z), module.size)
				fitted = fitted and room.grow(0.05).encloses(part) and part.grow(0.05).encloses(room)
				if str(module.kind).begins_with("silo_"): plant += 1
		check.call(fitted, "Cast members of %s stations fill exactly the box they collide with" % name)
		check.call((plant >= 80) == (name == &"silo"), "Silos, and only they, carry loading plant at their feet: %d parts" % plant)
		check.call(recognisable, "Every %s station keeps the features that name its family" % name)
		check.call(shapes.size() >= 36, "The seed varies %s stations inside the family: %d of 40" % [name, shapes.size()])
		check.call(low, "Annexes of %s stations stay low and behind the entrance" % name)
		check.call(open, "The turning court of %s stations stays open" % name)
		check.call(readable, "The station code of %s stations stays in view" % name)
	var profile := WorldProfile.new()
	var side := profile.relay_group_side
	var apart := true
	for x in range(-6, 7):
		for y in range(-6, 7):
			var own := RelayDirectory.silhouette(42, Vector2i(x, y) * side, profile)
			for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]:
				apart = apart and own != RelayDirectory.silhouette(42, (Vector2i(x, y) + step) * side, profile)
	check.call(apart, "Neighbouring relay groups never share a silhouette")

## A ruin is the same building broken open: what the player relies on stays, and
## the debris leaves the way in, the court and the lot's edge alone.
static func _check_ruins(ground_kinds: Dictionary, check: Callable) -> void:
	for family in PLAN.FAMILIES.size():
		var name: StringName = PLAN.FAMILIES[family]
		var heavy := 0
		var facing := 0
		var heaped := 0
		var places := {}
		var same := true
		var kept := true
		var clear := true
		var modelled := true
		for sample in 40:
			var seed_value := PLAN.seed_for(sample * 37, family)
			var whole: Dictionary = PLAN.generate(seed_value)
			var plan: Dictionary = PLAN.generate(seed_value, null, -1, true)
			var ruin: Dictionary = plan.ruin
			var bites: Array[Dictionary] = []
			bites.assign(ruin.bites)
			same = same and whole.ruin.is_empty() and plan.volumes == whole.volumes and plan.rounds == whole.rounds and plan.code_point == whole.code_point \
				and plan.access_point == whole.access_point and AntennaTower.spot(plan) == AntennaTower.spot(whole)
			if sample < 4:
				check.call(plan == PLAN.generate(seed_value, null, -1, true), "Ruin seed %d repeats" % seed_value)
				_check_plan(plan, seed_value, check)
				_check_ground_details(plan, ground_kinds, check)
			heavy += int(ruin.heavy)
			facing += int(bites.any(func(bite: Dictionary) -> bool: return bite.at.z > 0.0))
			heaped += int(not ruin.heaps.is_empty())
			kept = kept and not (ruin.heaps.is_empty() and ruin.scree.is_empty())
			places[str(bites)] = true
			kept = kept and bites.size() in [1, 2]
			var mast := AntennaTower.spot(plan).origin
			for x: float in [-1.0, 0.0, 1.0]:
				for y: float in [-1.0, 0.0, 1.0]:
					kept = kept and MegashelterRuin.distance(bites, plan.code_point + Vector3(x * StationCode.WIDTH * 0.5, y * StationCode.HEIGHT * 0.5, 0)) > 0.0
					kept = kept and MegashelterRuin.distance(bites, plan.access_point + Vector3(x * 6.0, 4.5 + y * 4.0, -8.0)) > 0.0
					for z: float in [-1.0, 1.0]: kept = kept and MegashelterRuin.distance(bites, mast + Vector3(x * 3.0, y * 3.0 - 3.0, z * 3.0)) > 0.0
			var front: float = plan.depth * 0.5
			var court := Vector2(plan.access_point.x, front + RelayGrounds.COURT + 4.0)
			var lot: AABB = POIConfig.definition(&"modular_megashelter").building_bounds
			for heap: Dictionary in ruin.heaps:
				var foot: Rect2 = heap.foot
				clear = clear and court.distance_to(court.clamp(foot.position, foot.end)) > RelayGrounds.COURT + 1.0 and foot in plan.footprint \
					and not foot.grow(1.0).intersects(Rect2(plan.access_point.x - 7.0, front, 14.0, 60.0)) \
					and foot.position.x > lot.position.x and foot.end.x < lot.end.x and foot.position.y > lot.position.z and foot.end.y < lot.end.z
				for tier: Dictionary in heap.tiers: clear = clear and tier in plan.turned_boxes
			if sample >= 6: continue
			var points: PackedVector3Array = MegashelterBreaks.arrays(plan)[Mesh.ARRAY_VERTEX]
			modelled = modelled and points.size() > 3000 and points.size() < 120000
			for index in range(0, points.size(), 7): modelled = modelled and points[index].is_finite() and plan.building_bounds.grow(4.0).has_point(points[index])
		check.call(same, "A ruined %s station keeps its masses, code, door and mast" % name)
		check.call(kept, "One or two bites of a %s ruin drop debris and spare the mast, the code and the portal" % name)
		check.call(clear, "Heaps of a %s ruin keep off the way in and the court, and collide as drawn" % name)
		check.call(modelled, "Broken parts of a %s ruin are modelled inside its bounds" % name)
		check.call(places.size() >= 38 and heavy >= 22 and heavy < 40 and facing >= 36 and heaped >= 38, "%s ruins vary, mostly break wide open towards the road and drop debris (%d heavy, %d facing, %d with a heap of 40)" % [name, heavy, facing, heaped])

## The shader cuts where the plan says: both copies of the fracture agree.
static func _check_fracture(check: Callable) -> void:
	var numbers := RegEx.create_from_string("-?\\d+\\.\\d+")
	var read := func(path: String, from: String, to: String) -> Array:
		var text := FileAccess.get_file_as_string(path)
		var start := text.find(from)
		return numbers.search_all(text.substr(start, text.find(to, start) - start)).map(func(found: RegExMatch) -> float: return found.get_string().to_float())
	var shader: Array = read.call("res://world/megashelter/megashelter_bite.gdshaderinc", "float bite_fracture", "}")
	var script: Array = read.call("res://world/megashelter/megashelter_ruin.gd", "static func fracture", "static func _wave")
	check.call(shader.size() == 18 and shader == script, "The ruin shader and MegashelterRuin share one fracture")

static func _check_custom_heights(check: Callable) -> void:
	# Valid floor-aligned profiles need not be multiples of a facade band.
	var profile := MegashelterProfile.new()
	profile.widths = PackedInt32Array([56])
	profile.depths = PackedInt32Array([40])
	for height: float in [58.5, 63.0, 72.0]:
		profile.heights = PackedFloat32Array([height])
		check.call(profile.validate().is_empty(), "Megashelter custom height %.1f is a valid authoring profile" % height)
		for sample in range(8):
			var plan: Dictionary = PLAN.generate(42+sample,profile,0)
			_check_facade_and_equipment_clearance(plan, "Megashelter height %.1f sample %d: " % [height, sample], check)
			_check_entrance_clearance(plan, "Megashelter height %.1f sample %d: " % [height, sample], check)

static func _check_facade_and_equipment_clearance(plan: Dictionary, label: String, check: Callable) -> void:
	var walls_backed := true
	var equipment_clear := true
	for module: Dictionary in plan.modules:
		if module.kind in ["wall", "rib_wall"]:
			# Facades sit just outside the solid boundary. Probe through their
			# thickness to identify the actual wing supporting this wall band.
			var probe: Vector3 = module.transform * Vector3(0, 0, -2.25)
			var backed := false
			for volume: AABB in plan.volumes:
				if _contains_xz(volume, AABB(probe, Vector3.ZERO)):
					backed = backed or volume.end.y + 0.01 >= module.transform.origin.y + module.size.y
			for body: Vector3 in plan.rounds: backed = backed or Vector2(probe.x, probe.z).distance_to(Vector2(body.x, body.y)) < body.z
			walls_backed = walls_backed and backed
		elif module.kind == "roof_plant":
			var plant: AABB = PLAN.module_bounds(module)
			for volume: AABB in plan.volumes:
				if volume.end.y <= plant.position.y or volume.position.y > plant.end.y: continue
				# Taller wings carry outward facade fittings. Their horizontal
				# clearance must remain free all the way down to the plant roof.
				var facade := AABB(volume.position - Vector3(3.15, 0, 3.15), volume.size + Vector3(6.3, 0, 6.3))
				equipment_clear = equipment_clear and not facade.intersects(plant.grow(-0.001))
	check.call(walls_backed, label + "every facade wall band ends at or below its backing wing roof")
	check.call(equipment_clear, label + "roof equipment clears taller wings and their projecting facade fittings")

static func _check_seed_diversity(check: Callable) -> void:
	var profile := MegashelterProfile.new()
	profile.widths = PackedInt32Array([56])
	profile.depths = PackedInt32Array([40])
	profile.heights = PackedFloat32Array([67.5])
	var silhouettes: Dictionary = {}
	var counts: Dictionary = {}
	var combinations: Dictionary = {}
	for seed_value in range(128):
		var plan: Dictionary = PLAN.generate(seed_value,profile,0)
		silhouettes[_footprint_signature(_grounded(plan.volumes))] = true
		counts[plan.growth_steps.size()] = true
		combinations[Vector2i(plan.structure,plan.style)] = true
		_check_growth_trace(plan,check)
	print("MEGASHELTER_GROWTH_DIVERSITY samples=128 canonical_footprints=",silhouettes.size()," module_counts=",counts.keys()," structure_palette_pairs=",combinations.size())
	check.call(silhouettes.size() >= 48,"Growth creates at least48 distinct footprints after discarding heights, translation, rotation and reflection")
	check.call(counts.size() >= 3 and combinations.size() == 15,"Growth has variable assembly length and independently combines all structure/palette pairs")

static func _check_growth_trace(plan: Dictionary,check: Callable) -> void:
	var steps: Array = plan.growth_steps
	var valid := true
	var expected_area := 0.0
	for index in range(steps.size()):
		var step: Dictionary = steps[index]
		var rect: Rect2i = step.rect
		expected_area += rect.get_area()*16.0
		valid = valid and Rect2i(0,0,int(plan.width/4),int(plan.depth/4)).encloses(rect)
		if index == 0:
			valid = valid and step.parent == -1 and rect.end.y == int(plan.depth/4) and rect.size.x >= 4
		else:
			valid = valid and step.parent >= 0 and step.parent < index
			var parent: Rect2i = steps[step.parent].rect
			var contact_x := mini(rect.end.x,parent.end.x)-maxi(rect.position.x,parent.position.x)
			var contact_z := mini(rect.end.y,parent.end.y)-maxi(rect.position.y,parent.position.y)
			valid = valid and ((contact_x >= 2 and (rect.end.y == parent.position.y or rect.position.y == parent.end.y)) or (contact_z >= 2 and (rect.end.x == parent.position.x or rect.position.x == parent.end.x)))
		for earlier in range(index): valid = valid and not rect.intersects(steps[earlier].rect)
	var actual_area := 0.0
	for volume: AABB in _grounded(plan.volumes): actual_area += volume.size.x*volume.size.z
	check.call(valid and is_equal_approx(expected_area,actual_area),"Each growth module attaches by a full face to an earlier parent and contributes real occupied area")
	var approach := AABB(plan.access_point+Vector3(-1,0,-1),Vector3(2,3,2))
	for box: AABB in plan.collision_boxes: valid = valid and not approach.intersects(box)
	check.call(valid,"Growth keeps the front approach free of solid geometry")

static func _footprint_signature(volumes: Array) -> String:
	var cells: Array[Vector2i] = []
	for volume: AABB in volumes:
		for z in range(roundi(volume.position.z/4),roundi(volume.end.z/4)):
			for x in range(roundi(volume.position.x/4),roundi(volume.end.x/4)): cells.append(Vector2i(x,z))
	var signatures: Array[String] = []
	for turn in range(4):
		for mirror in range(2):
			var points: Array[Vector2i] = []
			var minimum := Vector2i(10000,10000)
			for cell in cells:
				var point := Vector2i(-cell.x if mirror else cell.x,cell.y)
				for rotation_index in range(turn): point = Vector2i(-point.y,point.x)
				points.append(point)
				minimum = minimum.min(point)
			var encoded: Array[String] = []
			for point in points: encoded.append("%d,%d" % [point.x-minimum.x,point.y-minimum.y])
			encoded.sort()
			signatures.append(";".join(encoded))
	signatures.sort()
	return signatures[0]

static func _check_build(plan: Dictionary, check: Callable) -> void:
	var site := _site(plan)
	var visual := POIConfig.instantiate_site(site, true)
	var collision := POIConfig.instantiate_site(site, false)
	var definition := POIConfig.definition_for_site(site)
	check.call(visual != null and collision != null and definition != null, "Megashelter shared factory builds visual and neighbour-only instances")
	if visual == null or collision == null or definition == null:
		if visual != null: visual.free()
		if collision != null: collision.free()
		return
	check.call(definition.validate_scene(visual).is_empty() and definition.validate_scene(collision).is_empty(), "Both megashelter build modes satisfy the POI scene contract")
	check.call(definition.kind == PoiDefinition.Kind.INSTANCE_ENTRANCE and definition.interior_profile == &"megashelter" and definition.placement_modes == PoiDefinition.Placement.OFF_ROAD and definition.enemy_count_range == Vector2i.ZERO and definition.content_version == plan.version, "Megashelter is a versioned peaceful wilderness instance entrance")
	# A station with real floors is hollow: its colliders come from the layout of its rooms.
	var places := StationLayout.of(plan)
	var expected: Array = []
	if places != null:
		for solid in places.solids: expected.append([solid.pose, solid.size, false, true] if solid.has("size") else [Transform3D.IDENTITY, solid.points, false, true])
	else:
		for box: AABB in plan.collision_boxes:
			expected.append([Transform3D(Basis.IDENTITY, box.get_center()), box.size, false, true])
		for turned: Dictionary in plan.turned_boxes: expected.append([turned.transform, turned.size, false, true])
	check.call(_collision_snapshot(visual) == _collision_snapshot(collision) and _collision_snapshot(visual).size() == expected.size(), "Owner and neighbour consume identical complete collision plans")
	check.call(_collision_snapshot(visual) == expected, "Megashelter physical boxes exactly match their declared plan")
	check.call(visual.get_meta("navigation_solid_geometry", false) and collision.get_meta("navigation_solid_geometry", false), "Both megashelter factory modes declare closed solid navigation geometry")
	_check_appearance_metadata(plan, visual, check)
	check.call(not visual.find_children("*", "MeshInstance3D", true, false).is_empty() and collision.find_children("*", "MeshInstance3D", true, false).is_empty(), "Neighbour factory omits only visual mesh construction")
	var bounds_ok := true
	var shapes_solid := true
	# The relay tower stands on a roof, above the planned building.
	var tower := visual.get_node("Visuals/AntennaTower") as Node3D
	check.call((plan.building_bounds as AABB).has_point(tower.position), "The relay tower stands on the building")
	for mesh: MeshInstance3D in visual.get_node("Visuals").find_children("*", "MeshInstance3D", true, false):
		if tower.is_ancestor_of(mesh): continue
		bounds_ok = bounds_ok and (plan.building_bounds as AABB).grow(0.02).encloses(_local_pose(visual, mesh) * mesh.get_aabb())
	for mesh: MeshInstance3D in visual.get_node("Furnishings").find_children("*", "MeshInstance3D", true, false):
		bounds_ok = bounds_ok and (plan.site_bounds as AABB).grow(0.02).encloses(_local_pose(visual, mesh) * mesh.get_aabb())
	for shape: CollisionShape3D in visual.get_node("Collision").get_children():
		shapes_solid = shapes_solid and (shape.shape is BoxShape3D or places != null and shape.shape is ConvexPolygonShape3D) and not shape.disabled and shape.get_meta("navigation_solid", false)
	check.call(bounds_ok and shapes_solid, "Megashelter rendered extents are enclosed and every static box excludes interior navigation")
	check.call(visual.get_node("LootSpawns").get_child_count() == 0 and visual.find_children("*", "PoiEntrance", true, false).size() == 1 and visual.get_node_or_null("Entrance") is PoiEntrance and visual.get_node_or_null("ReturnPoint") is Marker3D and collision.get_node_or_null("Entrance") is PoiEntrance and collision.get_node_or_null("ReturnPoint") is Marker3D and visual.find_children("*", "PoiLootPoint", true, false).is_empty() and visual.find_children("*", "CharacterBody3D", true, false).is_empty(), "Megashelter exterior has one transition entrance and return marker without outdoor loot or actors")
	var before := _collision_snapshot(visual)
	visual.configure_exterior(plan, true)
	check.call(before == _collision_snapshot(visual), "Reconfiguring a megashelter is idempotent")
	visual.free()
	collision.free()
	var reloaded := POIConfig.instantiate_site(site, true)
	check.call(before == _collision_snapshot(reloaded), "Unloading and reloading a megashelter retains exact physical geometry")
	reloaded.free()

static func _check_appearance_metadata(plan: Dictionary, building: Node3D, check: Callable) -> void:
	var ledges := {40:true} # Shared forecourt batch uses a 4cm terrain ledge.
	var expected_drains: Array[Vector4] = []
	for volume: AABB in plan.volumes: ledges[roundi(volume.end.y * 1000.0)] = true
	for module: Dictionary in plan.modules:
		var origin: Vector3 = module.transform.origin
		ledges[roundi((origin.y + float(module.size.y)) * 1000.0)] = true
		ledges[roundi(origin.y * 1000.0)] = true
		for piece: Dictionary in KIT.pieces(module.kind, module.size, module.variant,module.get("repair_variant",-1)):
			if piece.has("ledge"): ledges[roundi((origin.y + piece.ledge) * 1000.0)] = true
			if module.kind == "entrance": ledges[roundi((origin.y + piece.center.y - piece.size.y * 0.5) * 1000.0)] = true
		if module.kind == "drain": expected_drains.append(Vector4(origin.x, origin.y + float(module.size.y), origin.z, origin.y))
	var variants := {}
	var valid := true
	for name_value in ["Concrete", "SealedPanels", "OldSteel"]:
		var mesh: ArrayMesh = building.get_node("Visuals/" + name_value).mesh
		var arrays := mesh.surface_get_arrays(0)
		var metadata: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		valid = valid and metadata.size() == (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		for value: Vector2 in metadata:
			valid = valid and value.is_finite() and value.x >= 0.0 and value.x < 1.0 and ledges.has(roundi(value.y * 1000.0))
			variants[value.x] = true
		var material := mesh.surface_get_material(0) as ShaderMaterial
		var count: int = material.get_shader_parameter("drain_count")
		var sources: PackedVector4Array = material.get_shader_parameter("drain_sources")
		valid = valid and count >= 2 and count <= 4 and sources.size() == 4
		for index in range(count):
			valid = valid and sources[index] in expected_drains
	check.call(valid and variants.size() > 8, "Merged material batches retain independent module variants, real ledge heights and authored drain sources")

static func _site(plan: Dictionary) -> Dictionary:
	var pose := Transform3D(Basis.IDENTITY, Vector3(0, 0, -150))
	return {"index": 1, "id": "region:0,0:relay:fixture", "building": pose,
		"bounds": pose * (plan.site_bounds as AABB), "placement": "off_road", "definition_id": "modular_megashelter",
		"kind": "entrance", "title": "Abandoned Megashelter", "seed": plan.seed, "walls": [], "exterior_plan": plan}

static func _collision_snapshot(building: Node3D) -> Array:
	var result: Array = []
	for shape: CollisionShape3D in building.get_node("Collision").get_children():
		result.append([_local_pose(building, shape), shape.shape.size if shape.shape is BoxShape3D else shape.shape.points, shape.disabled, shape.get_meta("navigation_solid", false)])
	return result

static func _visual_snapshot(building: Node3D) -> Array:
	var result: Array = []
	for layer: String in ["Visuals", "Furnishings"]:
		for visual: MeshInstance3D in building.get_node(layer).find_children("*", "MeshInstance3D", true, false):
			var surfaces: Array = []
			for index in range(visual.mesh.get_surface_count()):
				var material := visual.mesh.surface_get_material(index)
				var appearance: Array = [material.get_class() if material != null else ""]
				if material is ShaderMaterial:
					appearance.append_array([material.shader.resource_path, material.get_shader_parameter("base_color"), material.get_shader_parameter("surface_kind"), material.get_shader_parameter("wear_seed")])
					appearance.append_array([material.get_shader_parameter("drain_count"), material.get_shader_parameter("drain_sources")])
				surfaces.append([visual.mesh.surface_get_arrays(index), appearance])
			result.append([str(building.get_path_to(visual)), _local_pose(building, visual), visual.mesh.get_aabb(), surfaces])
	return result

static func _local_pose(building: Node3D, child: Node3D) -> Transform3D:
	var pose := child.transform
	var parent := child.get_parent()
	while parent != building:
		if parent is Node3D: pose = parent.transform * pose
		parent = parent.get_parent()
	return pose

static func _contains_xz(a: AABB, b: AABB) -> bool:
	return a.position.x <= b.position.x + 0.01 and a.end.x >= b.end.x - 0.01 and a.position.z <= b.position.z + 0.01 and a.end.z >= b.end.z - 0.01

## Without the stair house on the roof.
static func _grounded(volumes: Array) -> Array:
	return volumes.filter(func(volume: AABB) -> bool: return volume.position.y < 0.01)

static func _connected_ground_footprint(volumes: Array) -> bool:
	if volumes.is_empty(): return false
	var reached: Array[int] = [0]
	var cursor := 0
	while cursor < reached.size():
		var current: AABB = volumes[reached[cursor]]
		cursor += 1
		for index in range(volumes.size()):
			if index in reached: continue
			var other: AABB = volumes[index]
			var overlap_x := minf(current.end.x, other.end.x) - maxf(current.position.x, other.position.x)
			var overlap_z := minf(current.end.z, other.end.z) - maxf(current.position.z, other.position.z)
			var touch_x := absf(current.end.x - other.position.x) < 0.01 or absf(other.end.x - current.position.x) < 0.01
			var touch_z := absf(current.end.z - other.position.z) < 0.01 or absf(other.end.z - current.position.z) < 0.01
			if (touch_x and overlap_z > 0.01) or (touch_z and overlap_x > 0.01): reached.append(index)
	return reached.size() == volumes.size()

static func _add_floor(chunk: ChunkGenerator, band: int) -> void:
	var body := StaticBody3D.new()
	body.name = "FixtureGround"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120, 1, 150)
	shape.shape = box
	shape.position = Vector3(0, -0.5, -band * 150 - 75)
	body.add_child(shape)
	chunk.add_child(body)
