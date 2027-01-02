extends Node3D
class_name StationDoor
## A steel door a person can shut: one leaf or two, pushed open from either side.
## Shut, it stops people, monsters, light and whatever they can see.
## The origin is the middle of the threshold; the leaves turn about its edges.
const OPEN := preload("res://assets/audio/events/actions/poi_door_open.tres")
const TIME := 0.7
const SWING := 1.66 ## Radians; a little past square, clear of the doorway.
const SWING_ALONE := 1.5 ## A single leaf opens inside a passage as wide as itself.
const THICK := 0.09
const TUCK := 0.012 ## The leaf reaches this far into its frame, so no light gets past.
var size := StationLayout.DOOR
var open := false
var _pivots: Array[Node3D] = []
var _turn := 0.0
var _motion: Tween

## `finish` maps a material index of MegashelterKit to a material.
func setup(opening: Vector2, finish: Callable, ajar := false) -> void:
	size = opening
	var two := opening.x > 2.0
	for side: float in ([-1.0, 1.0] if two else [-1.0]):
		var pivot := Node3D.new()
		pivot.position.x = side * opening.x * 0.5
		pivot.set_meta(&"side", side)
		add_child(pivot)
		_pivots.append(pivot)
		var wide := opening.x * (0.5 if two else 1.0)
		var body := RelayControl.new()
		body.name = "Leaf"
		body.set_meta("navigation_movable", true)
		body.used = use
		body.hint = func(_player: Node3D) -> String: return "Close door" if open else "Open door"
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(wide - 0.01, opening.y - 0.06, THICK)
		shape.shape = box
		shape.position = Vector3(-side * wide * 0.5, opening.y * 0.5, 0)
		body.add_child(shape)
		pivot.add_child(body)
		_model(pivot, wide, -side, finish)
	if ajar:
		open = true
		_apply(_swing())

func _swing() -> float:
	return SWING if _pivots.size() > 1 else SWING_ALONE

func _model(pivot: Node3D, wide: float, way: float, finish: Callable) -> void:
	var batches := {1: MegashelterKit.Batch.new(), 2: MegashelterKit.Batch.new()}
	for batch: MegashelterKit.Batch in batches.values(): batch.set_appearance(str(name).hash(), size.y)
	var put := func(at: Vector3, extent: Vector3, material: int, bevel := 0.0, shape := "box") -> void:
		batches[material].add_piece(Transform3D.IDENTITY, {"center": Vector3(at.x * way, at.y, at.z), "size": extent, "material": material, "shade": 0.92, "shape": "bevel" if bevel > 0.0 else shape, "bevel": bevel, "steel_corrosion": 0.35, "axis": 1})
	var high := size.y
	var broad := wide + TUCK * (1.0 if size.x > 2.0 else 2.0)
	# Broad flat faces: the ink of the scene filter breaks up on shallow panels.
	put.call(Vector3(broad * 0.5 - TUCK, high * 0.5, 0), Vector3(broad, high + TUCK * 2.0, THICK), 1)
	for face: float in [-1.0, 1.0]:
		var z := face * (THICK * 0.5 + 0.015)
		put.call(Vector3(wide * 0.5, 0.15, z), Vector3(wide - 0.16, 0.22, 0.05), 2)
		if size.x > 2.0 and way > 0.0: put.call(Vector3(wide, high * 0.5, z), Vector3(0.07, high - 0.06, 0.05), 2) # Covers the gap between the leaves.
		put.call(Vector3(wide - 0.13, high * 0.43, z + face * 0.06), Vector3(0.05, 0.42, 0.05), 2, 0.012)
		for y: float in [-0.16, 0.16]: put.call(Vector3(wide - 0.13, high * 0.43 + y, z + face * 0.03), Vector3(0.05, 0.05, 0.08), 2)
	for y: float in [0.14, 0.5, 0.86]: put.call(Vector3(0, high * y, 0), Vector3(0.09, 0.26, 0.13), 2, 0.0, "cylinder")
	for index: int in batches:
		var visual := MeshInstance3D.new()
		visual.mesh = batches[index].mesh()
		visual.material_override = finish.call(index)
		pivot.add_child(visual)

func use(player: Node3D) -> void:
	if _motion != null and _motion.is_running(): return
	open = not open
	# Pushed: away from the player, whichever side they stand on.
	var goal := 0.0
	if open: goal = _swing() * (-1.0 if to_local(player.global_position).z > 0.0 else 1.0)
	get_node("/root/Sfx").play(OPEN, self, Vector3(0, 1.2, 0))
	_motion = create_tween()
	_motion.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_motion.tween_method(_apply, _turn, goal, TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _apply(turn: float) -> void:
	_turn = turn
	for pivot in _pivots: pivot.rotation.y = -turn * -float(pivot.get_meta(&"side"))
