extends SceneTree
## The giant's one-panel smash, parked and moving, through the production actors.
const PLAYGROUND := preload("res://tests/playgrounds/slender_speaker_playground.tscn")
const TestWait := preload("res://tests/support/test_wait.gd")
const PARKED_SMASH := 4
const MOVING_SMASH := 5

var failures: Array[String] = []

func _init() -> void: run.call_deferred()

func run() -> void:
	var stage := PLAYGROUND.instantiate()
	stage.mode = PARKED_SMASH
	root.add_child(stage)
	current_scene = stage
	await finish_replay(stage, PARKED_SMASH)
	if failures.is_empty():
		stage.select_mode(MOVING_SMASH)
		await finish_replay(stage, MOVING_SMASH)
	stage.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: Slender Speaker smashes exactly one shell panel off a parked and a moving RV")
	for failure in failures: push_error("FAIL: " + failure)
	quit(0 if failures.is_empty() else 1)

func finish_replay(stage: Node, mode: int) -> void:
	var label: String = stage.MODE_NAMES[mode]
	if not await TestWait.playground_ready(self, stage, func() -> bool: return stage.mode == mode):
		failures.append("%s replay did not start %s" % [label, stage.setup_error])
	elif not await TestWait.until(self, func() -> bool: return stage.completed, 60000, true):
		failures.append("%s replay did not finish" % label)
	elif not stage.last_valid:
		failures.append("%s replay is invalid: %d swings, hits %s" % [label, stage.smash_swings, stage.shell_hits])
