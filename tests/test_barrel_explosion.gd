extends SceneTree
## Production Player/panels/RV: blast geometry, shields, hurt gate and cuts.
const PLAYER := preload("res://player/player.tscn")
const PANEL := preload("res://equipment/rv_side_panel.tscn")
const RV := preload("res://rv/new_rv.tscn")
const MonsterSounds := preload("res://tests/support/monster_sound_probe.gd")
const BarrelAudio := preload("res://enemies/barrel_man_audio.gd")
var failures: Array[String] = []
var arena: Node3D
var actor: CharacterBody3D

func _init() -> void: run.call_deferred()

func check(ok: bool, detail: String) -> void:
	if not ok: failures.append(detail); push_error("FAIL: " + detail)

func steps(count: int = 2) -> void:
	for frame in count:
		await physics_frame
		await process_frame

func fresh(position: Vector3 = Vector3.ZERO, body: Dictionary = {}) -> void:
	actor.ragdoll_control.stop()
	actor.is_player_dead = false
	actor.damage_cooldown = 0.0
	var state := {"items": [], "slot": 0, "health": 100.0, "stamina": actor.MAX_STAMINA, "stamina_exhausted": false, "crouching": false, "body": PlayerBodyState.new().capture(), "transform": Transform3D(Basis.IDENTITY, position)}
	if not body.is_empty(): state["body"] = body
	state["survival"] = PlayerSurvival.new().capture()
	actor.restore_checkpoint_state(state)
	actor.set_physics_process(false)

func present_limbs() -> int:
	var count := 0
	for limb: StringName in [&"left_arm", &"right_arm", &"left_leg", &"right_leg"]:
		if actor.body_state.has_part(limb): count += 1
	return count

func blast(origin: Vector3, contacted: Node3D = null, tuning: BarrelManSettings = null) -> Node3D:
	var source := Node3D.new()
	arena.add_child(source)
	source.global_position = origin
	BarrelExplosion.explode(source, origin, contacted, tuning)
	return source

func clear_effects() -> void:
	for group in ["player_detached_parts", "barrel_explosion_effects"]:
		for effect: Node in get_nodes_in_group(group): effect.queue_free()
	await steps()

func geometry() -> void:
	var box := BoxShape3D.new()
	box.size = Vector3(4, 2, 8)
	var pose := Transform3D(Basis(Vector3.UP, PI * 0.3).scaled(Vector3(2, 1, 0.5)), Vector3(9, 3, -5))
	var point := pose * Vector3(3, 0, 0)
	var near: Vector3 = BarrelExplosion.closest_shape_point(box, pose, point).point
	check(near.is_equal_approx(pose * Vector3(2, 0, 0)), "Rotated/scaled box uses true shape surface")
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3; capsule.height = 1.8
	check(BarrelExplosion.closest_shape_point(capsule, Transform3D.IDENTITY, Vector3(2, 0.9, 0)).point.distance_to(Vector3(2, 0.9, 0)) > 1.7, "Capsule projects to rounded cap rather than AABB corner")
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.4; cylinder.height = 1.0
	check(BarrelExplosion.closest_shape_point(cylinder, Transform3D.IDENTITY, Vector3(1, 0, 0)).point.is_equal_approx(Vector3(0.4, 0, 0)), "Cylinder projects to radial surface")
	var away := Transform3D(Basis(Vector3.UP, 0.4), Vector3(8, 2, 80))
	for shape: Shape3D in [capsule, cylinder]:
		var reach: float = shape.height * 0.5 + shape.radius
		check(BarrelExplosion._surface_samples(shape, away, Vector3.ZERO, away.origin).all(func(at: Vector3) -> bool: return at.distance_to(away.origin) <= reach), "Every sample stays on a body far from the world's origin")
	check(is_equal_approx(BarrelExplosion.falloff(1.5, 1.5, 4, 70), 70), "Player full damage includes 1.5 m boundary")
	check(is_equal_approx(BarrelExplosion.falloff(2.75, 1.5, 4, 70), 35), "Player outer damage decreases linearly")
	check(BarrelExplosion.falloff(4, 1.5, 4, 70) == 0, "Outer radius is excluded")

