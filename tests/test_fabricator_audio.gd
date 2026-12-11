extends SceneTree
const Axis = preload("res://equipment/fabricator_axis_audio.gd")
const STATION = preload("res://equipment/crafting_station.tscn")
var failures: Array[String] = []

func _init() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not failures.has(message): failures.append(message)

func _run() -> void:
	var station := STATION.instantiate()
	root.add_child(station)
	var audio = station.get_node("Details/AxisAudio")
	var dt := 1.0 / Engine.physics_ticks_per_second
	var joints: Array[Node3D] = [audio.head, audio.mast, audio.carriage]
	for i in joints.size():
		var axis: Axis = audio.axes[i]
		var previous_pitch := 0.0
		for speed: float in [Axis.FULL_SPEED / 4, Axis.FULL_SPEED / 2]:
			for j in ceili(8 * Axis.SMOOTH_SECONDS / dt):
				joints[i].position[i] += speed * dt
				audio._physics_process(dt)
			check(axis.motor.playing and axis.roll.playing, "Moving a joint plays its two loops")
			check(absf(axis.motor.pitch_scale - speed * axis.pitch_per_speed) < .002, "Pitch tracks the measured joint speed")
			check(axis.motor.pitch_scale > previous_pitch, "Motor pitch rises with joint speed")
			previous_pitch = axis.motor.pitch_scale
			for loop: SoundLoop in [axis.motor, axis.roll]:
				var stream := loop.stream as AudioStreamWAV
				check(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and is_equal_approx(stream.get_length(), 1), "Each source is a one-second forward loop")
				check(stream.format == AudioStreamWAV.FORMAT_16_BITS and not stream.stereo, "Godot imports the original mono PCM16")
		for j in ceili(12 * Axis.SMOOTH_SECONDS / dt): audio._physics_process(dt)
		check(not axis.motor.playing and not axis.roll.playing, "A stationary joint falls silent")
	station.free()
	var ghost := STATION.instantiate()
	ghost.presentation_only = true
	root.add_child(ghost)
	check(ghost.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(), "Placement copies are silent")
	ghost.free()
	for failure in failures: push_error("FAIL: " + failure)
	if failures.is_empty(): print("PASS: fabricator axis pitch, loops and silence")
	quit(0 if failures.is_empty() else 1)
