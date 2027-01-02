extends Node
class_name CoopSession
## One co-op run over ENet: who is in it, when it starts, and the two clocks that carry its state.
## Lives under the root for the whole run, outside the world it describes.

signal roster_changed
signal run_started(run: Dictionary)
signal woken
signal closed(reason: String)

const PORT := 24545
const MAX_PLAYERS := 4
const PROTOCOL := 1
const HOST := 1
const RETRY_SECONDS := 2.0
## Parts of the world that only ever decide things. A guest keeps the nodes, standing still.
const HOST_ONLY: Array[String] = ["DeviationPressure", "WhiteApparitionEncounter", "BlackApparitionEncounter", "CrawlerEncounter", "WindowScareEncounter"]
enum Stage { LOBBY, LOADING, PLAYING, CLOSED }

var is_host := false
var stage := Stage.LOBBY
var id := 0 ## This machine's peer id.
var roster: Array[int] = [] ## Every machine in the run, the host first.
var run := {} ## Seed and rules, the same on every machine.
var players := {} ## Peer id to Player node.
var world: Node3D
var bodies: CoopBodies
var state: CoopState
var _loaded := {}
var _reported := false
var _late := CoopLateTick.new()
var _ending := false ## The run is over and the world may go.
var _address := ""
var _port := PORT

static func open(hosting: bool, address := "127.0.0.1", port := PORT) -> CoopSession:
	var session := CoopSession.new()
	session.name = "CoopSession"
	session.is_host = hosting
	session._address = address
	session._port = port
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(port, MAX_PLAYERS - 1) if hosting else peer.create_client(address, port)
	if error != OK:
		push_error("Co-op could not open %s:%d: %s" % [address, port, error_string(error)])
		session.free()
		return null
	(Engine.get_main_loop() as SceneTree).root.add_child(session)
	session.multiplayer.multiplayer_peer = peer
	Coop.session = session
	if hosting:
		session.id = HOST
		session.roster = [HOST]
	return session

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -100
	bodies = CoopBodies.new(self)
	state = CoopState.new(self)
	_late.session = self
	add_child(_late)

func _ready() -> void:
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.connected_to_server.connect(_reached_host)
	multiplayer.connection_failed.connect(_search_again)
	multiplayer.server_disconnected.connect(_search_again)

func _exit_tree() -> void:
	state.detach()
	if multiplayer.multiplayer_peer != null: multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	if Coop.session == self: Coop.session = null

## Ends this machine's part. A new run needs a new session.
func leave() -> void:
	_ending = true
	_close("")
	queue_free()

func _close(reason: String) -> void:
	if stage == Stage.CLOSED: return
	var in_world := stage in [Stage.LOADING, Stage.PLAYING]
	stage = Stage.CLOSED
	state.detach()
	closed.emit(reason)
	if in_world and not _ending: _back_to_title.call_deferred(reason)

## The host is gone, and the world with it.
func _back_to_title(reason: String) -> void:
	CoopEntry.closed_because = reason
	get_node("/root/Sfx").stop_all()
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene_to_file(RunEnding.TITLE)

## Host: everyone's run is lost. Each machine shows it, and its own player's cause where the run has none of its own.
func end_run(cause: String, each_own: bool, day: int, denied: bool, record: Dictionary) -> void:
	for peer: int in players:
		var mate := player_of(peer)
		if peer != HOST and mate != null: _run_lost.rpc_id(peer, mate.death_cause if each_own and not mate.death_cause.is_empty() else cause, day, denied, record)

@rpc("authority", "call_remote", "reliable", 2) func _run_lost(cause: String, day: int, denied: bool, record: Dictionary) -> void:
	_ending = true
	RunEnding.receive(get_tree().root, cause, day, denied, record)

## Guest: the two windows may open in any order, so a missing host is asked again.
func _search_again() -> void:
	if stage != Stage.LOBBY: return _close("The host ended the run")
	roster.clear()
	roster_changed.emit()
	await get_tree().create_timer(RETRY_SECONDS).timeout
	if stage != Stage.LOBBY or not is_inside_tree(): return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(_address, _port) == OK: multiplayer.multiplayer_peer = peer

# ---- Lobby ----

