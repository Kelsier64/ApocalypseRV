class_name TubeRun
extends Node3D
## Lays the pneumatic tube kit along square corners and sends goods through it.

const KIT := preload("res://assets/models/dispatch_network/pneumatic_tube.glb")
const STUCK := preload("res://props/gas_can.tscn")
const BEND := 0.5 ## Radius of the elbow piece.
const RADIUS := 0.3 ## At the joints.
const BORE := 0.215 ## Room for goods inside the glass.
const CEILING := 0.34 ## From the hanger's centre to its ceiling plate.

var goods: Node3D
var goods_half := 0.0
## Small goods tumble end over end; long ones only roll.
var tumbles := false
var length := 0.0
var _meshes: Dictionary[StringName, Mesh] = {}
## Straights as [start distance, length, from, direction]; bends as [start distance, length, from, direction, next direction].
var _spans: Array[Array] = []
var _windows: Array[Vector2] = []


## Corners in local space. `kinds` names each leg: "steel", "glass" or "broken".
func lay(corners: PackedVector3Array, kinds: PackedStringArray, ceiling: float) -> void:
	var kit := KIT.instantiate()
	for part: MeshInstance3D in kit.find_children("*", "MeshInstance3D"): _meshes[part.name] = part.mesh
	kit.free()
	for leg in kinds.size():
		var way := corners[leg].direction_to(corners[leg + 1])
		var from := corners[leg] + (way * BEND if leg > 0 else Vector3.ZERO)
		var last := leg == kinds.size() - 1
		var to := corners[leg + 1] - (Vector3.ZERO if last else way * BEND)
		_leg(from, way, from.distance_to(to), kinds[leg], ceiling)
		if last: break
		var next := corners[leg + 1].direction_to(corners[leg + 2])
		_piece(&"Elbow", Transform3D(Basis.looking_at(way, next), to))
		_piece(&"Joint", Transform3D(_along(next), to + (way + next) * BEND))
		_spans.append([length, BEND * PI * 0.5, to, way, next])
		length += BEND * PI * 0.5


## Puts an item in the tube. Anything wider than the bore shrinks to fit it.
func load_goods(scene: PackedScene) -> void:
	if goods: goods.free()
	goods = fit(scene)
	goods_half = goods.get_meta(&"half")
	tumbles = goods.get_meta(&"tumbles")
	goods.visible = false
	add_child(goods)


## The meshes of an item, centred on the origin with its slimmest section across Z.
static func fit(scene: PackedScene) -> Node3D:
	var item: Node3D = scene.instantiate()
	var shown := Node3D.new()
	var turned := Node3D.new()
	shown.add_child(turned)
	var points := PackedVector3Array()
	for source: MeshInstance3D in item.find_children("*", "MeshInstance3D", true, false):
		if source.mesh == null: continue
		var pose := Transform3D.IDENTITY
		var visible_part := true # Props keep hidden stand-in meshes.
		var step: Node = source
		while step != item:
			if step is Node3D:
				pose = step.transform * pose
				visible_part = visible_part and step.visible
			step = step.get_parent()
		if not visible_part: continue
		var copy := MeshInstance3D.new()
		copy.mesh = source.mesh
		copy.material_override = source.material_override
		for i in source.get_surface_override_material_count():
			copy.set_surface_override_material(i, source.get_surface_override_material(i))
		copy.transform = pose
		turned.add_child(copy)
		points.append_array(pose * source.mesh.get_faces())
	item.free()
	var box := AABB(points[0], Vector3.ZERO)
	for point in points: box = box.expand(point)
	var radii := Vector3.ZERO # Around each axis.
	var sphere := 0.0
	for point in points:
		var off := point - box.get_center()
		radii = radii.max(Vector3(Vector2(off.y, off.z).length(), Vector2(off.x, off.z).length(), Vector2(off.x, off.y).length()))
		sphere = maxf(sphere, off.length())
	var axis := radii.min_axis_index()
	var size := minf(1.0, BORE / radii[axis])
	var turn: Basis = [Basis(Vector3.UP, PI * 0.5), Basis(Vector3.RIGHT, PI * 0.5), Basis.IDENTITY][axis]
	turned.transform = Transform3D(turn * Basis.from_scale(Vector3.ONE * size), turn * -box.get_center() * size)
	shown.set_meta(&"half", box.size[axis] * size * 0.5)
	shown.set_meta(&"tumbles", sphere * size < BORE)
	return shown


