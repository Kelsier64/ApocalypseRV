extends RefCounted
class_name CoopBodies
## Everything that moves: each player's body, the RV, and the host's loose items and monsters.
## Poses travel relative to what carries them, so a passenger stays put in a moving cabin.

const GROUND := 0
const CABIN := 1
const ROOMS := 2 ## Interiors follow, in the order the host names them.
## Loose bodies are sent every few ticks. Their motion between two frames is smooth enough to blend.
const MOVER_TICKS := 3
const MOVERS_PER_PACKET := 40
const HELD: Array[StringName] = [&"move_forward", &"move_back", &"move_left", &"move_right", &"jump", &"crouch", &"sprint", &"interact",
	&"place_equipment", &"drop_item", &"repair", &"toggle_placement_mode", &"weapon_fire", &"use_held_item", &"weapon_reload"]
enum Flag { GROUNDED = 1, CROUCHING = 2, SPRINTING = 4, HELD_BY_HOST = 8, BLOCKED = 16, LADDER = 32, LANDED = 64, LANDING_TOP = 128 }

## One player's pose as it travels.
class Pose extends RefCounted:
	var eyes_closed := false
	var frame := GROUND
	var at := Transform3D.IDENTITY
	var flags := 0
	var mode := 0
	var motion := Vector3.ZERO ## Relative to the frame, in its axes.
	var look := Vector2.ZERO ## Pitch and yaw of the eyes.
	var stamina := 0.0
	var wall := Vector3.ZERO ## Climbing only.
	var ladder := 0
	var direction := 0.0

class Cabin extends RefCounted:
	var at := Transform3D.IDENTITY
	var motion := Vector3.ZERO
	var spin := Vector3.ZERO
	var readings := PackedFloat32Array()
	var wheels: Array[Transform3D] = []

var session: Node
var clock := 0.0
var links := {} ## Peer id to its incoming CoopLink.
var movers := CoopLink.new()
var epochs := {} ## Host: peer id to the number of times this machine moved that body itself.
var epoch := 0 ## Guest: the last move taken from the host.
var _placed := {} ## Host: peer id to what the last pose left behind.
var _tick := 0
var _pressed := PackedByteArray()
var _origin := Vector3.ZERO

func _init(owner: Node) -> void:
	session = owner

func rv() -> Chassis:
	return session.world.get_node_or_null("NewRv/Chassis") as Chassis

# ---- Frames ----

func frame_root(frame: int) -> Node3D:
	if frame == GROUND: return session.world
	if frame == CABIN: return rv()
	return session.state.room(frame - ROOMS)

func frame_of(node: Node3D) -> int:
	var room: int = session.state.room_of(node)
	if room >= 0: return ROOMS + room
	var vehicle := rv()
	if vehicle == null: return GROUND
	if node is CharacterBody3D and node.is_in_group(Groups.PLAYER):
		if node.rv_support.rv == vehicle or node.active_climb_rv == vehicle or is_instance_valid(node.seated_in): return CABIN
	return CABIN if Chassis.CABIN.grow(0.6).has_point(vehicle.to_local(node.global_position + Vector3.UP * 0.5)) else GROUND

static func _into(root: Node3D, pose: Transform3D) -> Transform3D:
	return root.global_transform.affine_inverse() * pose if root is Chassis else pose

static func _out_of(root: Node3D, pose: Transform3D) -> Transform3D:
	return root.global_transform * pose if root is Chassis else pose

func _carried(root: Node3D, point: Vector3) -> Vector3:
	return ClimbMath.point_velocity(root, point) if root is Chassis else Vector3.ZERO

# ---- Reading and writing one player ----