func damage_gate_and_cuts() -> void:
	fresh()
	actor.velocity = Vector3(3, 0, -2)
	var impulse := Vector3(4, 3, 0)
	check(actor.apply_explosion_hit(70, 2, impulse), "Intact player accepts one blast")
	check(actor.current_player_health == 30 and present_limbs() == 2 and actor.body_state.has_part(&"head"), "One hit removes two different surviving limbs without head")
	var injury = actor.injury_effects
	check(is_equal_approx(injury._black_end - injury._black_start, injury.MAX_BLACKOUT_SECONDS), "A severe blast uses the bounded full blackout")
	check(not actor.apply_explosion_hit(70, 2, impulse), "Hurt cooldown rejects health and cuts together")
	check(actor.current_player_health == 30 and present_limbs() == 2, "Cooldown cannot cut additional limbs")
	for effect: Node in get_nodes_in_group("player_detached_parts"):
		check(effect.launch_velocity.is_equal_approx(Vector3(7, 3, -2)), "Detached limbs inherit pre-cut motion and blast impulse")
	await clear_effects()
	fresh()
	check(not actor.apply_explosion_hit(0, 2) and not actor.apply_explosion_hit(NAN, 2), "Nonpositive/nonfinite damage never cuts")
	actor.sever_part(&"left_arm")
	actor.sever_part(&"right_arm")
	actor.sever_part(&"left_leg")
	actor.damage_cooldown = 0
	check(actor.apply_explosion_hit(10, 2) and present_limbs() == 0, "Two requested cuts use only the single remaining limb")
	check(injury._black_end > 0.0, "Actual limb loss raises otherwise light damage to blackout strength")
	check(actor.body_state.has_part(&"head") and actor.current_player_health == 90, "No eligible limbs never promotes to head loss or extra HP damage")
	actor.damage_cooldown = 0
	check(actor.apply_explosion_hit(10, 2) and actor.current_player_health == 80, "Limbless player still takes ordinary blast damage")
	await clear_effects()
	fresh()
	actor.current_player_health = 20
	var cuts_before_death: Array[bool] = []
	var observe := func() -> void: cuts_before_death.append(not actor.is_player_dead)
	actor.body_state_changed.connect(observe)
	check(actor.apply_explosion_hit(70, 2, impulse), "Fatal blast is accepted")
	actor.body_state_changed.disconnect(observe)
	check(actor.is_player_dead and actor.current_player_health == 0 and present_limbs() == 2, "Fatal health commits after both sever operations")
	check(not injury.is_processing(), "Death owns the view immediately after a lethal blast")
	check(cuts_before_death == [true, true], "Both body changes happen while the player is still alive")
	check(not actor.apply_explosion_hit(70, 2) and present_limbs() == 2, "Dead player rejects subsequent blast/cuts")
	await clear_effects()
	fresh()

func blast_distances_and_worlds() -> void:
	await steps()
	var shape: CapsuleShape3D = actor.body_collision_shape.shape
	var center: Vector3 = actor.body_collision_shape.global_position
	var distance := 0.8
	var source := blast(center + Vector3.RIGHT * (shape.radius + distance))
	check(actor.current_player_health == 30 and present_limbs() == 2, "0.8 m surface boundary cuts two limbs")
	var effects_before := get_nodes_in_group("barrel_explosion_effects").size()
	actor.damage_cooldown = 0
	BarrelExplosion.explode(source, source.global_position)
	check(actor.current_player_health == 30 and present_limbs() == 2 and get_nodes_in_group("barrel_explosion_effects").size() == effects_before, "Duplicate explosion damages and emits once even after hurt gate expires")
	source.queue_free()
	await clear_effects()
	fresh()
	await steps()
	shape = actor.body_collision_shape.shape
	center = actor.body_collision_shape.global_position
	blast(center + Vector3.RIGHT * (shape.radius + 1.5)).queue_free()
	check(actor.current_player_health == 30 and present_limbs() == 3, "1.5 m surface boundary cuts one limb")
	await clear_effects()
	fresh()
	await steps()
	shape = actor.body_collision_shape.shape
	center = actor.body_collision_shape.global_position
	blast(center + Vector3.RIGHT * (shape.radius + 2.75)).queue_free()
	check(is_equal_approx(actor.current_player_health, 65) and present_limbs() == 4, "Farther visible body has linear damage and keeps limbs (HP %s, limbs %s)" % [actor.current_player_health, present_limbs()])
	await clear_effects()
	fresh()
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var indoor := Node3D.new()
	viewport.add_child(indoor)
	var other: CharacterBody3D = PLAYER.instantiate()
	indoor.add_child(other)
	other.set_physics_process(false)
	await steps()
	blast(actor.body_collision_shape.global_position).queue_free()
	check(other.current_player_health == 100 and other.body_state.has_part(&"left_leg"), "Independent World3D player ignores colocated outdoor explosion")
	viewport.queue_free()
	await clear_effects()
	fresh(Vector3(50, 0, 0))

func shields_and_deduplication() -> void:
	var panel: RVStructurePanel = PANEL.instantiate()
	panel.position = Vector3(0, 1, 0)
	arena.add_child(panel)
	var duplicate_shape := CollisionShape3D.new()
	duplicate_shape.shape = panel.get_node("Collision").shape
	panel.add_child(duplicate_shape)
	var damage_calls: Array[int] = []
	panel.damaged.connect(func() -> void: damage_calls.append(1))
	var cargo: Item = load("res://equipment/scrapper.tscn").instantiate()
	arena.add_child(cargo)
	cargo.confirm_placement(Transform3D(Basis.IDENTITY, Vector3(1, 0.6, -0.3)), arena, panel)
	var cargo_health: float = cargo.current_health
	fresh(Vector3(0, 0, 1.0))
	await steps()
	blast(Vector3(0, 1, -1)).queue_free()
	check(panel.is_destroyed and damage_calls.size() == 1, "Two colliders belonging to one production panel pay shell damage once")
	check(actor.current_player_health == 100 and present_limbs() == 4, "Complete panel shields player even when the same blast destroys it")
	await steps()
	check(not cargo.is_fixed and cargo.support_lost and cargo.current_health == cargo_health, "Immune Item drops through its existing support-loss contract after shell destruction")
	blast(Vector3(0, 1, -1)).queue_free()
	check(actor.current_player_health < 100, "Existing broken panel no longer shields next blast")
	panel.queue_free()
	cargo.queue_free()
	await clear_effects()
	# Closest torso ray is blocked, but the actual upper capsule is exposed.
	fresh(Vector3(0, 0, 1))
	var low_wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var short_box := BoxShape3D.new()
	short_box.size = Vector3(4, 1.2, 0.2)
	collision.shape = short_box
	low_wall.add_child(collision)
	low_wall.position = Vector3(0, 0.6, 0)
	arena.add_child(low_wall)
	await steps()
	blast(Vector3(0, 1, -1)).queue_free()
	check(actor.current_player_health < 100, "An exposed upper capsule takes blast damage even when its nearest point is behind a shield")
	low_wall.queue_free()
	await clear_effects()
	fresh(Vector3(50, 0, 0))

