extends RefCounted
## Seeded wear, services and leftovers for the bunker's stair rooms, whose layout is
## fixed. Nothing is saved: the bunker seed and room ID give the same stairs each visit.
## Only the props under the stairs and the riser collide. Those props are scenery.

enum Under {EMPTY, SUPPLIES, PIPES, CLUTTER}

const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const Stairs := preload("res://world/poi_kit/rooms/bunker/bunker_stairs.gd")
const CRATE := preload("res://world/poi_kit/furniture/bunker/cargo_crate.tscn")
const CRATE_STACK := preload("res://world/poi_kit/furniture/bunker/crate_stack.tscn")
const RATIONS := preload("res://world/poi_kit/furniture/bunker/ration_stack.tscn")
const CHAIR := preload("res://world/poi_kit/furniture/bunker/steel_chair.tscn")
const TABLE := preload("res://world/poi_kit/furniture/bunker/utility_table.tscn")
const COT := preload("res://world/poi_kit/furniture/bunker/medical_cot_graybox.tscn")
const LOCKER := preload("res://world/poi_kit/furniture/bunker/locker_graybox.tscn")
const STEEL := preload("res://world/poi_kit/materials/bunker/v2/steel.tres")
const RUST_RUN := preload("res://assets/models/bunker_fittings/oxide_streak.res")
const DAMP := preload("res://assets/models/bunker_fittings/damp.res")
const SEEP := preload("res://assets/models/bunker_fittings/seep.res")
const DROP := preload("res://assets/models/bunker_facility_devices/water_drop.res")
const BLANKET := preload("res://assets/models/bunker_fittings/folded_blanket.res")
const PANEL := preload("res://assets/models/bunker_fittings/loose_ceiling_panel.res")
const CONCRETE := Color("77776d")
const OXIDE := Color("7a4a33")
const CAST := Color("505956")
const PAINTED := Color("536560")
const RUBBER := Color("23282a")
const COPPER := Color("8a5a3c")
const CRACK := Color("1d1d19")
const CONTACT := 0.025
const PENETRATION := 0.015
const FACING := deg_to_rad(15.0)
const PIPE_DEPTH := 0.34
## Each list is drawn in order. A piece that does not fit is left out.
const SUPPLIES: Array[Array] = [
	[CRATE_STACK, CRATE, RATIONS, RATIONS],
	[RATIONS, RATIONS, RATIONS, CRATE],
	[CRATE_STACK, RATIONS, RATIONS, RATIONS]]
const CLUTTER: Array[Array] = [
	[COT, CHAIR, CHAIR],
	[LOCKER, TABLE, CHAIR],
	[TABLE, CHAIR, CRATE],
	[LOCKER, LOCKER, CHAIR, CHAIR]]

static var _finish: StandardMaterial3D
static var _water: StandardMaterial3D
var _room: Stairs
var _rng := RandomNumberGenerator.new()
var _visuals: Node3D
var _damage := PropMesh.new()


static func under(layout_seed: int, room_id: String) -> Under:
	return (_hash("under", layout_seed, room_id) % Under.size()) as Under


## Run before the room finish, which replaces the rebuilt structure's materials.
static func apply(room: PoiRoom, layout_seed: int, room_id: String) -> void:
	if room is Stairs: new()._build(room, _hash("room", layout_seed, room_id), under(layout_seed, room_id))


static func _hash(part: String, layout_seed: int, room_id: String) -> int:
	return ("bunker-stairs-v1:%s:%d:%s" % [part, layout_seed, room_id]).sha256_text().substr(0, 15).hex_to_int()


func _build(room: Stairs, stream: int, kind: Under) -> void:
	_room = room
	_rng.seed = stream
	_visuals = room.get_node("Visuals")
	room.set_meta(&"under_stairs", Under.keys()[kind])
	room.rebuild(_rng)
	_cracks()
	_spalls()
	if not _damage.is_empty(): _attach("Cracks", _damage.commit(), PropMesh.material())
	_stains()
	_cables()
	match kind:
		Under.SUPPLIES: _stock(SUPPLIES[_rng.randi() % SUPPLIES.size()])
		Under.PIPES: _leak()
		Under.CLUTTER:
			_stock(CLUTTER[_rng.randi() % CLUTTER.size()])
			_litter()


