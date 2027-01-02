extends RefCounted
class_name DispatchQuota
## The supervisor's delivery quota. Times are WorldClock.elapsed_seconds and
## keep running through sleep and death. The countdown waits until the RV has
## left the last delivery point. Any station's completed delivery resets it,
## and a repair extends it. Both call off a strike until the final round has landed.
enum Phase { WAITING, ON_TIME, WARNING, STRIKE, FINAL, LOST }
signal phase_changed(phase: Phase)
signal delivered(station_id: String)
signal restored(station_id: String)

var profile: DispatchProfile
var phase := Phase.WAITING
var deadline := INF
var anchor := Vector2.ZERO
## Station ids that accepted their one delivery.
var completed: Dictionary[String, bool] = {}
var received: Dictionary[String, int] = {}
## Stations a battery brought online. Each then asks for its own supply.
var repaired: Dictionary[String, bool] = {}
## Stale stations the player has found abandoned.
var revealed: Dictionary[String, bool] = {}

func _init(settings: DispatchProfile, start_point: Vector2) -> void:
	profile = settings
	anchor = start_point

func net_state() -> Dictionary:
	return {"phase": phase, "deadline": deadline, "anchor": anchor, "completed": completed,
		"received": received, "repaired": repaired, "revealed": revealed}

## Replica fields only. The authority's phase and delivery callbacks make new decisions.
func apply_net_state(state: Dictionary) -> void:
	phase = state.phase
	deadline = state.deadline
	anchor = state.anchor
	completed.assign(state.completed)
	received.assign(state.received)
	repaired.assign(state.repaired)
	revealed.assign(state.revealed)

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

func needs_power(demand: RelayDemand) -> bool:
	return demand.needs_power() and not repaired.has(demand.station_id)

## Items the station still waits for.
func missing(demand: RelayDemand) -> int:
	return 1 if needs_power(demand) else demand.count - received.get(demand.station_id, 0)

## Stations repaired or delivered to. One that is both counts once.
func served() -> int:
	return completed.size() + repaired.keys().filter(func(id: String) -> bool: return not completed.has(id)).size()

## One item into a station's hatch or socket. Returns whether it was taken.
func offer(demand: RelayDemand, item_name: String, at: Vector2, now: float) -> bool:
	var id := demand.station_id
	if phase == Phase.LOST or completed.has(id): return false
	if needs_power(demand): return _repair(demand, item_name, now)
	if item_name != demand.item: return false
	received[id] = received.get(id, 0) + 1
	if missing(demand) > 0: return true
	completed[id] = true
	anchor = at
	deadline = INF
	_set_phase(Phase.WAITING)
	delivered.emit(id)
	return true

## An overdue quota is extended from now, so a repair always calls off a strike.
func _repair(demand: RelayDemand, item_name: String, now: float) -> bool:
	if item_name not in profile.power_items: return false
	repaired[demand.station_id] = true
	if demand.stale: revealed[demand.station_id] = true
	if phase != Phase.WAITING:
		deadline = maxf(deadline, now) + profile.repair_extension_hours * DispatchProfile.HOUR
		_set_phase(Phase.ON_TIME)
	restored.emit(demand.station_id)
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
