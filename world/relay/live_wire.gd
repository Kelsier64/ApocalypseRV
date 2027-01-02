class_name LiveWire
extends Node3D
## The parted end of a station's power line. It sparks and hurts whoever touches
## it while its station has power, so a repair wakes the one outside. Sparks tell
## where it lies from beyond the reach of the eye in fog.

const SCENE := preload("res://world/relay/live_wire.tscn")
const SETTINGS := preload("res://world/instances/bunker_hazard_settings.tres")
const INTERVAL := Vector2(0.5, 1.9) ## Seconds between sparks. Out here nobody waits beside it to learn the rhythm.
const REACH := 0.22 ## Metres from the wire that count as touching it.
const HIGH := 2.2 ## The hanging part is within reach up to here.
const TIP_SHARE := 0.6 ## Sparks at the bare end rather than along the wire.
const NET_TICKS := true

var station := ""
var path := PackedVector3Array() ## Every point within reach, from the hanging part to the tip.
var live := false
var _dead_at_first := false
var _remaining := 0.0
var _flash := 0.0
var _cooldown := 0.0
var _rng := RandomNumberGenerator.new()
var _replica := false


func setup(planned: Dictionary, abandoned: bool) -> void:
	station = planned.id
	_dead_at_first = abandoned
	var ground: PackedVector3Array = planned.path
	for point: Vector3 in planned.drop:
		if point.y < ground[0].y + HIGH: path.append(point)
	path.append_array(ground)


func _ready() -> void:
	_replica = Coop.guest()
	_rng.randomize()
	SoundAttenuation.set_level_db($Sound, $Sound.volume_db)

func net_state() -> Dictionary:
	return {"live": live}

func apply_net_state(state: Dictionary) -> void:
	live = state.get("live", live)


## The network answers once it has surveyed the station. Until then the seed's state holds.
func _powered() -> bool:
	var network := DispatchNetwork.find(self)
	if network == null or network.demand(station) == null: return not _dead_at_first
	return network.online(station)


func _physics_process(delta: float) -> void:
	_flash -= delta
	if _flash <= 0.0: $Flash.hide()
	if _replica: return
	_cooldown -= delta
	_remaining -= delta
	if _remaining <= 0.0:
		live = _powered()
		_remaining = _rng.randf_range(INTERVAL.x, INTERVAL.y)
		if live: spark()
	if not live or _cooldown > 0.0: return
	var touching := Players.all(self).filter(func(player: Node3D) -> bool:
		return player is CharacterBody3D and player.get("seated_in") == null and WorldEntities.same_world(self, player) and touches(player))
	if touching.is_empty(): return
	_cooldown = SETTINGS.damage_interval
	spark()
	for player: Node3D in touching:
		player.blame("electric shock")
		player.take_damage(SETTINGS.shock_damage)


func touches(player: CharacterBody3D) -> bool:
	var collider := player.get_node("CollisionShape3D") as CollisionShape3D
	var capsule := collider.shape as CapsuleShape3D
	var axis := collider.global_basis.y * (capsule.height * 0.5 - capsule.radius)
	var low := collider.global_position - axis
	var high := collider.global_position + axis
	for i in path.size() - 1:
		var near := Geometry3D.get_closest_points_between_segments(low, high, path[i], path[i + 1])
		if near[0].distance_to(near[1]) < capsule.radius + REACH: return true
	return false


func spark() -> void:
	var at := path[-1] if _rng.randf() < TIP_SHARE else path[_rng.randi_range(path.size() / 2, path.size() - 1)]
	var takes := BunkerHazard.ARCS
	var take := (takes.find($Sound.stream) + _rng.randi_range(1, takes.size() - 1)) % takes.size()
	var pitch := _rng.randf_range(0.9, 1.05)
	Coop.tell(self, &"show_spark", [at, take, pitch])
	show_spark(at, take, pitch)

func show_spark(at: Vector3, take: int, pitch: float) -> void:
	$Particles.position = at
	$Particles.restart()
	$Flash.position = at + Vector3.UP * 0.35
	$Flash.show()
	_flash = SETTINGS.flash_seconds
	$Sound.position = at
	$Sound.stream = BunkerHazard.ARCS[take]
	$Sound.pitch_scale = pitch
	$Sound.play()