func _attach(title: String, mesh: Mesh, material: Material = null, pose := Transform3D.IDENTITY) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = title
	visual.mesh = mesh
	visual.material_override = material
	visual.transform = pose
	_visuals.add_child(visual, true)
	return visual


static func _steel() -> StandardMaterial3D:
	if _finish == null:
		_finish = STEEL.duplicate()
		_finish.albedo_color = Color.WHITE
		_finish.vertex_color_use_as_albedo = true
		_finish.vertex_color_is_srgb = true
	return _finish


## Hairline breaks across landings and walls, drawn just proud of the surface.
func _cracks() -> void:
	for landing in _room.landings:
		var area: Rect2 = landing.area.grow(-0.08)
		var center := area.get_center()
		var pose := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(center.x, landing.level + 0.004, center.y))
		for i in _rng.randi_range(0, 2):
			_crack(pose, Rect2(-area.size * 0.5, area.size), _rng.randf_range(0, TAU), _rng.randf_range(0.9, 2.4))
	for i in _rng.randi_range(2, 5):
		var panel := _wall()
		var pose: Transform3D = panel.pose
		_crack(pose.translated_local(Vector3(0, 0, 0.012)), panel.rect.grow(-0.15), _rng.randf_range(-0.9, 0.9) - PI * 0.5, _rng.randf_range(0.9, 2.6))


func _wall(tall := 0.0) -> Dictionary:
	var walls := _room.panels.filter(func(panel: Dictionary) -> bool:
		return panel.rect.size.x > 0.8 and panel.rect.size.y > 1.5 and panel.rect.end.y >= tall)
	return walls[_rng.randi() % walls.size()]


func _crack(pose: Transform3D, area: Rect2, heading: float, length: float, width := 0.011) -> void:
	var at := area.position + Vector2(_rng.randf(), _rng.randf()) * area.size
	_split(pose, area, at, heading, length, width)


func _split(pose: Transform3D, area: Rect2, at: Vector2, heading: float, length: float, width: float) -> void:
	var walked := 0.0
	var last := width
	while walked < length:
		var step := _rng.randf_range(0.05, 0.14)
		var turn := heading + _rng.randf_range(-0.75, 0.75)
		var next := at + Vector2.from_angle(turn) * step
		if not area.has_point(next): return
		walked += step
		var side := Vector2.from_angle(turn + PI * 0.5) * 0.5
		var thin := width * maxf(0.12, 1.0 - walked / length) * _rng.randf_range(0.7, 1.25)
		_damage.quad(_on(pose, at - side * last), _on(pose, at + side * last), _on(pose, next + side * thin), _on(pose, next - side * thin), pose.basis.z, CRACK)
		if width > 0.008 and _rng.randf() < 0.16:
			_split(pose, area, next, turn + (0.9 if _rng.randf() < 0.5 else -0.9), length * 0.35, width * 0.6)
		at = next
		last = thin


static func _on(pose: Transform3D, point: Vector2) -> Vector3:
	return pose * Vector3(point.x, point.y, 0)


