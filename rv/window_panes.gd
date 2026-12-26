class_name RVWindowPanes
extends RefCounted
## The real glass of an RV and what a person outside can reach at each pane. The list is read
## from the panels that are fitted now, so it follows damage, rebuilding and door swaps.

const GLASS := preload("res://rv/visuals/glass.tres")
## Badly cracked glass counts as broken.
const MIN_HEALTH_SHARE := 0.5
## Clear glass kept around a face or a palm, for the window seals.
const MARGIN := 0.04
## Trim that stands this far out from the glass is in the way of a hand.
const TRIM_DEPTH := 0.16
## Where the feet are looked for, out from the glass: against the wall and one short step back.
const FOOT_DISTANCES := [0.22, 0.36]
const PROBE_DEPTH := 4.0
const MAX_GROUND_SLOPE := deg_to_rad(40.0)
const WADING_DEPTH := 0.3
const BODY_RADIUS := 0.2
const BODY_DISTANCE := 0.45

## One sheet of glass. `frame` is glass-local: the origin is the centre of the outer face,
## +Y is up and +Z points into the cabin.
class Pane:
	var id := ""
	var glass: MeshInstance3D
	var panel: RVStructurePanel
	var leaf := -1
	var frame := Transform3D.IDENTITY
	var size := Vector2.ZERO
	var trim: Array[Rect2] = []

	func pose() -> Transform3D:
		return glass.global_transform * frame

	## Room for a rectangle centred at `at`, clear of the frame, wipers and pillars.
	func fits(at: Vector2, half: Vector2) -> bool:
		var limit := size * 0.5 - half - Vector2.ONE * MARGIN
		if absf(at.x) > limit.x or absf(at.y) > limit.y: return false
		var wanted := Rect2(at - half, half * 2.0)
		for piece in trim:
			if piece.intersects(wanted): return false
		return true

	func intact() -> bool:
		if not is_instance_valid(glass) or not is_instance_valid(panel) or not panel.is_inside_tree(): return false
		if not panel.can_operate() or panel.current_health < panel.max_health * MIN_HEALTH_SHARE: return false
		return leaf < 0 or panel.boarding_leaf_closed(leaf)

static func all(rv: Node3D) -> Array[Pane]:
	var panes: Array[Pane] = []
	var slots := rv.get_node_or_null("StructureSlots") as RVStructureSlots
	if slots == null: return panes
	for slot in RVStructureSlots.layout():
		if slot.kind == "roof": continue
		var panel := slots.occupant(slot.id)
		if panel == null: continue
		var outward := signf((panel.basis * Vector3.BACK).dot(Vector3(panel.position.x, 0.0, panel.position.z)))
		var meshes := panel.find_children("*", "MeshInstance3D", true, false)
		for mesh: MeshInstance3D in meshes:
			if not mesh.mesh is BoxMesh or mesh.mesh.surface_get_material(0) != GLASS: continue
			var box: Vector3 = mesh.mesh.size
			var pane := Pane.new()
			pane.id = "%s/%s" % [slot.id, panel.get_path_to(mesh)]
			pane.glass = mesh
			pane.panel = panel
			pane.size = Vector2(box.x, box.y)
			var inward := Vector3(0.0, 0.0, -outward)
			pane.frame = Transform3D(Basis(Vector3.UP.cross(inward), Vector3.UP, inward), Vector3(0.0, 0.0, outward * box.z * 0.5))
			var parent := str(mesh.get_parent().name)
			if parent.begins_with("Leaf"): pane.leaf = parent.trim_prefix("Leaf").to_int()
			var to_pane := pane.pose().affine_inverse()
			for other: MeshInstance3D in meshes:
				# Handprints hang on the glass and are not in anyone's way.
				if other == mesh or other.mesh == null or mesh.is_ancestor_of(other): continue
				var bounds: AABB = to_pane * other.global_transform * other.mesh.get_aabb()
				if bounds.position.z > 0.0 or bounds.end.z < -TRIM_DEPTH: continue
				var cover := Rect2(Vector2(bounds.position.x, bounds.position.y), Vector2(bounds.size.x, bounds.size.y))
				var overlap := cover.intersection(Rect2(-pane.size * 0.5, pane.size))
				if not overlap.has_area(): continue
				# A window seal rings the pane; its bounds cover glass that is clear.
				if overlap.size.x > pane.size.x * 0.4 and overlap.size.y > pane.size.y * 0.4: continue
				pane.trim.append(cover)
			panes.append(pane)
	return panes

## A gap in the same wall would show the body beside the glass. From inside the cabin an
## opening only looks out past its own wall, so the other walls do not matter.
static func wall_closed(rv: Node3D, panel: RVStructurePanel) -> bool:
	var slots := rv.get_node_or_null("StructureSlots") as RVStructureSlots
	if slots == null or not is_instance_valid(panel): return false
	var side := panel.mount_slot.get_slice("_", 0)
	for slot in RVStructureSlots.layout():
		if slot.id.get_slice("_", 0) != side: continue
		var part := slots.occupant(slot.id)
		if part == null: return false
		if part is RVDoor:
			for index in part.angles.size():
				if not part.boarding_leaf_closed(index): return false
	return true

## Height of the surface a person at `x` would stand on, in the pane's frame, or NAN. It is
## whatever is really there: terrain, road, or a ledge of the vehicle such as the side ladder.
static func footing(rv: Node3D, pane: Pane, x: float, player: CollisionObject3D, water_level: Callable) -> float:
	var pose := pane.pose()
	var space := rv.get_world_3d().direct_space_state
	var from_height := -pane.size.y * 0.5 - 0.05
	var best := NAN
	var support: CollisionObject3D
	var excluded: Array[RID] = []
	if is_instance_valid(player): excluded.append(player.get_rid())
	for distance: float in FOOT_DISTANCES:
		var from := pose * Vector3(x, from_height, -distance)
		var query := PhysicsRayQueryParameters3D.create(from, from - pose.basis.y.normalized() * PROBE_DEPTH, 1, excluded)
		query.hit_from_inside = true
		var hit := space.intersect_ray(query)
		if hit.is_empty() or hit.collider is CharacterBody3D: continue
		if hit.normal.angle_to(Vector3.UP) > MAX_GROUND_SLOPE: continue
		if water_level.call(hit.position) > hit.position.y + WADING_DEPTH: continue
		var height: float = (pose.affine_inverse() * hit.position).y
		if is_nan(best) or height > best:
			best = height
			support = hit.collider as CollisionObject3D
	if is_nan(best): return NAN
	# The body needs the space too: walls, trees, rocks and mounted equipment all count.
	if rv is CollisionObject3D: excluded.append(rv.get_rid())
	if support != null: excluded.append(support.get_rid())
	for panel in rv.get_children():
		if panel is RVStructurePanel: excluded.append(panel.get_rid())
	var capsule := CapsuleShape3D.new()
	capsule.radius = BODY_RADIUS
	capsule.height = 1.1
	var room := PhysicsShapeQueryParameters3D.new()
	room.shape = capsule
	room.transform = Transform3D(pose.basis.orthonormalized(), pose * Vector3(x, best + 0.95, -BODY_DISTANCE))
	room.collision_mask = 1
	room.exclude = excluded
	return best if space.intersect_shape(room, 1).is_empty() else NAN
