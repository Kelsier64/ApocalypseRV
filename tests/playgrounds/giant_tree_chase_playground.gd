extends Node3D
## The Slender Speaker hunting through real forest plans laid on flat ground:
## it weaves on patrol, and runs trees down once it sees someone.

const SCENARIOS := ["Dense forest", "Mixed forest", "Dense forest in the RV", "Patrol"]
const GIANT := preload("res://enemies/slender_speaker/slender_speaker.tscn")
const NOTES := {
	"Dense forest": "The giant stands 60 m behind you and attacks on sight. Run through the trees, break its line of sight, and listen for the trunks it knocks down.",
	"Mixed forest": "The same chase among the sparser trees of a mixed forest.",
	"Dense forest in the RV": "You start beside the RV with its engine running. Drive off through the trees while the giant hunts you.",
	"Patrol": "The giant patrols 90 m ahead and ignores you. Watch it weave between the trees, then turn off \"Giant ignores you\" to be hunted.",
}
## Seed 42 tiles, chosen for their planned tree counts.
const FOREST_SEED := 42
const DENSE_TILE := Vector2i(-36, 20)
const MIXED_TILE := Vector2i(40, 36)
const TILES := 3
const TILE_SIZE := 150.0
const HALF := TILES * TILE_SIZE * 0.5
## Fallen trees reopen the weaving map this long after the last one fell.
const REBAKE_SECONDS := 0.5

var controls := PlaygroundControls.new()
var scenario := ""
var chunk: ChunkGenerator
var planned: Array[Dictionary] = []
var giant: SlenderSpeaker
var player: CharacterBody3D
var rv: Chassis
## Navigation around the trunks, and over the ground they stand on.
var weave_map: RID
var charge_map: RID
var _weave_region: RID
var _charge_region: RID
var _baked_trees := 0
var _rebake_wait := 0.0
var _baking: NavigationMesh
var _bake_task := -1
var ignored := false

func _ready() -> void:
	get_window().title = "ApocalypseRV - Giant Tree Chase"
	scenario = PlaygroundControls.scenario(SCENARIOS[0])
	if scenario not in SCENARIOS: scenario = SCENARIOS[0]
	print("PLAYGROUND scenario=%s" % scenario)
	PlaygroundStage.flat_lot(self, Vector2.ONE * HALF * 2.0)
	var start := Vector3(0, 0, HALF - 100.0)
	await _plant(MIXED_TILE if scenario == "Mixed forest" else DENSE_TILE, start)
	weave_map = _map()
	charge_map = _map()
	_weave_region = _region(weave_map)
	_charge_region = _region(charge_map)
	NavigationServer3D.region_set_navigation_mesh(_weave_region, _bake(true))
	NavigationServer3D.region_set_navigation_mesh(_charge_region, _bake(false))
	if scenario == "Dense forest in the RV":
		rv = PlaygroundStage.parked_rv(self, start + Vector3.UP * 1.6)
		rv.set_engine_running(true)
	for i in Engine.physics_ticks_per_second: await get_tree().physics_frame
	player = PlaygroundStage.player(self, start + Vector3(-3.5 if rv != null else 0.0, 0.05, 0))
	giant = GIANT.instantiate()
	var patrol := scenario == "Patrol"
	giant.position = start + Vector3(0, 0.02, -90.0 if patrol else 60.0)
	WorldEntities.get_container(self).add_child(giant)
	giant.set_giant_navigation_map(weave_map)
	giant.set_charge_navigation_map(charge_map)
	giant.settings = giant.settings.duplicate()
	_set_ignored(patrol)
	add_child(controls)
	_build_controls()
	print("GIANT_CHASE_READY trees=%d" % planned.size())

func _set_ignored(on: bool) -> void:
	ignored = on
	giant.settings.sight_range = 0.0 if on else SlenderSpeakerSettings.new().sight_range

func _build_controls() -> void:
	controls.scenarios(SCENARIOS, scenario)
	controls.note(NOTES[scenario])
	controls.toggle("Giant ignores you", ignored, _set_ignored)
	controls.section("Trees")
	controls.toggle("Run trees down while hunting", true, func(on: bool): giant.set_charge_navigation_map(charge_map if on else RID()))
	controls.slider("Speed kept per tree", 0.0, 1.0, 0.05, giant.settings.tree_speed_retained, func(value: float): giant.settings.tree_speed_retained = value)
	controls.section("State")
	controls.readout("Giant", func(): return "%s, %.1f m/s" % [SlenderSpeaker.Phase.keys()[int(giant.phase)], giant.velocity.slide(Vector3.UP).length()])
	controls.readout("Distance", func(): return "%.0f m" % giant.global_position.distance_to(player.global_position))
	controls.readout("Trees down", func(): return "%d of %d" % [chunk.field.destroyed_trees.size(), planned.size()])