## Concrete fallen from the ceiling of the recess, with its bars showing.
func _spalls() -> void:
	for soffit in _room.soffits:
		if _rng.randf() < 0.35: continue
		var radius := _rng.randf_range(0.22, 0.42)
		var reach: Vector2 = soffit.size * 0.5 - Vector2.ONE * (radius * 1.3 + 0.1)
		var middle := Vector3(_rng.randf_range(-reach.x, reach.x), _rng.randf_range(-reach.y, reach.y), 0.004)
		var pose: Transform3D = soffit.pose.translated_local(middle)
		var rim: Array[Vector2] = []
		var sides := 26
		for i in sides: rim.append(Vector2.from_angle(TAU * i / sides) * radius * _rng.randf_range(0.7, 1.2))
		var normal: Vector3 = pose.basis.z
		for i in sides:
			var a := rim[i]
			var b := rim[(i + 1) % sides]
			var hollow := _rng.randf_range(0.62, 0.8)
			var tint := CONCRETE.darkened(_rng.randf_range(0.52, 0.66))
			_damage.tri(_on(pose, Vector2.ZERO), _on(pose, a * hollow), _on(pose, b * hollow), normal, tint)
			_damage.quad(_on(pose, a * hollow), _on(pose, b * hollow), _on(pose, b), _on(pose, a), normal, tint.lightened(_rng.randf_range(0.04, 0.16)))
		for i in _rng.randi_range(2, 3):
			var x := (i - 1) * radius * 0.55 + _rng.randf_range(-0.03, 0.03)
			var half := radius * 0.7
			_damage.limb(pose * Vector3(x, -half, 0.004), pose * Vector3(x + 0.01, half, 0.012), 0.009, 0.009, OXIDE.darkened(0.25))


## Water works down from the ceiling and from the slabs built into the walls.
func _stains() -> void:
	var top := _room.clear_height
	for i in _rng.randi_range(2, 5):
		var panel := _wall(top - 0.01)
		_stain(panel, panel.rect.end.y, minf(2.4, panel.rect.size.y))
	for landing in _room.landings:
		if _rng.randf() < 0.5: continue
		var under_slab: float = landing.level - Stairs.SLAB
		var touching := _room.panels.filter(func(panel: Dictionary) -> bool:
			if panel.rect.position.y > under_slab - 0.9 or panel.rect.end.y < under_slab or panel.rect.size.x < 0.8: return false
			return landing.area.grow(0.05).has_point(_flat(panel, 0.5)))
		if touching.is_empty(): continue
		var panel: Dictionary = touching[_rng.randi() % touching.size()]
		_stain(panel, under_slab, minf(1.5, under_slab - panel.rect.position.y))


static func _flat(panel: Dictionary, along: float) -> Vector2:
	var point: Vector3 = panel.pose * Vector3(panel.rect.position.x + panel.rect.size.x * along, 0, 0)
	return Vector2(point.x, point.z)


func _stain(panel: Dictionary, from: float, longest: float) -> void:
	var mesh: Mesh = [RUST_RUN, RUST_RUN, DAMP, SEEP][_rng.randi() % 4]
	var size := Vector2(_rng.randf_range(0.45, 1.1), _rng.randf_range(0.7, maxf(0.75, longest)))
	size.x = minf(size.x, panel.rect.size.x - 0.1)
	var x := _rng.randf_range(panel.rect.position.x + size.x * 0.5, panel.rect.end.x - size.x * 0.5)
	var pose: Transform3D = panel.pose
	var stain := _attach("Stain", mesh, null, pose * Transform3D(Basis.IDENTITY.scaled(Vector3(size.x, size.y, 1)), Vector3(x, from - size.y * 0.5, _rng.randf_range(0.013, 0.018))))
	stain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Slack loops stay above head height on the upper floor and clear of its door. Broken ends hang only over