func shared_vehicle_surfaces() -> void:
	var rv := Node3D.new()
	rv.position = Vector3(100, 0, 0)
	arena.add_child(rv)
	var left := load("res://enemies/barrel_man.tscn").instantiate() as BarrelMan
	var right := load("res://enemies/barrel_man.tscn").instantiate() as BarrelMan
	for barrel in [left, right]:
		arena.add_child(barrel)
		barrel.set_physics_process(false)
	left.position = rv.position + Vector3.LEFT * 8.0
	right.position = rv.position + Vector3.RIGHT * 8.0
	var shape := BoxShape3D.new()
	shape.size = Vector3(2, 2, 2)
	var hull := CollisionShape3D.new()
	hull.shape = shape
	rv.add_child(hull)
	check(left._vehicle_surface(rv).is_equal_approx(rv.position + Vector3(-1, 0.5, 0)), "A barrel on the left sees the left hull surface")
	check(right._vehicle_surface(rv).is_equal_approx(rv.position + Vector3(1, 0.5, 0)), "A barrel on the right uses its own nearest surface from the shared hull")
	var panel := CollisionShape3D.new()
	panel.shape = shape
	panel.position.x = 4.0
	rv.add_child(panel)
	check(right._vehicle_surface(rv).is_equal_approx(rv.position + Vector3(5, 0.5, 0)), "A newly added panel is immediately included")
	panel.position.x = 5.0
	check(right._vehicle_surface(rv).is_equal_approx(rv.position + Vector3(6, 0.5, 0)), "A cached panel tracks its live transform")
	panel.disabled = true
	check(right._vehicle_surface(rv).is_equal_approx(rv.position + Vector3(1, 0.5, 0)), "A disabled panel is excluded from the cached hull")
	left.free()
	right.free()
	rv.free()

func production_rv_and_item() -> void:
	var shell: Node3D = RV.instantiate()
	shell.position = Vector3(0, 2, 0)
	arena.add_child(shell)
	var rv: Chassis = shell.get_node("Chassis")
	rv.freeze = true
	await steps(3)
	var engine_before: float = rv.get_engine().health
	# Capture vehicle motion once before either cut can revoke driving.
	fresh()
	var seat: Node3D = rv.get_node("DriverSeat")
	seat.interact_hold(actor)
	check(actor.seated_in == seat, "Production seat accepts intact player for momentum test")
	rv.linear_velocity = Vector3(3, 0, -2)
	rv.angular_velocity = Vector3(0, 0.2, 0)
	var inherited := ClimbMath.point_velocity(rv, actor.global_position)
	var seated_impulse := Vector3(4, 3, 0)
	actor.apply_explosion_hit(70, 2, seated_impulse)
	actor.set_physics_process(false)
	for effect: Node in get_nodes_in_group("player_detached_parts"):
		check(effect.launch_velocity.is_equal_approx(inherited + seated_impulse), "Both seated cuts retain velocity captured before forced exit")
	rv.linear_velocity = Vector3.ZERO
	rv.angular_velocity = Vector3.ZERO
	await clear_effects()
	fresh(Vector3(50, 0, 0))
	var wall := StaticBody3D.new()
	var wall_collision := CollisionShape3D.new()
	var wall_shape := BoxShape3D.new()
	wall_shape.size = Vector3(16, 16, 0.3)
	wall_collision.shape = wall_shape
	wall.add_child(wall_collision)
	wall.position = rv.to_global(Vector3(0, 1.4, 7.0))
	arena.add_child(wall)
	await steps()
	blast(rv.to_global(Vector3(0, 1.4, 8.0))).queue_free()
	check(rv.get_engine().health == engine_before, "An uncontacted RV behind a complete external shield receives no engine transfer")
	wall.queue_free()
	await steps()
	var rear := rv.to_global(Vector3(0, 1.4, 6.0))
	var source := blast(rear, rv)
	check(is_equal_approx(rv.get_engine().health, engine_before - 60), "Rear contact beyond chassis center radius damages engine exactly once")
	actor.damage_cooldown = 0
	BarrelExplosion.explode(source, rear, rv)
	check(is_equal_approx(rv.get_engine().health, engine_before - 60), "Repeat callback cannot charge engine again")
	source.queue_free()
	var item: Item = load("res://equipment/scrapper.tscn").instantiate()
	item.position = Vector3(15, 1, 0)
	arena.add_child(item)
	item.freeze = true
	await steps()
	var health: float = item.current_health
	item.confirm_placement(Transform3D(Basis.IDENTITY, rv.to_global(Vector3(15, 1, 0))), rv, rv)
	var engine_at_item: float = rv.get_engine().health
	blast(item.global_position, item).queue_free()
	check(item.current_health == health and not item.is_destroyed, "Production Item is immune at the center of the explosion")
	check(rv.get_engine().health == engine_at_item, "An Item-only blast never transfers damage to a distant RV ancestor")
	var item_child := StaticBody3D.new()
	item.add_child(item_child)
	blast(item.global_position, item_child).queue_free()
	check(rv.get_engine().health == engine_at_item, "An Item child collider cannot bypass Item immunity through contact ancestry")
	var monster: Monster = load("res://enemies/raker.tscn").instantiate()
	monster.position = Vector3(20, 0, 0)
	arena.add_child(monster)
	monster.set_physics_process(false)
	var monster_health: float = monster.current_health
	blast(monster.global_position + Vector3.UP * 0.8).queue_free()
	check(monster.current_health == monster_health and not monster.is_dead, "Other monsters never receive blast damage or start a chain")
	monster.is_dead = true
	BarrelExplosion.explode(monster, monster.global_position + Vector3.UP * 0.8)
	check(monster.has_meta("barrel_blast_resolved"), "Resolver accepts a source latched dead earlier in the same physics frame")
	monster.queue_free()
	item.queue_free()
	shell.queue_free()
	await clear_effects()

