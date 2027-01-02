extends RefCounted
class_name RVCrashDamage

## One person aboard when the accident began, and the worst of it where they are.
class Occupant:
	var body: WeakRef
	var seated := false
	var offset := Vector3.ZERO
	var incoming := Vector3.ZERO
	var result := Vector3.ZERO
	var peak := 0.0
	var cabin_effect_started := false

var _occupants: Array[Occupant] = []
var _settle_at := -INF
var _last_contact_at := -INF
var _event := 0

func sample(vehicle: Chassis, clock: float, state: PhysicsDirectBodyState3D, before: Vector3, before_spin: Vector3, contact_loss: float) -> void:
	if _occupants.is_empty():
		if contact_loss < 0.75 or clock - _last_contact_at < VehicleImpact.SEPARATION_SECONDS:
			if contact_loss >= 0.75: _last_contact_at = clock
			return
		var centre := state.transform.origin + state.center_of_mass
		for player in vehicle.get_tree().get_nodes_in_group(Groups.PLAYER):
			if not player.has_method("apply_crash_hit") or player.is_player_dead: continue
			var aboard := Occupant.new()
			aboard.seated = is_instance_valid(player.seated_in) and ClimbMath.find_rv_ancestor(player.seated_in) == vehicle
			if not aboard.seated and player.rv_support.rv != vehicle and player.active_climb_rv != vehicle: continue
			aboard.body = weakref(player)
			var point: Vector3 = player.seated_in.global_position if aboard.seated else player.global_position
			aboard.offset = state.transform.basis.inverse() * (point - centre)
			aboard.incoming = before + before_spin.cross(point - centre)
			_occupants.append(aboard)
		if _occupants.is_empty(): return
		_settle_at = clock + VehicleImpact.EPISODE_SECONDS
		_event += 1 # One number for everyone: each player remembers which accident last hit them.
	if contact_loss >= 0.75:
		_last_contact_at = clock
		for aboard in _occupants:
			var change := aboard.incoming - (state.linear_velocity + state.angular_velocity.cross(state.transform.basis * aboard.offset))
			if change.length() <= aboard.peak: continue
			aboard.peak = change.length()
			aboard.result = change
			if aboard.seated and not aboard.cabin_effect_started and clock < _settle_at:
				# The peak can only rise. Start presentation once it clears the threshold.
				var driver := aboard.body.get_ref() as Node3D
				if is_instance_valid(driver):
					aboard.cabin_effect_started = driver.start_cabin_injury_effect(vehicle, aboard.peak)
	if clock < _settle_at: return
	var settled := _occupants
	_occupants = []
	for aboard in settled:
		var player := aboard.body.get_ref() as Node3D
		if is_instance_valid(player):
			player.apply_crash_hit(vehicle, _event, aboard.result.length(), aboard.incoming, aboard.seated)

func reset() -> void:
	_occupants.clear()
	_last_contact_at = -INF

static func injury(profile: RVHandlingProfile, speed_change: float, seated: bool) -> Dictionary:
	if speed_change < profile.crash_injury_speed: return {}
	var span := maxf(0.1, profile.crash_lethal_speed - profile.crash_injury_speed)
	var severity := (speed_change - profile.crash_injury_speed) / span
	var damage := (3.0 + (profile.crash_damage_at_lethal_speed - 3.0) * severity ** 1.4)
	var sever_chance := smoothstep(profile.crash_sever_speed, profile.crash_lethal_speed * 1.25, speed_change)
	return {
		"damage": damage * (profile.crash_seated_damage_scale if seated else 1.0),
		"sever_chance": sever_chance * (profile.crash_seated_sever_scale if seated else 1.0),
	}

static func apply(vehicle: Chassis, amount: float, slot: String, wheel: int) -> void:
	if wheel >= 0:
		vehicle.damage_tire(wheel, amount)
		return
	if slot.is_empty():
		vehicle.take_damage(amount)
		return
	var slots := vehicle.get_node_or_null("StructureSlots") as RVStructureSlots
	var part := slots.occupant(slot) if slots else null
	var engine_share := 0.5 if slot == "front" else 0.0
	if engine_share > 0.0: vehicle.take_damage(amount * engine_share)
	if part: part.take_damage(amount * (1.0 - engine_share))