## the lower walkway.
func _cables() -> void:
	var top := _room.clear_height
	var half := _room.footprint * 0.5 - Vector2.ONE * 0.5
	var lamps: Array[Vector2] = []
	for lamp in _visuals.find_children("LampHousing*", "MeshInstance3D", false, false): lamps.append(Vector2(lamp.position.x, lamp.position.z))
	var doors: Array[AABB] = []
	for door in Rules.room_geometry(_room).doorways: doors.append(door.pose * door.volume(0.0))
	for i in _rng.randi_range(0, 3):
		var a := Vector2(_rng.randf_range(-half.x, half.x), _rng.randf_range(-half.y, half.y))
		var b := (a + Vector2.from_angle(_rng.randf_range(0, TAU)) * _rng.randf_range(0.9, 2.4)).clamp(-half, half)
		if lamps.any(func(lamp: Vector2) -> bool: return Geometry2D.get_closest_point_to_segment(lamp, a, b).distance_to(lamp) < 0.8): continue
		var sag := _rng.randf_range(0.2, 0.5)
		var space := AABB(Vector3(a.x, top - sag, a.y), Vector3.ZERO).expand(Vector3(b.x, top, b.y)).grow(0.05)
		if doors.any(func(door: AABB) -> bool: return door.intersects(space)): continue
		var cable := PropMesh.new()
		cable.wire(Vector3(a.x, top, a.y), Vector3(b.x, top, b.y), sag, 0.03, RUBBER, 10)
		for end in [a, b]: cable.block(Vector3(0.09, 0.03, 0.09), Vector3(end.x, top - 0.03, end.y), CAST)
		_attach("HangingCable", cable.commit(), _steel())
	for i in _rng.randi_range(0, 2):
		var at := _room.shaft.position + Vector2(_rng.randf(), _rng.randf()) * _room.shaft.size
		if lamps.any(func(lamp: Vector2) -> bool: return lamp.distance_to(at) < 0.8): continue
		var cable := PropMesh.new()
		var length := _rng.randf_range(0.35, 1.0) * (top - _room.shaft_low)
		var lean := Vector2.from_angle(_rng.randf_range(0, TAU)) * 0.16
		var previous := Vector3(at.x, top, at.y)
		for j in range(1, 13):
			var t := j / 12.0
			var sway := lean * sin(t * PI * 1.4) + lean.orthogonal() * sin(t * 7.0) * 0.12
			var next := Vector3(at.x + sway.x, top - length * t, at.y + sway.y)
			cable.beam(previous, next, 0.032, 0.032, RUBBER)
			previous = next
		for j in 4:
			cable.limb(previous, previous + Vector3(_rng.randf_range(-0.04, 0.04), -0.07, _rng.randf_range(-0.04, 0.04)), 0.004, 0.003, COPPER, 4)
		cable.block(Vector3(0.12, 0.05, 0.12), Vector3(at.x, top - 0.05, at.y), CAST)
		_attach("HangingCable", cable.commit(), _steel())


## Furniture against the back of the recess. The way out stays open.
func _stock(scenes: Array) -> void:
	var geometry := Rules.room_geometry(_room)
	# Batched structure has one mesh for the whole room, so only collision counts.
	geometry.obstacles.clear()
	for shape: CollisionShape3D in _room.get_node("Collision").find_children("*", "CollisionShape3D", true, false):
		var bounds: AABB = AABB(shape.shape.size * -0.5, shape.shape.size) if shape.shape is BoxShape3D else shape.shape.get_debug_mesh().get_aabb()
		geometry.obstacles.append((shape.transform * bounds).grow(-CONTACT * 0.2))
	var furnishings := _room.get_node("Furnishings") as Node3D
	for scene: PackedScene in scenes:
		var model := scene.instantiate() as StaticBody3D
		var data := Rules.data_for(model)
		var pose: Variant = _spot(data, geometry)
		if pose == null:
			model.free()
			continue
		model.name = "Piece_%02d_%s" % [furnishings.get_child_count(), model.name]
		model.transform = pose
		furnishings.add_child(model)
		geometry.obstacles.append(pose * data.bounds)
		geometry.obstacles.append_array(Rules.reserved_clearance(data, pose))


func _spot(data: PoiFurniturePlacement, geometry: Rules.RoomGeometry) -> Variant:
	var size := _room.bay_size
	if data.bounds.end.y > size.y - 0.1: return null
	var against := Rules.requires_wall(data)
	for attempt in 60:
		var turn := 0.0 if against else _rng.randf_range(-0.3, 0.3) + (PI * 0.5 if _rng.randf() < 0.3 else 0.0)
		var box := Transform3D(Basis(Vector3.UP, turn), Vector3.ZERO) * data.bounds
		if box.size.x > size.x - 0.04: continue
		# Early attempts stand at the back and later ones move out in front of them.
		var out := 0.015 if against else 0.03 + _rng.randf() * maxf(0.0, size.z - box.size.z) * attempt / 60.0
		var offset := Vector3(_rng.randf_range(0.02, size.x - box.size.x - 0.02) - box.position.x, -data.bounds.position.y, out - box.position.z)
		var pose := _room.bay * Transform3D(Basis(Vector3.UP, turn), offset)
		if Rules.placement_issues(data, pose, geometry, CONTACT, PENETRATION, FACING).is_empty(): return pose
	return null


