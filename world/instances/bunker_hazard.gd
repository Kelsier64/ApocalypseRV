class_name BunkerHazard
extends Node3D

enum Kind { STEAM, WATER, WIRE, COLLAPSE }
enum Phase { IDLE, WARNING, VENTING, FLASH }
const SETTINGS = preload("res://world/instances/bunker_hazard_settings.tres")
const VENT := preload("res://assets/audio/bunker_hazards/vent.wav")
const PRESSURE := preload("res://assets/audio/bunker_hazards/pressure.wav")
const ARCS: Array[AudioStream] = [
	preload("res://assets/audio/bunker_hazards/arc_a.wav"), preload("res://assets/audio/bunker_hazards/arc_b.wav"),
	preload("res://assets/audio/bunker_hazards/arc_c.wav"), preload("res://assets/audio/bunker_hazards/arc_d.wav"),
]
const ARC_PITCH_VARIATION := 0.05

@export var kind: Kind
## Local extent reserved for this hazard, including its active effect.
@export var exposure: AABB
var powered := false
var phase := Phase.IDLE
var remaining := 0.0
var cooldown := 0.0
var inside: Node3D
var floor_index := 0
var rng := RandomNumberGenerator.new()
## Kept apart from rng, which times the hazard, and from the gameplay generator.
var _sound_rng := RandomNumberGenerator.new()


func _ready() -> void:
	_sound_rng.randomize()
	var sound := $Sound as AudioStreamPlayer3D
	SoundAttenuation.set_level_db(sound, sound.volume_db)


func configure(interior: Node3D, level: int, seed_value: int) -> void:
	inside = interior
	floor_index = level
	rng.seed = seed_value
	remaining = rng.randf_range(0.1, SETTINGS.steam_period) if kind == Kind.STEAM else _interval()


func _interval() -> float:
	var interval: Vector2 = SETTINGS.dust_interval if kind == Kind.COLLAPSE else SETTINGS.spark_interval
	return rng.randf_range(interval.x, interval.y)


func _physics_process(delta: float) -> void:
	if inside == null or (kind == Kind.WATER and not powered): return
	remaining -= delta
	if remaining <= 0.0: advance()
	if kind == Kind.COLLAPSE: return
	cooldown = maxf(0.0, cooldown - delta)
	if cooldown > 0.0 or (kind == Kind.STEAM and phase != Phase.VENTING): return
	# One burst reaches everyone in it, then the source rests.
	for player in Players.all(self):
		if player.get_parent() != inside or not _reaches(player): continue
		player.blame("steam" if kind == Kind.STEAM else "electric shock")
		player.take_damage(SETTINGS.burn_damage if kind == Kind.STEAM else SETTINGS.shock_damage)
		cooldown = SETTINGS.damage_interval


func _reaches(player: Node3D) -> bool:
	if kind == Kind.WATER: return player.standing_water() == self
	var collider := player.get_node("CollisionShape3D") as CollisionShape3D
	var capsule := collider.shape as CapsuleShape3D
	var center := to_local(collider.global_position)
	var axis := global_basis.inverse() * collider.global_basis.y * (capsule.height / 2 - capsule.radius)
	return exposure.grow(capsule.radius).intersects_segment(center - axis, center + axis) != null


func wets(local_feet: Vector3) -> bool:
	if kind != Kind.WATER or absf(local_feet.y) > 0.18: return false
	var radial := Vector2(local_feet.x, (local_feet.z - 0.82) / 0.78)
	var angle := radial.angle()
	return radial.length() <= 0.97 + 0.025 * sin(5 * angle) + 0.015 * sin(9 * angle)


func advance() -> void:
	var sound := $Sound as AudioStreamPlayer3D
	var particles := $Particles as CPUParticles3D
	match kind:
		Kind.STEAM:
			match phase:
				Phase.IDLE:
					phase = Phase.WARNING
					remaining = SETTINGS.warning_seconds
					sound.stream = PRESSURE
					sound.play()
				Phase.WARNING:
					phase = Phase.VENTING
					remaining = SETTINGS.vent_seconds
					sound.stream = VENT
					sound.play()
					particles.emitting = true
					inside.noise.emit_building(sound.global_position, SETTINGS.vent_loudness)
				Phase.VENTING:
					phase = Phase.IDLE
					remaining = SETTINGS.steam_period - SETTINGS.warning_seconds - SETTINGS.vent_seconds
					particles.emitting = false
		Kind.WATER, Kind.WIRE:
			if kind == Kind.WATER and not powered: return
			if phase == Phase.FLASH:
				phase = Phase.IDLE
				$Flash.hide()
				remaining = _interval()
			else:
				phase = Phase.FLASH
				remaining = SETTINGS.flash_seconds
				$Flash.show()
				particles.restart()
				_play_arc(sound)
		Kind.COLLAPSE:
			remaining = _interval()
			particles.restart()
			sound.play()
			inside.noise.emit_building(sound.global_position, SETTINGS.dust_loudness)


## Any take but the last one played here.
func _play_arc(sound: AudioStreamPlayer3D) -> void:
	var next := _sound_rng.randi_range(1, ARCS.size() - 1)
	sound.stream = ARCS[(ARCS.find(sound.stream) + next) % ARCS.size()]
	sound.pitch_scale = _sound_rng.randf_range(1.0 - ARC_PITCH_VARIATION, 1.0 + ARC_PITCH_VARIATION)
	sound.play()


func bypass_box(pose: Transform3D) -> AABB:
	var occupied := exposure.merge(PoiFurniturePlacementRules.data_for(self).bounds)
	var margin: float = SETTINGS.bypass_width
	# Leave the mount face touching its wall. Test the passable body height.
	var local := AABB(Vector3(occupied.position.x - margin, 0, occupied.position.z + 0.02),
		Vector3(occupied.size.x + 2 * margin, 2.0, occupied.size.z + margin - 0.02))
	var result := pose * local
	result.position.y = 0.03
	return result
