extends RefCounted
class_name CoopState
## What exists and what state it is in. The host compares and sends the changes; a guest keeps the latest and shows it.
##
## A node takes part by having these methods. Solo play never calls them.
##   net_state() -> Dictionary       What a guest has to know. Always the same keys. Snap numbers that drift.
##   apply_net_state(d: Dictionary)  Shows it. Gets only the keys that changed; the whole state the first time.
##   const NET_CALLS: Array[StringName]   Methods a guest may ask the host to run on it, see Coop.ask.
##   const NET_TICKS := true         Keeps _physics_process running on a guest. Otherwise it stops there.
## Items and monsters get a number when they appear, and the host creates every one of them. Other nodes come from
## the seed on every machine and are known by their path, or by type and place when their path is not the same everywhere.

enum Kind { SPAWN, GONE, STATE, REST, CALL, ASK, MOVE, ROOMS, SOUND, PLAYER }
const POLL_TICKS := 12 ## Every node is compared once in this many ticks, a share of them each tick.

var session: Node
var rooms: Array[String] = [] ## Interior ids in the order the host opened them.
var _interiors := {} ## Interior id to its live PoiInterior here.
var _nodes := {} ## Net id to Item or Monster.
var _ids := {} ## Instance id to net id.
var _next := 0
var _fixed := {} ## Key to a node that every machine builds itself.
var _keys := {} ## Instance id to that key.
var _sent := {} ## Host: key or net id to the state last sent.
var _latest := {} ## Guest: key to the newest state, for nodes that are not here yet.
var _records := {} ## Guest: net id to {scene, parent, at, state}.
var _rest := {} ## Host: net id to the pose last reported at rest or moving.
var _queue: Array = []
var _open := false ## Guest: its world exists and takes messages.
var _polled: Array = []
var _cursor := 0
var _asking := 0 ## Host: the peer whose request is running.

func _init(owner: Node) -> void:
	session = owner

func attach(_world: Node3D) -> void:
	var tree: SceneTree = session.get_tree()
	tree.node_added.connect(_node_added)
	tree.node_removed.connect(_node_removed)

func detach() -> void:
	var tree: SceneTree = session.get_tree() if session.is_inside_tree() else null
	if tree != null and tree.node_added.is_connected(_node_added):
		tree.node_added.disconnect(_node_added)
		tree.node_removed.disconnect(_node_removed)

## Guest: takes everything that arrived while its world was being built. Anything the host does not have goes.
func open() -> void:
	_open = true
	for entry: Array in _queue: _handle(entry[0], entry[1])
	_queue.clear()

func prune() -> void:
	if session.is_host: return
	for node in session.world.find_children("*", "", true, false):
		if _is_spawned(node) and not _ids.has(node.get_instance_id()): node.queue_free()

# ---- Nodes coming and going ----

static func _is_spawned(node: Node) -> bool:
	if not (node is Item or node is Monster): return false
	if node is Item and (node.presentation_only or node.is_being_placed): return false
	var above := node.get_parent()
	while above != null:
		if above.is_in_group(Groups.PLAYER) or above is Viewport and not above.own_world_3d and above.get_parent() != null: return false
		above = above.get_parent()
	return true

func _node_added(node: Node) -> void:
	if node is PoiInterior: _room_opened.call_deferred(node)
	elif node in session.players.values(): return # Compared by peer, and their own _physics_process tells them apart.
	elif node is Item or node is Monster or node.has_method("net_state"): _settle.call_deferred(node.get_instance_id())

func _node_removed(node: Node) -> void:
	if node is PoiInterior and _interiors.get(node.instance_id) == node:
		_interiors.erase(node.instance_id)
	var instance := node.get_instance_id()
	if _ids.has(instance) or _keys.has(instance): _settle.call_deferred(instance)

## Runs at the end of the frame, when the node has its place, or is gone, or has only changed parents.
func _settle(instance: int) -> void:
	var node := instance_from_id(instance) as Node
	var present := is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()
	if present and (node is Item or node is Monster):
		if not is_instance_valid(session.world) or not session.world.is_ancestor_of(node): return
		if not _is_spawned(node): present = false
		elif session.is_host: return _publish(node)
		elif not _ids.has(instance):
			if session.stage == session.Stage.PLAYING:
				push_warning("Co-op: a guest made its own %s" % node.scene_file_path)
				node.queue_free()
			return
	elif present:
		if not is_instance_valid(session.world) or not session.world.is_ancestor_of(node): return
		if not _keys.has(instance): _register(node)
		return
	if _ids.has(instance) and not present:
		var id: int = _ids[instance]
		_ids.erase(instance)
		_nodes.erase(id)
		if session.is_host:
			_sent.erase(id)
			_rest.erase(id)
			send_all(Kind.GONE, id)
	if _keys.has(instance) and not present:
		var key: String = _keys[instance]
		_keys.erase(instance)
		if _fixed.get(key) == node or not is_instance_valid(_fixed.get(key)): _fixed.erase(key)
		_sent.erase(key)