## Cast mains on the back wall. One joint has been weeping for years.
func _leak() -> void:
	var size := _room.bay_size
	var pipes := PropMesh.new()
	var big := _rng.randf_range(0.085, 0.11)
	var small := _rng.randf_range(0.05, 0.065)
	var low := _rng.randf_range(0.38, 0.62)
	var high := low + _rng.randf_range(0.34, 0.5)
	var depth := 0.17
	var joints: Array[float] = [_rng.randf_range(0.22, 0.34) * size.x, _rng.randf_range(0.64, 0.78) * size.x]
	for line: Vector3 in [Vector3(low, big, 0), Vector3(high, small, 1)]:
		pipes.limb(_bay(0, line.x, depth), _bay(size.x, line.x, depth), line.y, line.y, PAINTED if line.z == 0 else CAST, 12)
		for x in joints:
			for side: float in [-0.028, 0.028]:
				pipes.limb(_bay(x + side - 0.02, line.x, depth), _bay(x + side + 0.02, line.x, depth), line.y + 0.035, line.y + 0.035, OXIDE if side > 0 else CAST, 12)
			pipes.beam(_bay(x + 0.22, line.x, 0), _bay(x + 0.22, line.x, depth), 0.05, 0.05, CAST)
	# A branch leaves through the slab overhead.
	var branch := joints[1] - 0.24
	pipes.limb(_bay(branch, low, depth), _bay(branch, size.y + 0.02, depth), small, small, CAST, 12)
	pipes.limb(_bay(branch, high + 0.16, depth), _bay(branch, high + 0.24, depth), small + 0.03, small + 0.03, OXIDE, 12)
	# Handwheel valve on the main.
	var hub := joints[0] + (joints[1] - joints[0]) * 0.36
	pipes.limb(_bay(hub - 0.1, low, depth), _bay(hub + 0.1, low, depth), big + 0.03, big + 0.03, CAST, 10)
	pipes.limb(_bay(hub, low, depth), _bay(hub, low, depth + 0.15), 0.018, 0.018, CAST)
	for i in 10:
		var a := Vector2.from_angle(TAU * i / 10.0) * 0.115
		var b := Vector2.from_angle(TAU * (i + 1) / 10.0) * 0.115
		pipes.limb(_bay(hub + a.x, low + a.y, depth + 0.14), _bay(hub + b.x, low + b.y, depth + 0.14), 0.012, 0.012, OXIDE)
		if i % 3 == 0: pipes.limb(_bay(hub, low, depth + 0.14), _bay(hub + a.x, low + a.y, depth + 0.14), 0.008, 0.008, OXIDE)
	_attach("LeakPipes", pipes.commit(), _steel())
	_room.add_solid(_room.bay * Transform3D(Basis.IDENTITY, Vector3(size.x * 0.5, (high + small) * 0.5, PIPE_DEPTH * 0.5)), Vector3(size.x, high + small, PIPE_DEPTH))
	var weep := joints[_rng.randi() % 2]
	var stain := _attach("Stain", RUST_RUN, null, _room.bay * Transform3D(Basis.IDENTITY.scaled(Vector3(0.5, high, 1)), Vector3(weep, high * 0.5, 0.014)))
	stain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_puddle(Vector2(weep, 0.42), Vector2(_rng.randf_range(0.6, 0.95), _rng.randf_range(0.45, 0.8)))
	_drip(_bay(weep, low - big - 0.035, depth))


func _bay(x: float, y: float, z: float) -> Vector3:
	return _room.bay * Vector3(x, y, z)


static func _wet() -> StandardMaterial3D:
	if _water == null:
		# Wet concrete darkens, then a second pass adds only the glint of a lamp.
		_water = StandardMaterial3D.new()
		_water.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_water.blend_mode = BaseMaterial3D.BLEND_MODE_MUL
		_water.vertex_color_use_as_albedo = true
		_water.disable_fog = true
		var sheen := StandardMaterial3D.new()
		sheen.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sheen.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		sheen.albedo_color = Color.BLACK
		sheen.vertex_color_use_as_albedo = true
		sheen.roughness = 0.12
		sheen.metallic_specular = 0.6
		sheen.disable_fog = true
		_water.next_pass = sheen
	return _water


