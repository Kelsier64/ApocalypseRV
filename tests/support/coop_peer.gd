extends RefCounted
## One machine of a co-op test. The test process is the host and starts guests as further headless processes of itself.
## Every link runs through a relay that holds packets back, because one computer talking to itself has no delay.
const WAIT := preload("res://tests/support/test_wait.gd")

var tree: SceneTree
var world: Node3D
var meeting: CoopTestMeeting
var session: CoopSession
var option := {}
var guests: Array[int] = []
var failures: Array[String] = []

func _init(owner: SceneTree) -> void:
	tree = owner
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("coop-test:"):
			for pair in argument.trim_prefix("coop-test:").split(",", false): option[pair.get_slice("=", 0)] = pair.get_slice("=", 1)

func is_guest() -> bool: return option.has("guest")

func check(ok: bool, note: String) -> void:
	if not ok: failures.append(("guest %s: " % option.guest if is_guest() else "") + note)

## Starts the guests and a run with this seed, and returns once everyone is awake in it.
func begin(script: String, count: int, world_seed: int, port: int) -> bool:
	meeting = CoopTestMeeting.new()
	meeting.name = "CoopMeeting"
	tree.root.add_child(meeting)
	Engine.max_fps = 60 # Real time on both sides, whatever the runner asked for.
	if is_guest():
		session = CoopSession.open(false, "127.0.0.1", int(option.port))
	else:
		# Several checkouts of this project may run the same test at once.
		port += absi(hash(ProjectSettings.globalize_path("res://"))) % 300 * 100
		session = CoopSession.open(true, "", port)
		if session == null: return false
		for index in count:
			var relay := port + 1 + index
			_relay(relay, port)
			guests.append(OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--log-file", ProjectSettings.globalize_path("res://.godot/coop-guest-%d.log" % index),
				"--script", script, "--", "coop-test:guest=%d,port=%d" % [index, relay]]))
		if not await WAIT.until(tree, func() -> bool: return session.roster.size() == count + 1, 60000):
			check(false, "every guest joins")
			return false
	# The title screen starts every real run, so it starts this one.
	var title: Node = load("res://title/title_screen.tscn").instantiate()
	title.world_seed = world_seed
	title.started.connect(func(made: Node) -> void: world = made)
	tree.root.add_child(title)
	tree.current_scene = title
	if not is_guest(): title.start()
	if not await WAIT.until(tree, func() -> bool: return world != null, 240000): return false
	return true

var _relays: Array[CoopTestRelay] = []
func _relay(port: int, target: int) -> void:
	var relay := CoopTestRelay.new(port, target)
	relay.half_trip_ms = int(option.get("half", 40))
	_relays.append(relay)

func me() -> CharacterBody3D: return session.player_of(session.id)

func rv() -> Chassis: return session.bodies.rv()

func seconds(duration: float) -> void:
	var until := Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < until: await tree.physics_frame

## Both sides meet at a named point before going on.
func meet(title: String, timeout_ms := 60000) -> bool:
	meeting.arrive(title)
	var all := session.roster.size()
	var met := await WAIT.until(tree, func() -> bool: return meeting.count(title) >= all, timeout_ms)
	check(met, "everyone reaches '%s'" % title)
	return met

func wait_for(predicate: Callable, note: String, timeout_ms := 5000) -> bool:
	var ok := await WAIT.until(tree, predicate, timeout_ms, true)
	check(ok, note)
	return ok

## Guests hand their failures to the host, which reports for everyone.
func finish(pass_line: String) -> void:
	if is_guest():
		if meeting != null: meeting.report(failures)
		await seconds(1.0)
	else:
		if meeting != null: await WAIT.until(tree, func() -> bool: return meeting.reports >= guests.size(), 20000)
		check(meeting != null and meeting.reports >= guests.size(), "every guest reports back")
		if meeting != null: failures.append_array(meeting.failures)
		for failure in failures: push_error("FAIL: " + failure)
		if failures.is_empty(): print("PASS: " + pass_line)
	for relay in _relays: relay.stop()
	if is_instance_valid(session): session.free()
	for pid in guests:
		if OS.is_process_running(pid): OS.kill(pid)
	tree.quit(0 if failures.is_empty() else 1)