func read_pose(player: CharacterBody3D) -> Pose:
	var pose := Pose.new()
	pose.frame = frame_of(player)
	var root := frame_root(pose.frame)
	pose.at = _into(root, player.global_transform.orthonormalized())
	var eyes := Players.view_of(player)
	pose.look = Vector2(eyes.rotation.x, eyes.rotation.y if is_instance_valid(player.seated_in) else 0.0)
	var motion: Vector3 = player.velocity - _carried(root, player.global_position)
	pose.motion = root.global_basis.inverse() * motion if root is Chassis else motion
	pose.mode = player.locomotion_state
	pose.eyes_closed = player.eyes_closed()
	pose.stamina = player.current_stamina
	if player.grounded(): pose.flags |= Flag.GROUNDED
	if player.crouching: pose.flags |= Flag.CROUCHING
	if player.sprinting: pose.flags |= Flag.SPRINTING
	if player.settings_open: pose.flags |= Flag.BLOCKED
	if session.is_host and player.held_by_host(): pose.flags |= Flag.HELD_BY_HOST
	if player.locomotion_state == player.LocomotionState.CLIMBING:
		pose.wall = player.active_wall_normal
		pose.ladder = player.ladder_transition
		pose.direction = player.ladder_transition_direction
		if is_instance_valid(player.active_climb_ladder): pose.flags |= Flag.LADDER
		if player.ladder_landed: pose.flags |= Flag.LANDED
		if player.ladder_landing_at_top: pose.flags |= Flag.LANDING_TOP
	return pose

func write_pose(player: CharacterBody3D, sample: Array) -> void:
	var from: Pose = sample[0]
	var to: Pose = sample[1]
	var root := frame_root(to.frame)
	if root == null or root.get_world_3d() != player.get_world_3d(): return # Still on its way between worlds.
	# A change of frame is taken whole. Blending across frames would fling the body.
	var pose := CoopLink.blend(from.at, to.at, sample[2]) if from.frame == to.frame else to.at
	player.global_transform = _out_of(root, pose)
	player.velocity = _carried(root, player.global_position) + (root.global_basis * to.motion if root is Chassis else to.motion)
	player.show_remote_pose(to, minf(sample[2], 1.0), from.look)

# ---- Wire ----

static func _put_pose(out: StreamPeerBuffer, pose: Pose) -> void:
	out.put_u8(pose.frame)
	out.put_u8(pose.flags)
	out.put_u8(pose.mode | (128 if pose.eyes_closed else 0))
	_put_at(out, pose.at)
	_put_small(out, pose.motion)
	out.put_half(pose.look.x)
	out.put_half(pose.look.y)
	out.put_half(pose.stamina)
	if pose.mode == 1:
		_put_small(out, pose.wall)
		out.put_u8(pose.ladder)
		out.put_half(pose.direction)

static func _take_pose(from: StreamPeerBuffer) -> Pose:
	var pose := Pose.new()
	pose.frame = from.get_u8()
	pose.flags = from.get_u8()
	var mode := from.get_u8()
	pose.eyes_closed = bool(mode & 128)
	pose.mode = mode & 127
	pose.at = _take_at(from)
	pose.motion = _take_small(from)
	pose.look = Vector2(from.get_half(), from.get_half())
	pose.stamina = from.get_half()
	if pose.mode == 1:
		pose.wall = _take_small(from)
		pose.ladder = from.get_u8()
		pose.direction = from.get_half()
	return pose

static func _put_at(out: StreamPeerBuffer, at: Transform3D) -> void:
	for axis in 3: out.put_double(at.origin[axis])
	var turn := at.basis.get_rotation_quaternion()
	for part: float in [turn.x, turn.y, turn.z, turn.w]: out.put_16(roundi(part * 32767.0))

static func _take_at(from: StreamPeerBuffer) -> Transform3D:
	var origin := Vector3(from.get_double(), from.get_double(), from.get_double())
	return Transform3D(Basis(Quaternion(from.get_16(), from.get_16(), from.get_16(), from.get_16()).normalized()), origin)

static func _put_small(out: StreamPeerBuffer, value: Vector3) -> void:
	for axis in 3: out.put_half(value[axis])

static func _take_small(from: StreamPeerBuffer) -> Vector3:
	return Vector3(from.get_half(), from.get_half(), from.get_half())