## Visual only: a film of water that neither floods nor conducts.
func _puddle(center: Vector2, reach: Vector2) -> void:
	var film := PropMesh.new()
	var rim: Array[Vector2] = []
	for i in 20:
		var point := center + Vector2.from_angle(TAU * i / 20.0) * reach * _rng.randf_range(0.8, 1.15)
		rim.append(point.clamp(Vector2(0.01, 0.01), Vector2(_room.bay_size.x - 0.01, _room.bay_size.z)))
	var wet := Color(0.3, 0.32, 0.29, 1.0)
	var dry := Color(1.0, 1.0, 1.0, 0.0)
	for i in 20:
		var a := rim[i]
		var b := rim[(i + 1) % 20]
		var inner_a := center.lerp(a, 0.6)
		var inner_b := center.lerp(b, 0.6)
		film.tri(_bay(center.x, 0.006, center.y), _bay(inner_a.x, 0.006, inner_a.y), _bay(inner_b.x, 0.006, inner_b.y), Vector3.UP, wet)
		for corner: Array in [[inner_a, wet, inner_b, wet, b, dry], [inner_a, wet, b, dry, a, dry]]: _fade(film, corner)
	var visual := _attach("Seepage", film.commit(), _wet())
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## One triangle with a colour per corner, wound to face up.
func _fade(film: PropMesh, corner: Array) -> void:
	var order := [0, 2, 4] if (corner[4] - corner[0]).cross(corner[2] - corner[0]) < 0.0 else [0, 4, 2]
	for i: int in order:
		film.st.set_color(corner[i + 1])
		film.st.set_normal(Vector3.UP)
		film.st.add_vertex(_bay(corner[i].x, 0.006, corner[i].y))


func _drip(at: Vector3) -> void:
	var drops := CPUParticles3D.new()
	drops.name = "Drip"
	drops.mesh = DROP
	drops.amount = 1
	# The floor hides the rest of the fall, so the lifetime sets the pause between drops.
	drops.lifetime = _rng.randf_range(0.8, 1.6)
	drops.direction = Vector3.DOWN
	drops.spread = 0.0
	drops.gravity = Vector3.DOWN * 9.8
	drops.position = at
	drops.visibility_aabb = AABB(Vector3(-0.1, -1.2, -0.1), Vector3(0.2, 1.3, 0.2))
	_visuals.add_child(drops)


## Flat leftovers and broken concrete, low enough to step over.
func _litter() -> void:
	var size := _room.bay_size
	for item: Array in [[BLANKET, 0.04], [PANEL, 0.03]]:
		if _rng.randf() < 0.35: continue
		var mesh: Mesh = item[0]
		var reach := mesh.get_aabb().size.length() * 0.5
		var turned := Basis(Vector3.UP, _rng.randf_range(0, TAU))
		_attach("Litter", mesh, null, _room.bay * Transform3D(turned, Vector3(_rng.randf_range(reach, size.x - reach), item[1], _rng.randf_range(reach, size.z))))
	var pile := PropMesh.new()
	for i in _rng.randi_range(14, 30):
		var bulk := lerpf(0.02, 0.12, pow(_rng.randf(), 2.4))
		var spot := Vector3(_rng.randf_range(0.12, size.x - 0.12), bulk * 0.25, _rng.randf_range(0.12, size.z))
		var turned := Basis.from_euler(Vector3(_rng.randf_range(-0.25, 0.25), _rng.randf_range(0, TAU), _rng.randf_range(-0.25, 0.25)))
		pile.jagged(Vector3(bulk * 1.4, bulk * 0.6, bulk), _room.bay * Transform3D(turned, spot), CONCRETE.darkened(_rng.randf_range(0.1, 0.45)), _rng, 0.16)
	_attach("Rubble", pile.commit(), PropMesh.material())
