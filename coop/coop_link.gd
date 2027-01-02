extends RefCounted
class_name CoopLink
## One direction of a link: frames stamped with the sender's physics ticks in, a smooth playout clock out.
## The clock runs on local ticks and only leans towards its target, so packet jitter never reaches a pose.

const WINDOW := 180
const MAX_BUFFER := 0.25
var frames: Array = []
var lags: Array[float] = []
var play := NAN
var buffer := 0.0

func push(stamp: float, data: Variant) -> void:
	lags.append(Time.get_ticks_usec() / 1e6 - stamp)
	if lags.size() > WINDOW: lags.pop_front()
	var at := frames.size()
	while at > 0 and frames[at - 1][0] > stamp: at -= 1
	if at > 0 and frames[at - 1][0] == stamp: return
	frames.insert(at, [stamp, data])

func advance(delta: float) -> void:
	if lags.is_empty(): return
	var sorted := lags.duplicate()
	sorted.sort()
	# Late arrivals up to the 97th percentile, plus two ticks to ride out a lost packet.
	buffer = clampf(sorted[int((sorted.size() - 1) * 0.97)] - sorted[0] + 2.0 * delta, 2.0 * delta, MAX_BUFFER)
	var target: float = Time.get_ticks_usec() / 1e6 - sorted[0] - buffer
	if is_nan(play) or absf(target - play) > 0.5: play = target
	else: play += delta * clampf(1.0 + (target - play) * 0.5, 0.95, 1.05)
	while frames.size() > 2 and frames[1][0] <= play: frames.pop_front()

## [older data, newer data, weight, seconds between them]. Weight above 1 extrapolates, for at most 0.1 s.
func sample() -> Array:
	if frames.is_empty() or is_nan(play): return []
	if frames.size() == 1: return [frames[0][1], frames[0][1], 0.0, 0.0]
	var span: float = frames[1][0] - frames[0][0]
	return [frames[0][1], frames[1][1], clampf((play - frames[0][0]) / span, 0.0, 1.0 + 0.1 / span), span]

static func blend(a: Transform3D, b: Transform3D, weight: float) -> Transform3D:
	return Transform3D(Basis(a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), weight)), a.origin.lerp(b.origin, weight))

static func curve(p0: Vector3, m0: Vector3, p1: Vector3, m1: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return p0 * (2 * t3 - 3 * t2 + 1) + m0 * (t3 - 2 * t2 + t) + p1 * (-2 * t3 + 3 * t2) + m1 * (t3 - t2)