func _put_cabin(out: StreamPeerBuffer, vehicle: Chassis) -> void:
	_put_at(out, vehicle.global_transform.orthonormalized())
	_put_small(out, vehicle.linear_velocity)
	_put_small(out, vehicle.angular_velocity)
	var readings := vehicle.coop_readings()
	out.put_u8(readings.size())
	for value in readings: out.put_half(value)
	for wheel: VehicleWheel3D in vehicle.installed_wheels:
		out.put_u8(1 if wheel != null else 0)
		if wheel == null: continue
		_put_small(out, wheel.position)
		var turn := wheel.basis.get_rotation_quaternion()
		for part: float in [turn.x, turn.y, turn.z, turn.w]: out.put_16(roundi(part * 32767.0))

func _take_cabin(from: StreamPeerBuffer) -> Cabin:
	var cabin := Cabin.new()
	cabin.at = _take_at(from)
	cabin.motion = _take_small(from)
	cabin.spin = _take_small(from)
	for i in from.get_u8(): cabin.readings.append(from.get_half())
	for slot in 4:
		if from.get_u8() == 0:
			cabin.wheels.append(Transform3D.IDENTITY)
			continue
		var origin := _take_small(from)
		cabin.wheels.append(Transform3D(Basis(Quaternion(from.get_16(), from.get_16(), from.get_16(), from.get_16()).normalized()), origin))
	return cabin

# ---- Each tick ----

func link_of(peer: int) -> CoopLink:
	if not links.has(peer): links[peer] = CoopLink.new()
	return links[peer]

func arrive(peer: int, stamp: float, data: PackedByteArray) -> void:
	if session.is_host and peer not in session.roster: return
	var from := StreamPeerBuffer.new()
	from.data_array = data
	if session.is_host:
		var seen := from.get_u16()
		var held := from.get_u32()
		var mate: CharacterBody3D = session.player_of(peer)
		# Held keys act at once. Only poses wait for playout.
		if mate != null: _hold(mate, held)
		var pose := _take_pose(from)
		if seen == epochs.get(peer, 0): link_of(peer).push(stamp, pose)
		return
	var frame := {"cabin": _take_cabin(from) if from.get_u8() == 1 else null}
	for i in from.get_u8():
		var id := from.get_u32()
		frame[id] = _take_pose(from)
	link_of(peer).push(stamp, frame)

func _hold(mate: CharacterBody3D, bits: int) -> void:
	var held: Dictionary[StringName, float] = {}
	for index in HELD.size():
		if bits & (1 << index): held[HELD[index]] = 1.0
	mate.controls.hold(held)

func receive(delta: float) -> void:
	for peer: int in links: links[peer].advance(delta)
	if session.is_host:
		for peer: int in links:
			var mate: CharacterBody3D = session.player_of(peer)
			if mate == null: continue
			var sample: Array = links[peer].sample()
			if not sample.is_empty() and not mate.held_by_host():
				write_pose(mate, sample)
				if mate.settings_open != bool(sample[1].flags & Flag.BLOCKED): mate.set_settings_open(not mate.settings_open)
			_placed[peer] = [mate.global_transform, mate.velocity, mate.held_by_host()]
		return
	var sample: Array = link_of(session.HOST).sample()
	if not sample.is_empty(): _show(sample)
	_show_movers(delta)