## Production tree plans, dropped onto the flat lot with their real spacing.
func _plant(tile: Vector2i, start: Vector3) -> void:
	chunk = ChunkGenerator.new()
	chunk.field = WorldField.new(FOREST_SEED)
	add_child(chunk)
	var corner := chunk.field.tiles.rect(tile, chunk.field.profile).merge(chunk.field.tiles.rect(tile + Vector2i.ONE * (TILES - 1), chunk.field.profile))
	var centre := Vector3(corner.get_center().x, 0, corner.get_center().y)
	for x in TILES:
		for z in TILES:
			for tree: Dictionary in chunk.field.trees(tile + Vector2i(x, z)):
				var shift: Vector3 = -centre - Vector3.UP * tree.point.y
				var moved := tree.duplicate()
				moved.point = tree.point + shift
				moved.pose = tree.pose.translated(shift)
				moved.trunk = tree.trunk.translated(shift)
				# Leave the player, the RV and the giant room to stand.
				if moved.point.distance_to(start) < 9.0 or moved.point.distance_to(start + Vector3(0, 0, 60)) < 4.0 or moved.point.distance_to(start - Vector3(0, 0, 90)) < 4.0: continue
				planned.append(moved)
	await ForestScenery.build_trees(chunk, planned, false)

func _map() -> RID:
	var map := NavigationServer3D.map_create()
	NavigationServer3D.map_set_up(map, Vector3.UP)
	NavigationServer3D.map_set_cell_size(map, 0.275)
	NavigationServer3D.map_set_active(map, true)
	return map

func _region(map: RID) -> RID:
	var region := NavigationServer3D.region_create()
	NavigationServer3D.region_set_map(region, map)
	return region

func _bake(with_trees: bool, in_background := false) -> NavigationMesh:
	var mesh := NavigationMesh.new()
	mesh.agent_height = SlenderSpeakerSpawns.HEIGHT
	mesh.agent_radius = SlenderSpeakerSpawns.RADIUS
	mesh.cell_size = 0.275
	mesh.cell_height = 0.25
	var source := NavigationMeshSourceGeometryData3D.new()
	source.add_faces(PackedVector3Array([Vector3(-HALF, 0, -HALF), Vector3(HALF, 0, -HALF), Vector3(HALF, 0, HALF), Vector3(-HALF, 0, -HALF), Vector3(HALF, 0, HALF), Vector3(-HALF, 0, HALF)]), Transform3D.IDENTITY)
	if with_trees:
		var box := BoxMesh.new()
		box.size = Vector3.ONE
		var arrays := box.get_mesh_arrays()
		_baked_trees = chunk.field.destroyed_trees.size()
		for i in planned.size():
			if not chunk.field.destroyed_trees.has(TreeImpact.forest_id(chunk.key, i)): source.add_mesh_array(arrays, planned[i].trunk)
	if in_background:
		_baking = mesh
		_bake_task = WorkerThreadPool.add_task(NavigationServer3D.bake_from_source_geometry_data.bind(mesh, source))
	else: NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	return mesh

func _physics_process(delta: float) -> void:
	if _baking != null:
		if WorkerThreadPool.is_task_completed(_bake_task): _publish_weave()
		return
	if giant == null or _baked_trees == chunk.field.destroyed_trees.size(): return
	_rebake_wait += delta
	if _rebake_wait < REBAKE_SECONDS: return
	_rebake_wait = 0.0
	_bake(true, true)

func _publish_weave() -> void:
	WorkerThreadPool.wait_for_task_completion(_bake_task)
	NavigationServer3D.region_set_navigation_mesh(_weave_region, _baking)
	_baking = null

func _exit_tree() -> void:
	# Leaving or restarting mid-bake frees what the bake thread still uses.
	if _baking != null: WorkerThreadPool.wait_for_task_completion(_bake_task)
	for rid in [_weave_region, _charge_region, weave_map, charge_map]:
		if rid.is_valid(): NavigationServer3D.free_rid(rid)
