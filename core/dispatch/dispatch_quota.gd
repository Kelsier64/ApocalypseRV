extends RefCounted
class_name DispatchQuota
## The supervisor's delivery quota. Times are WorldClock.elapsed_seconds and
## keep running through sleep and death. The countdown waits until the RV has
## left the last delivery point. Any station's completed delivery resets it.
enum Phase { WAITING, ON_TIME, WARNING, STRIKE }
signal phase_changed(phase: Phase, strike_level: int)
signal delivered(station_id: String)

var profile: DispatchProfile
var phase := Phase.WAITING
var strike_level := 0
var deadline := INF
var anchor := Vector2.ZERO
## Station ids that accepted their one delivery.
var completed: Dictionary[String, bool] = {}
var received: Dictionary[String, int] = {}
## Stale stations the player has found abandoned.
var revealed: Dictionary[String, bool] = {}
var _next_escalation := INF

func _init(settings: DispatchProfile, start_point: Vector2) -> void:
	profile = settings
	anchor = start_point

func _interval() -> float:
	return profile.strike_interval_hours * DispatchProfile.HOUR

func _set_phase(value: Phase, level: int) -> void:
	if value == phase and level == strike_level: return
	phase = value
	strike_level = level
	phase_changed.emit(phase, strike_level)

func update(now: float, rv_point: Vector2) -> void:
	if phase == Phase.WAITING:
		if rv_point.distance_to(anchor) <= profile.leave_radius: return
		deadline = now + profile.quota_seconds()
		_set_phase(Phase.ON_TIME, 0)
	if phase == Phase.ON_TIME and now >= deadline:
		_set_phase(Phase.WARNING, 0)
	var authorized := deadline + profile.warning_hours * DispatchProfile.HOUR
	if phase == Phase.WARNING and now >= authorized:
		_next_escalation = authorized + _interval()
		_set_phase(Phase.STRIKE, 1)
	if phase == Phase.STRIKE:
		var level := strike_level
		while now >= _next_escalation and level < profile.max_strike_level:
			level += 1
			_next_escalation += _interval()
		_set_phase(Phase.STRIKE, level)

func remaining(now: float) -> float:
	return profile.quota_seconds() if phase == Phase.WAITING else deadline - now

## One item into a station's hatch or socket. Returns whether it was taken.
func offer(demand: RelayDemand, item_name: String, at: Vector2) -> bool:
	var id := demand.station_id
	if completed.has(id) or not demand.accepts(item_name): return false
	if demand.stale: revealed[id] = true
	received[id] = received.get(id, 0) + 1
	if received[id] < demand.needed_count(): return true
	completed[id] = true
	anchor = at
	deadline = INF
	_next_escalation = INF
	_set_phase(Phase.WAITING, 0)
	delivered.emit(id)
	return true

## The player reached a stale station. Extends the running quota once.
func reveal(demand: RelayDemand, now: float) -> bool:
	var id := demand.station_id
	if not demand.stale or revealed.has(id): return false
	revealed[id] = true
	if phase == Phase.WAITING: return true
	deadline += profile.stale_extension_hours * DispatchProfile.HOUR
	if now < deadline:
		_next_escalation = INF
		_set_phase(Phase.ON_TIME, 0)
	return true

## Reprinting does not stop the clock, but an active strike drops one level.
func on_death(now: float) -> void:
	if phase != Phase.STRIKE: return
	_next_escalation = now + _interval()
	_set_phase(Phase.STRIKE, maxi(1, strike_level - 1))
