extends SceneTree
## The production locomotion blend keeps planted feet on the ground and in
## place at every speed, and the footfall sounds land on the heel strikes.
const GIANT := preload("res://enemies/slender_speaker/slender_speaker.tscn")
const PLANTS: Array = preload("res://enemies/slender_speaker/slender_speaker_footsteps.gd").PLANTS[&"gait"]
const STEP := 1.0 / 60.0
var failures: Array[String] = []
var giant: SlenderSpeaker

func _init() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		push_error("FAIL: " + label)

func advance(speed: float) -> void:
	giant.velocity = Vector3(0, 0, -speed)
	giant._animate_locomotion(STEP, speed)
	giant.global_position.z -= speed * STEP

## Lowest point of a foot's contact probes above the ground.
func sole_height(side: String) -> float:
	var lowest := INF
	var points: Array = giant._foot_contact.samples(giant)[side]
	for i in points.size(): lowest = minf(lowest, points[i].y - giant.FootContact.PROBES[i].w)
	return lowest

## Mean sliding speed of flat, planted ankles over the metres walked, and the
## deepest sole, while the speed moves toward a target.
func measure(from: float, to: float, rate: float, seconds: float) -> Dictionary:
	var speed := from
	var slid := 0.0
	var walked := 0.0
	var deepest := 0.0
	var before: Dictionary = {}
	for i in int(seconds / STEP):
		speed = move_toward(speed, to, rate * STEP)
		advance(speed)
		for side in ["R", "L"]:
			var stance := fposmod(giant._gait_phase + (0.0 if side == "R" else .5), 1.0)
			var ankle := giant._bone_position("foot." + side)
			# Flat on the ground in every clip: after the heel, before the toes.
			var planted := stance > .10 and stance < .16
			if planted and before.has(side):
				slid += ankle.distance_to(before[side])
				walked += speed * STEP
			if planted: before[side] = ankle
			else: before.erase(side)
			deepest = minf(deepest, sole_height(side))
	return {"slip": slid / maxf(walked, .001), "deepest": deepest, "walked": walked}

func run() -> void:
	giant = GIANT.instantiate()
	root.add_child(giant)
	giant.set_physics_process(false)
	await process_frame
	check(giant.visual.available, "The rig provides every clip: %s" % giant.visual.problem)
	var patrol: float = giant.settings.patrol_speed
	var chase: float = giant.settings.chase_speed
	for speed: float in [patrol * .5, patrol, (patrol + chase) * .5, chase]:
		for i in 90: advance(speed)
		var steady := measure(speed, speed, 1.0, 6.0)
		check(steady.walked > 0.0 and steady.slip < .12, "Planted feet hold still at %.1f m/s (slip %.2f)" % [speed, steady.slip])
		check(steady.deepest > -.03, "Soles stay above the ground at %.1f m/s (%.3f m)" % [speed, steady.deepest])
	for i in 90: advance(0.0)
	var start := measure(0.0, chase, giant.settings.acceleration, chase / giant.settings.acceleration)
	check(start.slip < .25 and start.deepest > -.03, "Speeding up keeps planted feet in place (slip %.2f, %.3f m)" % [start.slip, start.deepest])
	var stop := measure(chase, 0.0, giant.settings.braking, chase / giant.settings.braking + 2.0)
	check(stop.slip < .25 and stop.deepest > -.03, "Braking to a stop keeps planted feet in place (slip %.2f, %.3f m)" % [stop.slip, stop.deepest])
	for clip in ["walk", "run"]: check_footfalls(clip)
	giant.free()
	if failures.is_empty(): print("PASS: Slender Speaker planted feet, ground clearance and footfall phases")
	quit(0 if failures.is_empty() else 1)

func check_footfalls(clip: String) -> void:
	const SAMPLES := 120
	for plant: Array in PLANTS:
		var side: String = ["L", "R"][plant[1]]
		var heights: Array[float] = []
		for i in SAMPLES:
			giant.visual.sample(clip, giant._duration(clip) * i / SAMPLES)
			heights.append(sole_height(side))
		var near: float = heights.max() * .1
		var landings: Array[float] = []
		for i in SAMPLES:
			if heights[i] <= near and heights[i - 1] > near: landings.append(float(i) / SAMPLES)
		check(landings.size() == 1 and absf(fposmod(landings[0] - float(plant[0]) + .5, 1.0) - .5) < .06, "Footfall %s lands with the %s clip's heel (%s)" % [side, clip, landings])
