extends SceneTree
## Test-only cold loading. Never writes a gameplay checkpoint.
const PREVIEW := preload("res://tests/playgrounds/grid_streaming_playground.tscn")
const Wait := preload("res://tests/support/test_wait.gd")
# B relief moved the two former parking points onto slopes. Keep their
# original tiles and the seam crossing, with the normal arrival tolerance.
const TARGETS := {"near": Vector2(652.15, -64.83), "seam": Vector2(-60035, -59998),
	"far": Vector2(-180069.8, -180055.7)}
var last := 0
var longest := 0
var peak := 0

func _init() -> void:
	run.call_deferred()

func tick() -> void:
	var now := Time.get_ticks_usec()
	longest = maxi(longest, now - last)
	last = now
	peak = maxi(peak, OS.get_static_memory_usage())

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not args[1].is_valid_filename() or (args[0] != "--fixtures" and not TARGETS.has(args[0])):
		push_error("Use scripts/benchmark-worldgen.py --mode open")
		quit(1)
		return
	var path := "res://.godot/worldgen-bench/%s/open-%%s.bin" % args[1]
	if args[0] == "--fixtures":
		quit(0 if fixtures(path) else 1)
		return
	seed(42)
	preload("res://scripts/worldgen_benchmark_display.gd").configure(self)
	# Keep the opening load resident in its own physics space, like a staged
	# load, without letting its collision or navigation satisfy the reader.
	var container := SubViewport.new()
	container.own_world_3d = true
	container.size = root.size
	container.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(container)
	var opening := PREVIEW.instantiate()
	container.add_child(opening)
	if not await Wait.until(self, func(): return opening.driving, 60000, true):
		push_error("Opening preview did not reach the driver seat")
		quit(1)
		return
	container.process_mode = Node.PROCESS_MODE_DISABLED
	await process_frame
	var initial := OS.get_static_memory_usage()
	var prior_peak := OS.get_static_memory_peak_usage()
	var start := Time.get_ticks_usec()
	last = start
	process_frame.connect(tick)
	var file := FileAccess.open(path % args[0], FileAccess.READ)
	if file == null:
		push_error("Missing open-world fixture")
		quit(1)
		return
	var data: Dictionary = file.get_var()
	file.close()
	var stage := PREVIEW.instantiate()
	stage.fixture = data
	root.add_child(stage)
	current_scene = stage
	var ok := await Wait.until(self, func(): return stage.driving and stage.window_ready(), 60000, true)
	tick()
	process_frame.disconnect(tick)
	var elapsed := (last - start) / 1000.0
	if not ok or not matches(stage, TARGETS[args[0]]):
		push_error("Open-world reader failed to restore the expected terrain, vehicle and driver")
		quit(1)
		return
	var at: Vector3 = stage.rv.global_position
	print("OPEN_RESULT x=%.3f z=%.3f elapsed_ms=%.2f max_frame_ms=%.2f peak_static_mib=%.2f initial_static_mib=%.2f high_water_mib=%.2f prior_high_water_mib=%.2f peak_regions=%d" % [
		at.x, at.z, elapsed, longest / 1000.0, peak / 1048576.0, initial / 1048576.0,
		OS.get_static_memory_peak_usage() / 1048576.0, prior_peak / 1048576.0, stage.stream.field.regions.peak_count])
	quit()

func matches(stage: Node, target: Vector2) -> bool:
	var stream := stage.stream as OpenWorldGenerator
	var rv := stage.rv as Chassis
	var player := stage.driver as CharacterBody3D
	var profile := stream.profile as OpenWorldProfile
	if profile == null or not stream.layout.square or stream.world_seed != 42 or not stream.field is OpenWorldField: return false
	if not (stream.field.profile == profile and profile.region_size == stage.fixture.region_size
		and profile.relay_group_side == stage.fixture.relay_group_side and profile.trunk_share == stage.fixture.trunk_share
		and profile.wilderness_share == stage.fixture.wilderness_share): return false
	var at := rv.global_position
	print("OPEN_ARRIVAL target=", target, " rv=", at, " driver=", player.global_position,
		" control=", rv.is_player_driving, " locked=", rv.driver_controls_locked(), " engine=", rv.energy.engine_running,
		" fuel=", rv.current_fuel / rv.max_fuel, " power=", rv.current_power / rv.max_power, " seat=", player.seated_in)
	return (Vector2(at.x, at.z).distance_to(target) < 0.5 and at.distance_to(player.global_position) < 6.0
		and rv.is_player_driving and not rv.driver_controls_locked() and not player.is_gameplay_input_blocked()
		and rv.energy.engine_running and absf(rv.current_fuel / rv.max_fuel - stage.fixture.fuel) < 0.01
		and absf(rv.current_power / rv.max_power - stage.fixture.power) < 0.01
		and player.seated_in == rv.get_node("DriverSeat") and stream.player == player)

func fixtures(path: String) -> bool:
	var profile := OpenWorldProfile.new()
	for name in TARGETS:
		var file := FileAccess.open(path % name, FileAccess.WRITE)
		if file == null: return false
		file.store_var({"seed": 42, "position": TARGETS[name], "fuel": 0.75, "power": 0.80,
			"region_size": profile.region_size, "relay_group_side": profile.relay_group_side,
			"wilderness_share": profile.wilderness_share, "trunk_share": profile.trunk_share})
		file.close()
	# Isolate the actual Godot allocator delta for two saturated caches:
	# active field plus the single streaming worker. No scene is loaded.
	var main := OpenWorldField.new(42, profile)
	var worker := OpenWorldField.new(42, profile)
	var before := OS.get_static_memory_usage()
	var high := before
	for i in RegionPlanner.CACHE_LIMIT * 3:
		main.locations.plan(Vector2i(i, -i))
		worker.locations.plan(Vector2i(-i, i))
		high = maxi(high, OS.get_static_memory_usage())
	print("OPEN_FIXTURES peak_entries=%d cache_peak_bytes=%d" % [main.regions.peak_count + worker.regions.peak_count, high - before])
	return high > before and high - before < 32 * 1024 * 1024