func _patience(peer: int) -> void:
	# Building a world or a bunker holds a machine for seconds. Only a dead link may drop it.
	(multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(peer).set_timeout(0, 30000, 60000)

func _peer_connected(peer: int) -> void:
	if is_host or peer == HOST: _patience(peer)

func _reached_host() -> void:
	id = multiplayer.get_unique_id()
	_hello.rpc_id(HOST, PROTOCOL, WorldProfile.new().generation_version)

@rpc("any_peer", "call_remote", "reliable") func _hello(protocol: int, generation: int) -> void:
	if not is_host: return
	var peer := multiplayer.get_remote_sender_id()
	var refusal := ""
	if protocol != PROTOCOL or generation != WorldProfile.new().generation_version: refusal = "The host runs another version"
	elif stage != Stage.LOBBY: refusal = "The run has already departed"
	elif roster.size() >= MAX_PLAYERS: refusal = "The run is full"
	if refusal.is_empty():
		roster.append(peer)
		_roster.rpc(roster)
		roster_changed.emit()
	else:
		_refuse.rpc_id(peer, refusal)

@rpc("authority", "call_remote", "reliable") func _refuse(reason: String) -> void:
	_close(reason)

@rpc("authority", "call_remote", "reliable") func _roster(peers: Array) -> void:
	roster.assign(peers)
	roster_changed.emit()

func _peer_left(peer: int) -> void:
	if not is_host or peer not in roster: return
	roster.erase(peer)
	_loaded.erase(peer)
	_remove_player(peer)
	_drop.rpc(peer)
	roster_changed.emit()
	_wake_when_loaded()

@rpc("authority", "call_remote", "reliable") func _drop(peer: int) -> void:
	roster.erase(peer)
	_remove_player(peer)
	roster_changed.emit()

# ---- Start ----

## Host only. Nobody can join from here on.
func start_run(rules: Dictionary) -> void:
	if not is_host or stage != Stage.LOBBY: return
	_start.rpc(rules)
	_start(rules)

@rpc("authority", "call_remote", "reliable") func _start(rules: Dictionary) -> void:
	stage = Stage.LOADING
	run = rules
	run_started.emit(rules)

## Before the world enters the tree: gives everyone a body in it and, on a guest, keeps it from filling itself.
func attach(target: Node3D) -> void:
	world = target
	var own := world.get_node("Player") as CharacterBody3D
	own.mirrored = not is_host
	own.peer = id
	players = {id: own}
	for peer in roster:
		if peer == id: continue
		# Loaded late: items ask Coop, and the player scene holds items.
		var mate := (load("res://player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
		mate.name = "Player%d" % peer
		mate.controls = RemoteControls.new()
		mate.puppet = true
		mate.mirrored = not is_host
		mate.peer = peer
		mate.drop_backpack_on_death = own.drop_backpack_on_death
		mate.transform = own.transform
		world.add_child(mate)
		# A body placed from afar would shove the vehicle, and two people have to pass in the aisle.
		(world.get_node("NewRv/Chassis") as Chassis).add_collision_exception_with(mate)
		for other: CharacterBody3D in players.values(): other.add_collision_exception_with(mate)
		players[peer] = mate
	if not is_host:
		world.get_node("WorldGenerator").restoring_entities = true
		(world.get_node("NewRv/Chassis") as Chassis).become_replica()
		for part: String in HOST_ONLY:
			var node := world.get_node_or_null(part)
			if node != null: node.process_mode = Node.PROCESS_MODE_DISABLED
	state.attach(world)

## Each machine asks this once its own world can be played. True when everyone's can.
func everyone_ready() -> bool:
	if not _reported:
		_reported = true
		report_loaded()
	return stage == Stage.PLAYING

func report_loaded() -> void:
	state.open()
	if is_host: _world_loaded()
	else: _world_loaded.rpc_id(HOST)

@rpc("any_peer", "call_remote", "reliable") func _world_loaded() -> void:
	if not is_host: return
	var peer := multiplayer.get_remote_sender_id()
	_loaded[peer if peer != 0 else HOST] = true
	_wake_when_loaded()

func _wake_when_loaded() -> void:
	if stage != Stage.LOADING or roster.any(func(peer: int) -> bool: return not _loaded.has(peer)): return
	_wake.rpc()
	_wake()

@rpc("authority", "call_remote", "reliable") func _wake() -> void:
	stage = Stage.PLAYING
	state.prune()
	woken.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not is_host and stage == Stage.PLAYING: bodies.forward(event)

## Guest: where this player starts, beside the print bed the host's unit wakes on.
func settle_in_cabin() -> void:
	var own := player_of(id)
	var vehicle := bodies.rv()
	own.global_transform = vehicle.global_transform.orthonormalized() * Transform3D(Basis.IDENTITY, seat_in_cabin(id))
	own.reset_physics_interpolation()

## A place in the cabin for each machine, the same on all of them.
func seat_in_cabin(peer: int) -> Vector3:
	var row := roster.find(peer)
	return Vector3(0.0, 0.62, 1.6 - 0.9 * row)

## Before the run starts nobody has moved yet: everyone stands where the local player was put.
func gather() -> void:
	var own := player_of(id)
	for peer: int in players:
		if peer != id: player_of(peer).transform = own.transform

func player_of(peer: int) -> CharacterBody3D:
	var found: Variant = players.get(peer)
	return found if is_instance_valid(found) else null

func _remove_player(peer: int) -> void:
	var mate := player_of(peer)
	players.erase(peer)
	if mate == null: return
	if is_host: mate.leave_run()
	mate.queue_free()

# ---- Clocks ----

func _physics_process(delta: float) -> void:
	if stage in [Stage.LOADING, Stage.PLAYING] and is_instance_valid(world): bodies.receive(delta)

func late_tick(delta: float) -> void:
	if stage not in [Stage.LOADING, Stage.PLAYING] or not is_instance_valid(world): return
	state.late_tick(delta)
	if stage == Stage.PLAYING: bodies.send(delta)

@rpc("any_peer", "call_remote", "unreliable") func _poses(stamp: float, data: PackedByteArray) -> void:
	bodies.arrive(multiplayer.get_remote_sender_id(), stamp, data)

@rpc("authority", "call_remote", "unreliable", 1) func _movers(stamp: float, data: PackedByteArray) -> void:
	bodies.arrive_movers(stamp, data)

@rpc("any_peer", "call_remote", "reliable") func _press(data: Array) -> void:
	if is_host: bodies.press(multiplayer.get_remote_sender_id(), data)

@rpc("any_peer", "call_remote", "reliable", 2) func _message(kind: int, data: Variant) -> void:
	state.arrive(multiplayer.get_remote_sender_id(), kind, data)