func _publish(node: Node3D) -> void:
	var instance := node.get_instance_id()
	var id: int = _ids.get(instance, -1)
	var fresh := id < 0
	if fresh:
		_next += 1
		id = _next
		_ids[instance] = id
		_nodes[id] = node
	var state: Dictionary = node.net_state()
	_sent[id] = state
	_rest[id] = node.global_transform
	var path := str(session.world.get_path_to(node))
	send_all(Kind.SPAWN, [id, node.scene_file_path, ref(node.get_parent()), node.transform, encode(state), "" if "@" in path else path])

func _register(node: Node) -> void:
	var key := _key_of(node)
	_fixed[key] = node
	_keys[node.get_instance_id()] = key
	if session.is_host: return
	if not _ticks(node): node.set_physics_process(false)
	if _latest.has(key): node.apply_net_state(_latest[key])

func _key_of(node: Node) -> String:
	var path := str(session.world.get_path_to(node))
	if not "@" in path and not path.begins_with("WorldGenerator"): return path
	var script := node.get_script() as Script
	var kind := script.resource_path if script != null else node.get_class()
	var at: Vector3 = node.global_position if node is Node3D else (node.get_parent().global_position if node.get_parent() is Node3D else Vector3.ZERO)
	var room := room_of(node)
	return "%s|%d|%.2f|%.2f|%.2f" % [kind.get_file(), room, at.x + 0.001, at.y + 0.001, at.z + 0.001]

static func _constant(node: Node, title: StringName) -> Variant:
	var script := node.get_script() as Script
	while script != null:
		var constants := script.get_script_constant_map()
		if constants.has(title): return constants[title]
		script = script.get_base_script()
	return null

static func _ticks(node: Node) -> bool: return _constant(node, &"NET_TICKS") == true

# ---- Rooms ----

func _room_opened(interior: PoiInterior) -> void:
	if not is_instance_valid(interior) or not interior.is_inside_tree(): return
	_interiors[interior.instance_id] = interior
	if session.is_host:
		if interior.instance_id not in rooms:
			rooms.append(interior.instance_id)
			send_all(Kind.ROOMS, rooms)
	else: _fill_rooms()

func room(index: int) -> Node3D:
	if index < 0 or index >= rooms.size(): return null
	var interior: Variant = _interiors.get(rooms[index])
	return interior if is_instance_valid(interior) else null

func room_of(node: Node) -> int:
	while node != null and node != session.world:
		if node is PoiInterior: return rooms.find(node.instance_id)
		node = node.get_parent()
	return -1

# ---- Names that mean the same node on every machine ----

func ref(node: Node) -> Array:
	if node == null: return []
	if node.is_in_group(Groups.PLAYER) and "peer" in node: return ["p", node.peer]
	var above := node
	while above != null and above != session.world:
		var instance := above.get_instance_id()
		if _ids.has(instance): return ["i", _ids[instance], str(above.get_path_to(node))]
		if _keys.has(instance): return ["k", _keys[instance], str(above.get_path_to(node))]
		if above is PoiInterior: return ["r", above.instance_id, str(above.get_path_to(node))]
		if above.is_in_group(Groups.PLAYER) and "peer" in above: return ["p", above.peer, str(above.get_path_to(node))]
		above = above.get_parent()
	if above == session.world: return ["w", str(session.world.get_path_to(node))]
	return ["a", str(node.get_path())]

func resolve(name: Array) -> Node:
	if name.is_empty(): return null
	var base: Node
	match name[0]:
		"p": base = session.player_of(name[1])
		"i": base = node_of(name[1])
		"k": base = _fixed.get(name[1])
		"r": base = _interiors.get(name[1])
		"w": return session.world.get_node_or_null(NodePath(name[1]))
		"a": return session.get_node_or_null(NodePath(name[1]))
	if not is_instance_valid(base): return null
	return base if name.size() < 3 else base.get_node_or_null(NodePath(name[2]))