func _show(sample: Array) -> void:
	var vehicle := rv()
	var from: Cabin = sample[0].cabin
	var to: Cabin = sample[1].cabin
	if vehicle != null and from != null and to != null:
		var weight: float = sample[2]
		var pose := CoopLink.blend(from.at, to.at, weight)
		if weight > 1.0: pose.origin = to.at.origin + to.motion * sample[3] * (weight - 1.0)
		elif sample[3] > 0.0: pose.origin = CoopLink.curve(from.at.origin, from.motion * sample[3], to.at.origin, to.motion * sample[3], weight)
		vehicle.show_remote_motion(pose, from.motion.lerp(to.motion, minf(weight, 1.0)), to.spin, to.readings, to.wheels)
	for peer: int in session.players:
		var player: CharacterBody3D = session.player_of(peer)
		if player == null or not sample[1].has(peer): continue
		var held := bool(sample[1][peer].flags & Flag.HELD_BY_HOST)
		player.host_holds = held
		# The seat carries its own sitter here as well.
		if is_instance_valid(player.seated_in) and player.peer == session.id: continue
		if player.puppet or held: write_pose(player, [sample[0].get(peer, sample[1][peer]), sample[1][peer], sample[2]])

func send(delta: float) -> void:
	clock += delta
	_tick += 1
	var out := StreamPeerBuffer.new()
	if not session.is_host:
		var own: CharacterBody3D = session.player_of(session.id)
		if own == null: return
		out.put_u16(epoch)
		out.put_u32(_held_keys(own))
		_put_pose(out, read_pose(own))
		session._poses.rpc_id(session.HOST, clock, out.data_array)
		return
	for peer: int in _placed: _notice_move(peer)
	for peer: int in session.players:
		var mate: CharacterBody3D = session.player_of(peer)
		if mate != null and mate.controls is RemoteControls: mate.controls.end_tick()
	var vehicle := rv()
	out.put_u8(1 if vehicle != null else 0)
	if vehicle != null: _put_cabin(out, vehicle)
	var alive: Array = session.players.keys().filter(func(peer: int) -> bool: return session.player_of(peer) != null)
	out.put_u8(alive.size())
	for peer: int in alive:
		out.put_u32(peer)
		_put_pose(out, read_pose(session.player_of(peer)))
	session._poses.rpc(clock, out.data_array)
	if _tick % MOVER_TICKS == 0: _send_movers()

func _held_keys(own: CharacterBody3D) -> int:
	if own.in_ui_mode or own.settings_open: return 0
	var bits := 0
	for index in HELD.size():
		if Input.is_action_pressed(HELD[index]): bits |= 1 << index
	return bits

# ---- Moves the host makes to a teammate ----

## A hold, a seat, a blast or a doorway moves the body here. Its owner has to follow, or the next pose undoes it.
func _notice_move(peer: int) -> void:
	var mate: CharacterBody3D = session.player_of(peer)
	if mate == null or mate.held_by_host(): return
	var before: Array = _placed[peer]
	if not before[2] and mate.global_transform.is_equal_approx(before[0]) and mate.velocity.is_equal_approx(before[1]): return
	epochs[peer] = (int(epochs.get(peer, 0)) + 1) % 65536
	link_of(peer).frames.clear()
	var pose := read_pose(mate)
	session.state.send_to(peer, session.state.Kind.MOVE, [epochs[peer], pose.frame, pose.at, mate.velocity, pose.look.x])

func take_move(data: Array) -> void:
	epoch = data[0]
	var own: CharacterBody3D = session.player_of(session.id)
	var root := frame_root(data[1])
	if own == null or root == null: return
	if root.get_world_3d() == own.get_world_3d(): own.global_transform = _out_of(root, data[2])
	own.velocity = data[3]
	own.released_carrier_velocity = _carried(root, own.global_position)
	own.camera.rotation.x = data[4]
	own.reset_physics_interpolation()

# ---- Key presses ----

## Guest: sends one press with the view it was made from, so it lands on what the player saw.
func forward(event: InputEvent) -> void:
	var own: CharacterBody3D = session.player_of(session.id)
	if own == null or event.is_echo(): return
	var body: Array
	if event is InputEventKey: body = [0, event.keycode, event.physical_keycode, event.pressed]
	elif event is InputEventMouseButton: body = [1, event.button_index, 0, event.pressed]
	else: return
	var pose := read_pose(own)
	session._press.rpc_id(session.HOST, [epoch, pose.frame, pose.at, pose.look, body])