## The service hatch hides the near part of the front wall from the blast.
func front_impact_breaks_one_panel() -> void:
	var shell: Node3D = RV.instantiate()
	shell.position = Vector3(0, 2, 0)
	arena.add_child(shell)
	var rv: Chassis = shell.get_node("Chassis")
	rv.freeze = true
	await steps(3)
	var hatch: CollisionShape3D = rv.engine_bay.get_node("Hatch/Collision")
	var forward := -rv.global_basis.z
	# The top of a barrel on the road meets the hatch at its lower edge. A moving
	# RV registers the contact a little before the surfaces touch.
	var bounds: AABB = hatch.global_transform * hatch.shape.get_debug_mesh().get_aabb()
	var low := Vector3(hatch.global_position.x, bounds.position.y, hatch.global_position.z)
	var surface: Vector3 = BarrelExplosion.closest_shape_point(hatch.shape, hatch.global_transform, low + forward * 5.0).point
	var origin := surface + forward * (BarrelMan.BARREL_RADIUS + 0.1) - rv.global_basis.y * BarrelMan.DISGUISED_HEIGHT * 0.5
	var panels: Array = rv.find_children("*", "RigidBody3D", true, false).filter(func(node: Node) -> bool: return node is RVStructurePanel)
	var broken := func() -> Array: return panels.filter(func(panel: RVStructurePanel) -> bool: return panel.is_destroyed).map(func(panel: RVStructurePanel) -> String: return panel.structure_kind + "@" + panel.name)
	blast(origin).queue_free()
	check(broken.call().is_empty(), "The hatch shields the front wall from a blast that never touched the RV: %s" % [broken.call()])
	for panel: RVStructurePanel in panels: panel.set_health(panel.max_health)
	blast(origin, rv).queue_free()
	check(broken.call().size() == 1 and rv.to_local(panels.filter(func(panel: RVStructurePanel) -> bool: return panel.is_destroyed)[0].global_position).z < 0.0,
		"Ramming a barrel breaks exactly one front panel: %s" % [broken.call()])
	shell.queue_free()
	await clear_effects()

func propane_cargo() -> void:
	var scene := load(OilBarrel.PROPANE_TANK_SCENE) as PackedScene
	var tank := scene.instantiate() as OilBarrel
	var oil := (load(OilBarrel.OIL_BARREL_SCENE) as PackedScene).instantiate() as OilBarrel
	var barrel_blast := BarrelManSettings.new()
	var tuned := tank.blast_settings
	check(tank.vehicle_explosion_speed == oil.vehicle_explosion_speed and tank.fall_explosion_height == oil.fall_explosion_height,
		"Propane uses the same impact and fall thresholds as the oil barrel")
	check(is_equal_approx(tuned.blast_radius / barrel_blast.blast_radius, .6)
		and is_equal_approx(tuned.player_damage / barrel_blast.player_damage, .6)
		and is_equal_approx(tuned.shell_damage / barrel_blast.shell_damage, .6)
		and is_equal_approx(tuned.engine_damage / barrel_blast.engine_damage, .6), "Propane scales blast radius and damage together")
	oil.free()
	var shell := RV.instantiate() as Node3D
	shell.position = Vector3(60, 5, 0)
	arena.add_child(shell)
	var rv := shell.get_node("Chassis") as Chassis
	rv.freeze = true
	fresh(Vector3(100, 0, 0))
	arena.add_child(tank)
	var pose := Transform3D(Basis.IDENTITY, rv.to_global(Vector3(4, 1, 0)))
	tank.confirm_placement(pose, rv, rv)
	rv.linear_velocity = Vector3.RIGHT * tank.vehicle_explosion_speed * 2.0
	check(tank.is_fixed and not tank.receive_vehicle_body_contact(rv, Vector3.RIGHT, tank.global_position)
		and not tank._explosion_queued, "An RV cannot trigger its own mounted propane tank")
	tank.free()
	shell.free()
	var floor := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(8, .5, 8)
	collision.shape = shape
	floor.add_child(collision)
	floor.position.y = -.25
	arena.add_child(floor)
	await steps()
	for should_ignite: bool in [false, true]:
		var falling := scene.instantiate() as OilBarrel
		var margin := Vector3.UP * (.7 if should_ignite else -.7)
		falling.position = Vector3.UP * (falling.fall_explosion_height - falling.get_placement_bounds().position.y) + margin
		arena.add_child(falling)
		await steps(Engine.physics_ticks_per_second * 2)
		check(is_instance_valid(falling) != should_ignite, "Propane ignites only after a qualifying drop onto a real surface")
		if is_instance_valid(falling): falling.free()
	var effects := get_nodes_in_group("barrel_explosion_effects")
	check(effects.size() == 1, "Qualifying propane drop creates one effect")
	if effects.size() == 1:
		var effect: Node3D = effects[0]
		var expected := tuned.blast_radius / barrel_blast.blast_radius
		check(is_equal_approx(effect.blast_scale, expected) and effect.fragment_color.a > 0,
			"Propane uses a smaller effect with tank-colored fragments")
	floor.free()
	await clear_effects()