func node_of(id: int) -> Node3D:
	var node: Variant = _nodes.get(id)
	return node if is_instance_valid(node) else null

func encode(value: Variant) -> Variant:
	if value is Node: return {"@node": ref(value)}
	if value is Resource: return {"@file": value.resource_path}
	if value is Array: return value.map(encode)
	if value is Dictionary:
		var out := {}
		for key: Variant in value: out[key] = encode(value[key])
		return out
	return value

func decode(value: Variant) -> Variant:
	if value is Array: return value.map(decode)
	if value is Dictionary:
		if value.has("@node"): return resolve(value["@node"])
		if value.has("@file"): return load(value["@file"]) if str(value["@file"]).begins_with("res://") else null
		var out := {}
		for key: Variant in value: out[key] = decode(value[key])
		return out
	return value

# ---- Sending ----

func send_all(kind: Kind, data: Variant) -> void:
	if not session.multiplayer.get_peers().is_empty(): session._message.rpc(kind, data)

func send_to(peer: int, kind: Kind, data: Variant) -> void:
	session._message.rpc_id(peer, kind, data)

func ask(node: Node, method: StringName, args: Array) -> void:
	send_to(session.HOST, Kind.ASK, [ref(node), method, encode(args)])

func tell(node: Node, method: StringName, args: Array) -> void:
	send_all(Kind.CALL, [ref(node), method, encode(args)])

func tell_owner(player: Node, method: StringName, args: Array) -> void:
	if player.peer != session.HOST: send_to(player.peer, Kind.CALL, [ref(player), method, encode(args)])

## The player whose request the host is running now, or null.
func asking() -> Node3D: return session.player_of(_asking) if _asking != 0 else null

## Host: a sound everyone near enough should hear. Returns nothing; the local play goes on as usual.
func share_sound(event: SoundEvent, source: Node3D, local_position: Vector3, gain_db: float) -> void:
	if event.resource_path.is_empty(): return
	var at := source.to_global(local_position)
	var reach := event.attenuation.max_distance
	for peer: int in session.players:
		if peer == session.HOST: continue
		var listener: Node3D = session.player_of(peer)
		if listener != null and WorldEntities.same_world(listener, source) and listener.global_position.distance_squared_to(at) < reach * reach:
			send_to(peer, Kind.SOUND, [event.resource_path, ref(source), local_position, gain_db])

func late_tick(_delta: float) -> void:
	if not session.is_host: return
	for peer: int in session.players:
		var player: CharacterBody3D = session.player_of(peer)
		if player != null: _compare("p%d" % peer, player)
	if _cursor >= _polled.size():
		_cursor = 0
		_polled = _nodes.keys() + _fixed.keys()
	for i in mini(ceili(_polled.size() / float(POLL_TICKS)), _polled.size() - _cursor):
		var key: Variant = _polled[_cursor]
		_cursor += 1
		var node: Variant = _nodes.get(key) if key is int else _fixed.get(key)
		if is_instance_valid(node) and node.is_inside_tree(): _compare(key, node)
		if key is int and is_instance_valid(node): _settle_pose(key, node)

## Sends what changed on this node now instead of at its turn.
func touch(node: Node) -> void:
	var instance := node.get_instance_id()
	if session.is_host and (_ids.has(instance) or _keys.has(instance)): _compare(_ids.get(instance, _keys.get(instance)), node)

func _compare(key: Variant, node: Node) -> void:
	var now: Dictionary = node.net_state()
	var before: Dictionary = _sent.get(key, {})
	if now == before: return
	var changed := {}
	for field: Variant in now:
		if not before.has(field) or before[field] != now[field]: changed[field] = now[field]
	_sent[key] = now.duplicate(true)
	send_all(Kind.STATE, [key, encode(changed)])

func _settle_pose(id: int, node: Node3D) -> void:
	if node is Item and node.is_fixed: return
	if node.global_transform.is_equal_approx(_rest.get(id, Transform3D())): return
	if node is RigidBody3D and not node.sleeping and not node.freeze: return
	_rest[id] = node.global_transform
	send_all(Kind.REST, [id, node.transform])

