extends RefCounted
class_name DispatchQuota
## The supervisor's delivery quota. Times are WorldClock.elapsed_seconds and
## keep running through sleep and death. The countdown waits until the RV has
## left the last delivery point. Any station's completed delivery resets it,
## also a strike, until the final round has landed.
enum Phase { WAITING, ON_TIME, WARNING, STRIKE, FINAL, LOST }
signal phase_changed(phase: Phase)
signal delivered(station_id: String)

var profile: DispatchProfile
var phase := Phase.WAITING
var deadline := INF
var anchor := Vector2.ZERO
## Station ids that accepted their one delivery.
var completed: Dictionary[String, bool] = {}
var received: Dictionary[String, int] = {}
## Stale stations the player has found abandoned.
var revealed: Dictionary[String, bool] = {}

func _init(settings: DispatchProfile, start_point: Vector2) -> void:
	profile = settings
	anchor = start_point

func _set_phase(value: Phase) -> void:
	if value == phase: return
	phase = value
	phase_changed.emit(phase)

func strike_at() -> float:
	return deadline + profile.warning_hours * DispatchProfile.HOUR

func final_at() -> float:
	return strike_at() + profile.strike_hours * DispatchProfile.HOUR

func update(now: float, rv_point: Vector2) -> void:
	if phase == Phase.WAITING:
		if rv_point.distance_to(anchor) <= profile.leave_radius: return
		deadline = now + profile.quota_seconds()
		_set_phase(Phase.ON_TIME)
	if phase == Phase.ON_TIME and now >= deadline: _set_phase(Phase.WARNING)
	if phase == Phase.WARNING and now >= strike_at(): _set_phase(Phase.STRIKE)
	if phase == Phase.STRIKE and now >= final_at(): _set_phase(Phase.FINAL)

func remaining(now: float) -> float:
	return profile.quota_seconds() if phase == Phase.WAITING else deadline - now

func overdue() -> bool:
	return phase >= Phase.WARNING

func under_strike() -> bool:
	return phase >= Phase.STRIKE

## The final round has landed: the network has written this unit off.
func lose() -> void:
	_set_phase(Phase.LOST)

## One item into a station's hatch or socket. Returns whether it was taken.
func offer(demand: RelayDemand, item_name: String, at: Vector2) -> bool:
	var id := demand.station_id
	if phase == Phase.LOST or completed.has(id) or not demand.accepts(item_name): return false
	if demand.stale: revealed[id] = true
	received[id] = received.get(id, 0) + 1
	if received[id] < demand.needed_count(): return true
	completed[id] = true
	anchor = at
	deadline = INF
	_set_phase(Phase.WAITING)
	delivered.emit(id)
	return true

## The player reached a stale station. Extends the running quota once.
func reveal(demand: RelayDemand, now: float) -> bool:
	var id := demand.station_id
	if phase == Phase.LOST or not demand.stale or revealed.has(id): return false
	revealed[id] = true
	if phase == Phase.WAITING: return true
	deadline += profile.stale_extension_hours * DispatchProfile.HOUR
	if now < deadline: _set_phase(Phase.ON_TIME)
	return true