func checkpoint_fall_transfer() -> void:
	var floor := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(8, 0.5, 8)
	collision.shape = shape
	floor.add_child(collision)
	floor.position = Vector3(40, -0.25, 0)
	arena.add_child(floor)
	var staging := SubViewport.new()
	staging.own_world_3d = true
	root.add_child(staging)
	PhysicsServer3D.space_set_active(staging.find_world_3d().space, false)
	var container := Node3D.new()
	staging.add_child(container)
	for path in [OilBarrel.OIL_BARREL_SCENE, OilBarrel.PROPANE_TANK_SCENE, OilBarrel.STRIKE_DUD_SCENE]:
		var original := load(path).instantiate() as OilBarrel
		original.position = Vector3(40, original.fall_explosion_height - original.get_placement_bounds().position.y + 0.7, 0)
		arena.add_child(original)
		for sample in Engine.physics_ticks_per_second:
			if original.global_position.y <= original.fall_explosion_height * 0.5: break
			await steps()
		var saved := WorldActorSnapshot.capture(original)
		check(saved.state.get("service", {}).has("fall_height"), "Falling explosive records accrued distance before landing")
		original.free()
		var restored := WorldActorSnapshot.restore(saved, container)
		WorldEntities.transfer(restored, arena)
		await steps(Engine.physics_ticks_per_second * 2)
		check(not is_instance_valid(restored), "A restored fall still ignites on real floor contact: " + path)
		if is_instance_valid(restored): restored.free()
		await clear_effects()
	staging.free()
	floor.free()

func dud_vehicle_contacts() -> void:
	var baseline := load(OilBarrel.OIL_BARREL_SCENE).instantiate() as OilBarrel
	var blast_settings := BarrelManSettings.new() if baseline.blast_settings == null else baseline.blast_settings
	fresh(Vector3(150, 0, 0))
	for planted: bool in [true, false]:
		for fast: bool in [false, true]:
			var shell := RV.instantiate() as Node3D
			shell.position = Vector3(100, 0.6, 0)
			arena.add_child(shell)
			var rv := shell.get_node("Chassis") as Chassis
			rv.freeze = true
			rv.gravity_scale = 0.0
			rv.set_physics_process(false)
			await steps()
			var hatch: CollisionShape3D = rv.engine_bay.get_node("Hatch/Collision")
			var at := hatch.global_position + Vector3.FORWARD * 1.05
			var dud_round: StrikeImpact
			var dud: OilBarrel
			if planted:
				dud_round = StrikeImpact.new()
				arena.add_child(dud_round)
				dud_round.setup(42, Vector2(at.x, at.z), true, true, func(_x, _z): return [at.y - 0.6, Vector3.UP])
				dud_round.finish()
				dud = dud_round.get_node("PlantedDud")
			else:
				dud = load(OilBarrel.STRIKE_DUD_SCENE).instantiate()
				dud.position = at
				dud.gravity_scale = 0.0
				arena.add_child(dud)
			check(dud.vehicle_explosion_speed == baseline.vehicle_explosion_speed and dud.fall_explosion_height == baseline.fall_explosion_height
				and dud.blast_settings == baseline.blast_settings, "Both dud forms use Oil Barrel blast settings and thresholds")
			await steps()
			var engine_before := rv.get_engine().health
			var contact: Array[bool] = []
			rv.body_entered.connect(func(body: Node) -> void:
				if is_instance_valid(dud) and body == dud: contact.append(true))
			rv.freeze = false
			rv.linear_velocity = Vector3.FORWARD * baseline.vehicle_explosion_speed * (1.6 if fast else 0.4)
			await steps(Engine.physics_ticks_per_second)
			if fast:
				check(not is_instance_valid(dud) and is_equal_approx(rv.get_engine().health, engine_before - blast_settings.engine_damage),
					"Fast RV contact detonates the %s dud and applies Oil Barrel engine damage" % ("planted" if planted else "loose"))
				if planted:
					check(dud_round.crater.visible and not dud_round._round.visible, "Ramming a dud clears the rocket and leaves its crater")
			else:
				# A moving hatch can make first contact through its own body.
				var pushed := is_instance_valid(dud) and dud.global_position.distance_to(at) > 0.05 and not planted
				check((not contact.is_empty() or pushed) and is_instance_valid(dud) and rv.get_engine().health == engine_before,
					"Slow RV contact leaves the %s dud and the engine intact" % ("planted" if planted else "loose"))
			if is_instance_valid(dud): dud.queue_free()
			if planted: dud_round.queue_free()
			shell.queue_free()
			await clear_effects()
	var shell := RV.instantiate() as Node3D
	shell.position = Vector3(100, 0.6, 0)
	arena.add_child(shell)
	var rv := shell.get_node("Chassis") as Chassis
	rv.freeze = true
	var mounted := load(OilBarrel.STRIKE_DUD_SCENE).instantiate() as OilBarrel
	arena.add_child(mounted)
	var installation := Transform3D(Basis.IDENTITY, rv.to_global(Vector3(3, 1, 0)))
	mounted.confirm_placement(installation, rv, rv)
	await steps()
	rv.linear_velocity = Vector3.RIGHT * baseline.vehicle_explosion_speed * 1.6
	check(mounted.is_fixed and not mounted.receive_vehicle_body_contact(rv, Vector3.RIGHT, mounted.global_position)
		and not mounted._explosion_queued, "Normal placement and contact with a dud's own RV leave it intact")
	shell.queue_free()
	await clear_effects()
	baseline.free()

