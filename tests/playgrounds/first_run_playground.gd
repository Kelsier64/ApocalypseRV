extends "res://world/main_world.gd"
## The real game from the opening shelter with a fixed seed, to judge a whole run instead of one step.
## Nothing is staged after departure: roads, stations, quota, weather and monsters are the game's own.
const FULL := "From the start"
const READY := "RV ready to leave" ## Tutorial skipped, no faults, full tank; the warehouse supplies stay.
const SEED := 42

var network: DispatchNetwork


func _enter_tree() -> void:
	var world_seed := SEED
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="): world_seed = arg.trim_prefix("--seed=").to_int()
	# A lost run hands over to the next unit, which gets a new world as in the game.
	if DispatchNetwork.unit == Engine.get_meta(&"first_run_unit", DispatchNetwork.unit): $WorldGenerator.world_seed = world_seed
	if not Engine.has_meta(&"first_run_unit"): Engine.set_meta(&"first_run_unit", DispatchNetwork.unit)
	super._enter_tree()


func _ready() -> void:
	var ready := PlaygroundControls.scenario(FULL) == READY
	if ready: $StartRun/Tutorial.workshop.configured = true # Keeps the lesson from breaking the RV.
	super._ready()
	get_window().title = "ApocalypseRV - First Run"
	network = $DispatchNetwork
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.note("The real game from the shelter to the second station. Nothing here changes the world after departure.")
	controls.scenarios([FULL, READY], PlaygroundControls.scenario(FULL))
	controls.section("Progress")
	controls.readout("World seed", func() -> String: return str($WorldGenerator.world_seed))
	controls.readout("Stations repaired or supplied", func() -> String: return str(network.dispatch.quota.served()) if network.dispatch != null else "0")
	controls.readout("Quota", network.quota_text)
	controls.readout("Nearest station", _nearest)
	if not await wait_for_play(): return
	if ready:
		var rv: Chassis = $NewRv/Chassis
		rv.add_fuel(rv.max_fuel)
		rv.current_power = rv.max_power
		if not $StartRun/Tutorial.skip_tutorial(): push_error("FAIL: the tutorial could not be skipped")
	print("FIRST_RUN_READY seed=", $WorldGenerator.world_seed, " scenario=", PlaygroundControls.scenario(FULL))


func _nearest() -> String:
	if network.list.is_empty(): return "none yet"
	var row: Dictionary = network.list[0]
	return "%s  %.1f km" % [row.code, row.distance / 1000.0]