func press(peer: int, data: Array) -> void:
	var mate: CharacterBody3D = session.player_of(peer)
	if mate == null or data.size() != 5: return
	var event: InputEvent
	if data[4][0] == 0:
		event = InputEventKey.new()
		event.keycode = data[4][1]
		event.physical_keycode = data[4][2]
	else:
		event = InputEventMouseButton.new()
		event.button_index = data[4][1]
	event.pressed = data[4][3]
	var root := frame_root(data[1])
	var view := Players.view_of(mate)
	if data[0] == epochs.get(peer, 0) and not mate.held_by_host() and root != null and root.get_world_3d() == mate.get_world_3d():
		mate.global_transform = _out_of(root, data[2])
		view.rotation.x = data[3].x
		mate.force_update_transform()
		mate.interaction.force_raycast_update()
		_placed[peer] = [mate.global_transform, mate.velocity, false]
	mate.feed_input(event)

# ---- Loose items and monsters ----

func _send_movers() -> void:
	var moving: Array = session.state.moving()
	for start in range(0, moving.size(), MOVERS_PER_PACKET):
		var batch := moving.slice(start, start + MOVERS_PER_PACKET)
		var out := StreamPeerBuffer.new()
		out.put_u8(batch.size())
		for entry: Array in batch:
			var node: Node3D = entry[1]
			var frame := frame_of(node)
			out.put_u16(entry[0])
			out.put_u8(frame)
			_put_at(out, _into(frame_root(frame), node.global_transform.orthonormalized()))
		session._movers.rpc(clock, out.data_array)

var _tracks := {} ## Guest: net id to its last two frames, [stamp, frame, pose].

func arrive_movers(stamp: float, data: PackedByteArray) -> void:
	var from := StreamPeerBuffer.new()
	from.data_array = data
	for i in from.get_u8():
		var id := from.get_u16()
		var entry := [stamp, from.get_u8(), _take_at(from)]
		var track: Array = _tracks.get_or_add(id, [])
		if not track.is_empty() and track[-1][0] >= stamp: continue
		track.append(entry)

func _show_movers(_delta: float) -> void:
	# The same playout clock as the RV, so cargo and floor agree.
	var play: float = link_of(session.HOST).play
	if is_nan(play): return
	for id: int in _tracks.keys():
		var node: Node3D = session.state.node_of(id)
		if node == null:
			if _tracks[id][-1][0] < play - 2.0: _tracks.erase(id)
			continue
		var track: Array = _tracks[id]
		while track.size() > 2 and track[1][0] <= play: track.pop_front()
		var from: Array = track[0]
		var to: Array = track[-1] if track.size() == 1 else track[1]
		var root := frame_root(to[1])
		if root == null or not node.is_inside_tree() or root.get_world_3d() != node.get_world_3d(): continue
		var span: float = to[0] - from[0]
		# Reliable statue jumps supersede older motion samples. Never blend across a jump.
		if node is BronzeStatue:
			if node.rushed or from[0] <= node.jump_stamp: continue
			var previous: Transform3D = from[2]
			var next: Transform3D = to[2]
			if previous.origin.distance_to(next.origin) > node.move_speed * span + 0.02: continue
		# A body that had been lying still starts from its last frame, not from seconds ago.
		if span > 0.25: from = to
		var weight := clampf((play - from[0]) / span, 0.0, 1.0) if span > 0.0 else 1.0
		var pose: Transform3D = CoopLink.blend(from[2], to[2], weight) if from[1] == to[1] else to[2]
		var at := _out_of(root, pose)
		var scale := node.global_basis.get_scale()
		node.global_transform = Transform3D(at.basis.scaled_local(scale), at.origin)
		if track.size() == 1 or play > track[-1][0] + 0.3:
			track.assign([track[-1]])
			# At rest in the cabin it still rides along, so the track stays.
			if to[1] != CABIN: _tracks.erase(id)

func forget(id: int) -> void: _tracks.erase(id)