func cosmetic_lifecycle() -> void:
	# A translated entity container must be placed before the effect's ready-time
	# floor ray; otherwise the visual may sample ground at the domain origin.
	var domain := Node3D.new()
	domain.position = Vector3(80, 4, -30)
	domain.set_meta("entity_domain", true)
	arena.add_child(domain)
	var container := WorldEntities.get_container(domain)
	container.position = Vector3(-6, 2, 7)
	var floor_body := StaticBody3D.new()
	var floor_collision := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(8, .2, 8)
	floor_collision.shape = floor_shape
	floor_body.add_child(floor_collision)
	floor_body.position = Vector3(2, -.1, -3)
	domain.add_child(floor_body)
	# A separate entity domain can share World3D; its floor is not this blast's
	# support even when the ray sees it first.
	var foreign_domain := Node3D.new()
	foreign_domain.set_meta("entity_domain", true)
	domain.add_child(foreign_domain)
	var foreign_floor := StaticBody3D.new()
	var foreign_collision := CollisionShape3D.new()
	foreign_collision.shape = floor_shape
	foreign_floor.add_child(foreign_collision)
	foreign_floor.position = Vector3(2, .65, -3)
	foreign_domain.add_child(foreign_floor)
	await steps()
	var origin := domain.to_global(Vector3(2, 1.3, -3))
	var source := Node3D.new()
	source.position = domain.to_local(origin)
	domain.add_child(source)
	BarrelExplosion.explode(source, origin)
	check(container.get_child_count() == 1, "A blast creates one effect in its translated entity domain")
	if container.get_child_count() != 1:
		domain.queue_free()
		await steps()
		return
	var first = container.get_child(0)
	first.set_process(false)
	first.set_physics_process(false)
	check(first.global_position.is_equal_approx(origin), "Effect retains the blast's world origin under a translated WorldEntities")
	check(first.ground_anchor != null, "Ready-time surface dust finds the floor below the actual blast origin")
	if first.ground_anchor != null:
		check(first.ground_anchor.global_position.is_equal_approx(domain.to_global(Vector3(2, .045, -3))), "Surface dust skips unrelated entity-domain bodies and lies above its own floor")
	check(first.find_children("*", "CollisionObject3D", true, false).is_empty(), "Explosion visuals have no collision bodies or trigger Areas")
	check(first.find_children("*", "Item", true, false).is_empty(), "Metal fragments have no pickup or Item identity")
	check(WorldActorSnapshot.capture(first).is_empty(), "Cosmetic blast has no actor save record")
	check(first.fragments.size() == 8, "Blast instantiates the lid and seven bent barrel fragments")
	var fragment_mesh: MeshInstance3D
	if not first.fragments.is_empty():
		var fragment: Dictionary = first.fragments[0]
		fragment_mesh = fragment.mesh
		check(WorldActorSnapshot.capture(fragment_mesh).is_empty(), "Cosmetic barrel fragment has no actor save record")
		fragment_mesh.global_position = origin + Vector3.UP * .4
		fragment.velocity = Vector3.DOWN * 6.0
		for tick in 240: first._physics_process(1.0 / 60.0)
		check(fragment.bounces > 0 and fragment.settled, "Cosmetic fragment swept rays bounce and settle within four simulated seconds")
		check(fragment_mesh.global_position.y >= domain.global_position.y and fragment_mesh.global_position.y <= domain.global_position.y + .3, "Settled fragment stays above the translated support surface")
		check(first.landing_sound_count <= first.MAX_LANDINGS, "Cosmetic metal landings play a bounded number of hits")
	first._process(.75)
	var first_age: float = first.age
	var fire_age: float = first.fire_material.get_shader_parameter("age")
	var smoke_age: float = first.smoke_material.get_shader_parameter("age")
	var second_source := Node3D.new()
	second_source.position = domain.to_local(origin + Vector3.RIGHT)
	domain.add_child(second_source)
	BarrelExplosion.explode(second_source, second_source.global_position)
	check(container.get_child_count() == 2, "A second source creates an independent overlapping effect")
	if container.get_child_count() == 2:
		var second = container.get_child(1)
		second.set_process(false)
		second.set_physics_process(false)
		check(first.fire_material != second.fire_material and first.smoke_material != second.smoke_material, "Overlapping bursts keep separate animated fire and smoke materials")
		second._process(.2)
		check(is_equal_approx(first.age, first_age) and is_equal_approx(first.fire_material.get_shader_parameter("age"), fire_age) and is_equal_approx(first.smoke_material.get_shader_parameter("age"), smoke_age), "Starting and advancing another burst does not reset the first burst's age or materials")
	first._process(first.DURATION - first.age - .01)
	check(not first.is_queued_for_deletion(), "Effect remains alive until its cosmetic duration finishes")
	first._process(.02)
	check(first.is_queued_for_deletion(), "Completed effect queues its particles, light and sound for cleanup")
	await steps()
	check(not is_instance_valid(first), "Completed effect is released without wall-clock waiting")
	if fragment_mesh != null: check(not is_instance_valid(fragment_mesh), "Cosmetic fragment meshes are released with the completed effect")
	domain.queue_free()
	await steps()

