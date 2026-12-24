extends RefCounted
## The edge of relay coverage as the giant meets it. It never steps inside; one
## caught inside when a station comes up finds the shortest way out.

const STAND_OFF := 3.0 ## Metres it keeps from the edge.
const WATCH_WITHIN := STAND_OFF + 3.0
const BEARINGS := 16
const STRIDE := 50.0
const FARTHEST := 4000.0

var network: DispatchNetwork

func refresh(actor: Node3D) -> void:
	if not is_instance_valid(network): network = DispatchNetwork.find(actor)

## Metres to the nearest edge: negative inside, INF without coverage.
func gap(point: Vector3) -> float:
	return network.coverage_gap(point) if is_instance_valid(network) else INF

## Slows and stops motion toward the edge. Motion along or away from it stays free.
func hold_back(from: Vector3, motion: Vector3, braking: float) -> Vector3:
	if not is_instance_valid(network): return motion
	for center in network.coverage:
		var outward := Vector3(from.x - center.x, 0, from.z - center.y)
		var room := outward.length() - DispatchNetwork.rules().coverage_radius
		if room < 0.0: continue
		outward = outward.normalized()
		var excess := -motion.dot(outward) - sqrt(2.0 * braking * maxf(0.0, room - STAND_OFF))
		if excess > 0.0: motion += outward * excess
	return motion

## Bearing of the shortest straight walk to a place this far from every edge.
func way_out(from: Vector3, clear: float) -> Vector3:
	var best := Vector3.FORWARD
	var shortest := INF
	for i in BEARINGS:
		var bearing := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / BEARINGS)
		var walked := STRIDE
		while walked < minf(shortest, FARTHEST) and gap(from + bearing * walked) < clear: walked += STRIDE
		if walked >= minf(shortest, FARTHEST): continue
		shortest = walked
		best = bearing
	return best