## Shows the goods at a distance along the tube, only where glass uncovers them.
func carry(distance: float) -> void:
	var reach := BORE if tumbles else goods_half
	goods.visible = _windows.any(func(window: Vector2) -> bool:
		return distance > window.x - reach and distance < window.y + reach)
	goods.transform = at(distance) * Transform3D(Basis(Vector3.BACK, distance * 1.3) * Basis(Vector3.RIGHT, distance * 2.1 if tumbles else 0.0), Vector3.ZERO)


func at(distance: float) -> Transform3D:
	for span in _spans:
		var along: float = distance - span[0]
		if along > span[1] and span != _spans.back(): continue
		if span.size() == 4: return Transform3D(_along(span[3]), span[2] + span[3] * along)
		var turn: float = along / BEND
		var way: Vector3 = span[3] * cos(turn) + span[4] * sin(turn)
		return Transform3D(_along(way), span[2] + BEND * (span[3] * sin(turn) + span[4] * (1.0 - cos(turn))))
	return Transform3D.IDENTITY


func _leg(from: Vector3, way: Vector3, span: float, kind: String, ceiling: float) -> void:
	var parts: Array[Array] = [] # Piece name and length.
	match kind:
		"glass" when span < 1.4: parts = [[&"Glass", span - 0.36], [&"Barrel", 0.36]]
		"glass": parts = [[&"Barrel", (span - 1.0) * 0.5], [&"Glass", 1.0], [&"Barrel", (span - 1.0) * 0.5]]
		"broken": parts = [[&"Barrel", (span - 1.9) * 0.5], [&"Broken", 1.9], [&"Barrel", (span - 1.9) * 0.5]]
		_:
			var count := maxi(1, roundi(span))
			for i in count: parts.append([&"Barrel", span / count])
	var basis := _along(way)
	var travel := 0.0
	for part in parts:
		var size: float = part[1]
		var start := from + way * travel
		if part[0] == &"Broken": _break(start, way, size)
		else: _piece(part[0], Transform3D(basis.scaled_local(Vector3(1, 1, size)), start))
		if part[0] == &"Glass": _windows.append(Vector2(length + travel, length + travel + size))
		elif part[0] == &"Barrel" and size > 0.3 and is_zero_approx(way.y) and ceiling - from.y < CEILING + 0.05:
			_piece(&"Hanger", Transform3D(basis, start + way * size * 0.5))
		travel += size
		_piece(&"Joint", Transform3D(basis, from + way * travel))
	_spans.append([length, span, from, way])
	length += span


## Two torn ends, the far one sagging, with an undelivered item stuck in the near one.
func _break(start: Vector3, way: Vector3, size: float) -> void:
	var basis := _along(way)
	_piece(&"Broken", Transform3D(basis, start))
	var sag := Basis(basis.x, deg_to_rad(9.0))
	_piece(&"Broken", Transform3D(sag * _along(-way), start + way * size))
	var stuck := fit(STUCK)
	stuck.transform = Transform3D(Basis(basis.x, deg_to_rad(-9.0)) * basis * Basis(Vector3.BACK, 0.7), start + way * 0.62 + Vector3.DOWN * 0.03)
	add_child(stuck)


func _along(way: Vector3) -> Basis:
	return Basis.looking_at(way, Vector3.RIGHT if absf(way.y) > 0.9 else Vector3.UP)


func _piece(part: StringName, pose: Transform3D) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = _meshes[part]
	piece.transform = pose
	add_child(piece)
	return piece