func saved_monster_state() -> void:
	var monster: BarrelMan = load("res://enemies/barrel_man.tscn").instantiate()
	arena.add_child(monster)
	monster.set_physics_process(false)
	var saved := WorldActorSnapshot.capture(monster)
	check(WorldActorSnapshot.validation_error(saved, "monster").is_empty() and saved.barrel.proximity_fuse_remaining == -1.0, "Current monster snapshot explicitly saves an unarmed fuse")
	var incomplete := saved.duplicate(true)
	incomplete.erase("barrel")
	check(WorldActorSnapshot.validation_error(incomplete, "monster") == "monster.barrel", "Monster snapshot requires its behavior state")
	incomplete = saved.duplicate(true)
	incomplete.barrel.erase("proximity_fuse_remaining")
	check(WorldActorSnapshot.validation_error(incomplete, "monster") == "monster.barrel", "Monster snapshot requires explicit fuse state")
	monster.proximity_fuse_remaining = 0.35
	saved = WorldActorSnapshot.capture(monster)
	var restored := WorldActorSnapshot.restore(saved, arena) as BarrelMan
	restored.set_physics_process(false)
	check(restored.capture_barrel_state() == saved.barrel, "Armed fuse and behavior state survive actor restoration unchanged")
	monster.free()
	restored.free()

func barrel_man_sounds() -> void:
	var sfx := root.get_node("Sfx")
	MonsterSounds.stop_all(sfx)
	var monster: BarrelMan = load("res://enemies/barrel_man.tscn").instantiate()
	arena.add_child(monster)
	monster.global_position = Vector3(30, 0, 0)
	monster.set_physics_process(false)
	var audio: Node = monster.get_node("Audio")
	# Earlier blast cases leave the player camera far outside the wake's range.
	var listener := Camera3D.new()
	arena.add_child(listener)
	listener.global_position = monster.global_position + Vector3.UP
	listener.make_current()
	await steps(3)
	check(MonsterSounds.playing(sfx, BarrelAudio.WAKE) == 0 and not audio.fuse.playing, "A disguised barrel man makes no sound")
	monster._set_phase(BarrelMan.Phase.RISING)
	await steps(2)
	check(MonsterSounds.playing(sfx, BarrelAudio.WAKE) == 1, "Waking from the disguise clangs once")
	monster._set_phase(BarrelMan.Phase.RETRACTING)
	await steps()
	monster._set_phase(BarrelMan.Phase.RISING)
	await steps()
	check(MonsterSounds.playing(sfx, BarrelAudio.WAKE) == 1, "Rising again from a retract does not clang again")
	var duration := monster.settings.proximity_fuse_duration
	monster.proximity_fuse_remaining = duration
	await steps()
	var armed_pitch: float = audio.fuse.pitch_scale
	monster.proximity_fuse_remaining = duration * 0.25
	await steps()
	check(audio.fuse.playing and audio.fuse.pitch_scale > armed_pitch, "The armed fuse hisses, rising in pitch as it runs down")
	monster.is_dead = true
	await steps()
	check(not audio.fuse.playing, "A spent barrel man stops hissing")
	monster.free()
	MonsterSounds.stop_all(sfx)
	var restored: BarrelMan = load("res://enemies/barrel_man.tscn").instantiate()
	arena.add_child(restored)
	restored.set_physics_process(false)
	restored.phase = BarrelMan.Phase.RISING
	await steps(2)
	check(MonsterSounds.playing(sfx, BarrelAudio.WAKE) == 0, "A barrel man restored mid-rise does not replay the wake")
	restored.free()
	listener.free()
	MonsterSounds.stop_all(sfx)

