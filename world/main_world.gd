extends "res://world/world_base.gd"
## Production world keeps the shared checkpoint/readiness contract.
var opening: OpeningRun
var fresh_start := true
var _initial_placement_done := false

func _enter_tree() -> void:
	super._enter_tree()
	# Checkpoint commit reparents this prepared world and re-enters the tree.
	# Initial placement belongs only to the first entry, never to a transfer.
	if _initial_placement_done: return
	_initial_placement_done = true
	var generator := get_node("WorldGenerator")
	fresh_start = not generator.restoring_entities or Coop.guest()
	if not fresh_start: return
	if not generator.profile.validation_error().is_empty(): return
	generator.resolve_seed()
	var field := WorldField.new(generator.world_seed, generator.profile)
	var site := field.opening
	if generator.profile.opening_shelter_id() == "starting_shelter":
		$Player.transform = site.building * Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(-4, 1.5, -1))
		$NewRv.transform = site.building * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 1.8, -1))
		return
	var home: SitePlan = site.plan
	var park := Vector3(home.parking.x, home.building.origin.y + 1.8, home.parking.y)
	var facing := -Vector3(home.front.x, 0, home.front.y)
	$NewRv.transform = Transform3D(Basis.looking_at(facing), park)
	$NewRv/Chassis.starter_kits = false
	$Player.transform = Transform3D(Basis.looking_at(facing), park + facing.cross(Vector3.UP) * 5.0)
	if Coop.active(): Coop.session.gather()
	if not generator.gradual_opening: ready_for_play.connect(wake, CONNECT_ONE_SHOT)

func wake() -> void:
	if Coop.guest():
		if $WorldGenerator.profile.opening_shelter_id() == "relay": Coop.session.settle_in_cabin()
		return
	if fresh_start and $WorldGenerator.profile.opening_shelter_id() == "relay":
		$Player.recovery.wake_on_bed($NewRv/Chassis, false)
		opening.wake()

func _ready() -> void:
	super._ready()
	if not restore_result.ok: return
	if Coop.active():
		var changes := OutdoorChanges.new()
		changes.name = "OutdoorChanges"
		add_child(changes)
	get_node("StartRun").apply_actor_state()
	if $WorldGenerator.profile.opening_shelter_id() == "relay" and not Coop.guest():
		opening = OpeningRun.new()
		opening.name = "Opening"
		add_child(opening)
		opening.setup(self, fresh_start)

func _terrain_ready(generator: Node) -> bool:
	if not super._terrain_ready(generator): return false
	for entry in generator.active_chunks:
		if not entry.node.navigation_ready: return false
	return true