## Host: bodies worth a place in the fast packets.
func moving() -> Array:
	var found: Array = []
	for id: int in _nodes:
		var node: Variant = _nodes[id]
		if not is_instance_valid(node) or not node.is_inside_tree(): continue
		if node is RigidBody3D and (node.sleeping or node.freeze): continue
		if node is Monster and not node.can_process(): continue
		found.append([id, node])
	return found

# ---- Receiving ----

func arrive(peer: int, kind: int, data: Variant) -> void:
	if session.is_host:
		if kind == Kind.ASK and peer in session.roster: _answer(peer, data)
		return
	if peer != session.HOST: return
	if _open: _handle(kind, data)
	else: _queue.append([kind, data])

func _answer(peer: int, data: Variant) -> void:
	if not data is Array or data.size() != 3 or not data[0] is Array or not data[2] is Array: return
	var node := resolve(data[0])
	var method := StringName(data[1])
	if node == null: return
	var allowed: Variant = _constant(node, &"NET_CALLS")
	if not allowed is Array or method not in allowed:
		push_warning("Co-op: %s may not be asked to %s" % [node, method])
		return
	_asking = peer
	node.callv(method, decode(data[2]))
	_asking = 0
	touch(node)

func _handle(kind: int, data: Variant) -> void:
	match kind:
		Kind.SPAWN: _spawned(data)
		Kind.GONE: _gone(data)
		Kind.STATE: _changed(data[0], data[1])
		Kind.REST: _rested(data[0], data[1])
		Kind.CALL:
			var node := resolve(data[0])
			if node != null: node.callv(data[1], decode(data[2]))
		Kind.MOVE: session.bodies.take_move(data)
		Kind.ROOMS:
			rooms.assign(data)
			_fill_rooms()
		Kind.SOUND:
			var source := resolve(data[1]) as Node3D
			if source != null and source.is_inside_tree(): session.get_node("/root/Sfx").play(load(data[0]), source, data[2], data[3])

func _spawned(data: Array) -> void:
	_records[data[0]] = {"scene": data[1], "parent": data[2], "at": data[3], "state": data[4], "path": data[5]}
	_materialize(data[0])

func _fill_rooms() -> void:
	for id: int in _records:
		if node_of(id) == null: _materialize(id)

func _materialize(id: int) -> void:
	var record: Dictionary = _records[id]
	var parent := resolve(record.parent)
	var node := node_of(id)
	if parent == null or not parent.is_inside_tree():
		if node != null: _discard(id)
		return
	if node == null and not record.path.is_empty():
		var twin := session.world.get_node_or_null(NodePath(record.path)) as Node3D
		if twin != null and twin.scene_file_path == record.scene and not _ids.has(twin.get_instance_id()): node = twin
	var fresh := node == null
	if fresh:
		if not ResourceLoader.exists(record.scene): return
		node = (load(record.scene) as PackedScene).instantiate()
		if not (node is Item or node is Monster):
			node.free()
			return
	_ids[node.get_instance_id()] = id
	_nodes[id] = node
	if node is RigidBody3D:
		node.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		node.freeze = true
	node.become_replica()
	if fresh: parent.add_child(node)
	elif node.get_parent() != parent: node.reparent(parent, false)
	if not _ticks(node): node.set_physics_process(false)
	node.transform = record.at
	node.apply_net_state(decode(record.state))
	node.reset_physics_interpolation()

func _discard(id: int) -> void:
	var node := node_of(id)
	_nodes.erase(id)
	session.bodies.forget(id)
	if node == null: return
	_ids.erase(node.get_instance_id())
	node.queue_free()

func _gone(id: int) -> void:
	_records.erase(id)
	_discard(id)

func _rested(id: int, at: Transform3D) -> void:
	if not _records.has(id): return
	_records[id].at = at
	var node := node_of(id)
	if node == null: return
	session.bodies.forget(id)
	node.transform = at

func _changed(key: Variant, encoded: Dictionary) -> void:
	if key is int:
		if not _records.has(key): return
		_records[key].state.merge(encoded, true)
		var node := node_of(key)
		if node != null: node.apply_net_state(decode(encoded))
		return
	if str(key).begins_with("p") and str(key).substr(1).is_valid_int():
		var player: CharacterBody3D = session.player_of(int(str(key).substr(1)))
		if player != null: player.apply_net_state(decode(encoded))
		return
	var changed: Dictionary = decode(encoded)
	_latest.get_or_add(key, {}).merge(changed, true)
	var fixed: Variant = _fixed.get(key)
	if is_instance_valid(fixed): fixed.apply_net_state(changed)
