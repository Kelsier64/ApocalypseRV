extends RefCounted
## One direction of a link: timed frames in, a smooth playout clock out.
## The clock runs on local physics ticks and only leans towards the target, so packet jitter never reaches a pose.

const WINDOW := 180
var frames: Array = []
var lags: Array[float] = []
var play := NAN
var buffer := 0.0
var starved := 0
var ticks := 0

static func now() -> float: return Time.get_ticks_usec() / 1e6

func push(t: float, data: Variant) -> void:
	lags.append(now() - t)
	if lags.size() > WINDOW: lags.pop_front()
	var at := frames.size()
	while at > 0 and frames[at - 1][0] > t: at -= 1
	if at > 0 and frames[at - 1][0] == t: return
	frames.insert(at, [t, data])

func advance(delta: float) -> void:
	if lags.is_empty(): return
	var sorted := lags.duplicate()
	sorted.sort()
	var least: float = sorted[0]
	# Late arrivals up to the 97th percentile, plus two ticks to ride out a lost packet.
	buffer = clampf(sorted[int((sorted.size() - 1) * 0.97)] - least + 2.0 * delta, 2.0 * delta, 0.25)
	var target := now() - least - buffer
	if is_nan(play) or absf(target - play) > 0.5: play = target
	else: play += delta * clampf(1.0 + (target - play) * 0.5, 0.95, 1.05)
	ticks += 1
	if not frames.is_empty() and play > frames[-1][0]: starved += 1
	while frames.size() > 2 and frames[1][0] <= play: frames.pop_front()

## [older frame, newer frame, weight]. Weight above 1 extrapolates, for at most 0.1 s.
func sample() -> Array:
	if frames.is_empty() or is_nan(play): return []
	if frames.size() == 1: return [frames[0], frames[0], 0.0]
	var span: float = frames[1][0] - frames[0][0]
	return [frames[0], frames[1], clampf((play - frames[0][0]) / span, 0.0, 1.0 + 0.1 / span)]

static func pose(a: Transform3D, b: Transform3D, w: float) -> Transform3D:
	return Transform3D(Basis(a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), w)), a.origin.lerp(b.origin, w))