func _solid(parent: Node, at: Vector3, shape: Shape3D) -> void:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.position = at
	parent.add_child(body)

func _box_shape(size: Vector3) -> BoxShape3D:
	var box := BoxShape3D.new()
	box.size = size
	return box

## A room with one wall across the middle, open at its +X end.
func _pursuit_room(player_at: Vector3) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	_solid(viewport, Vector3(0, -0.5, 0), _box_shape(Vector3(60, 1, 60)))
	var player := CharacterBody3D.new()
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	collision.shape = capsule
	collision.position.y = 0.9
	player.add_child(collision)
	player.position = player_at
	player.add_to_group(Groups.PLAYER)
	viewport.add_child(player)
	var monster: BarrelMan = load("res://enemies/barrel_man.tscn").instantiate()
	monster.settings = monster.settings.duplicate()
	viewport.add_child(monster)
	return {"viewport": viewport, "player": player, "monster": monster}

func _until(condition: Callable, seconds: float) -> bool:
	for tick in ceili(seconds * Engine.physics_ticks_per_second):
		if condition.call(): return true
		await physics_frame
	return condition.call()

func barrel_man_fuse_in_clutter() -> void:
	var tuning := BarrelManSettings.new()
	var room := _pursuit_room(Vector3(0, 0, -(tuning.player_trigger_radius + tuning.player_detection_range) * 0.5))
	var player: CharacterBody3D = room.player
	var monster: BarrelMan = room.monster
	# One dense mesh underfoot, like a furnished bunker room, fills any overlap
	# query that stops at a fixed number of hits.
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * 2.0
	plane.subdivide_width = 60
	plane.subdivide_depth = 60
	_solid(room.viewport, Vector3(0, 0.002, 0), plane.create_trimesh_shape())
	monster.settings.chase_speed = 0.0
	check(await _until(func() -> bool: return monster.phase == BarrelMan.Phase.CHASE, 4.0), "Barrel Man wakes for a visible player")
	await steps(5)
	check(monster.proximity_fuse_remaining < 0.0, "The countdown waits while the player is outside the trigger radius")
	player.position.z = -(tuning.vehicle_trigger_radius + tuning.player_trigger_radius) * 0.5
	check(await _until(func() -> bool: return monster.proximity_fuse_remaining >= 0.0, 0.2), "The countdown starts at the player radius among thousands of nearby triangles")
	room.viewport.queue_free()
	await steps()

func barrel_man_keeps_after_hidden_player() -> void:
	var room := _pursuit_room(Vector3(0, 0, -6))
	var player: CharacterBody3D = room.player
	var monster: BarrelMan = room.monster
	var tuning := monster.settings
	tuning.player_trigger_radius = 0.0
	check(await _until(func() -> bool: return monster.phase == BarrelMan.Phase.CHASE, 4.0), "Barrel Man starts a chase")
	# A wall drops between them, so only the pursuit memory can keep it going.
	_solid(room.viewport, Vector3(0, 2, 6), _box_shape(Vector3(40, 4, 0.3)))
	player.position = Vector3(0, 0, 20)
	check(await _until(func() -> bool: return monster.target_player == null, 1.0), "A wall hides the player")
	var hidden_at := monster.global_position
	await _until(func() -> bool: return monster.lost_interest_elapsed > tuning.unseen_tracking_time * 0.8, 2.0)
	check(monster.phase == BarrelMan.Phase.CHASE and monster.global_position.z > hidden_at.z + 1.0, "It keeps following a player who just broke sight")
	await _until(func() -> bool: return monster.lost_interest_elapsed > tuning.unseen_tracking_time + 0.1, 2.0)
	var trail := monster._trail_point
	player.position = Vector3(20, 0, 20)
	await steps(10)
	check(trail.is_finite() and monster._trail_point.is_equal_approx(trail), "After that it no longer knows where the hidden player went")
	check(await _until(func() -> bool: return monster.phase == BarrelMan.Phase.DISGUISED, tuning.lose_interest_time + tuning.retract_duration + 1.0), "It gives up and turns back into a barrel")
	room.viewport.queue_free()
	await steps()

func run() -> void:
	seed(817303)
	arena = Node3D.new()
	root.add_child(arena)
	current_scene = arena
	actor = PLAYER.instantiate()
	arena.add_child(actor)
	actor.set_physics_process(false)
	await steps()
	saved_monster_state()
	geometry()
	shared_vehicle_surfaces()
	await damage_gate_and_cuts()
	await blast_distances_and_worlds()
	await shields_and_deduplication()
	await production_rv_and_item()
	await front_impact_breaks_one_panel()
	await propane_cargo()
	await dud_vehicle_contacts()
	await checkpoint_fall_transfer()
	await cosmetic_lifecycle()
	await barrel_man_sounds()
	await barrel_man_fuse_in_clutter()
	await barrel_man_keeps_after_hidden_player()
	arena.queue_free()
	await steps(6)
	if failures.is_empty(): print("PASS: barrel blast surface geometry, hurt gate, cuts/death order, shields, deduplication, RV rear-contact damage, World3D/Item isolation and cosmetic lifecycle")
	quit(0 if failures.is_empty() else 1)
