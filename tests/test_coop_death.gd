extends SceneTree
## Two processes: a teammate dies and is printed again, waits while nothing can print, and the run ends for both at once.
const RESULT := "res://.godot/coop-death-guest.json"
var peer: RefCounted
var me: CharacterBody3D
var mate: CharacterBody3D
var rv: Chassis
var station: CraftingStation
var guest: bool
var recipe: Resource

func _init() -> void: run.call_deferred()

func run() -> void:
	peer = load("res://tests/support/coop_peer.gd").new(self)
	guest = peer.is_guest()
	recipe = RecipeCatalog.find(CraftingStation.BODY)
	if not guest and FileAccess.file_exists(RESULT): DirAccess.remove_absolute(ProjectSettings.globalize_path(RESULT))
	if await peer.begin("res://tests/test_coop_death.gd", 1, 4242, 24650):
		me = peer.me()
		rv = peer.rv()
		station = rv.get_node("CraftingStation")
		for id: int in peer.session.players:
			if id != peer.session.id: mate = peer.session.player_of(id)
		await peer.wait_for(func() -> bool: return me.recovery.phase == me.recovery.Phase.IDLE, "the player wakes up", 30000)
		await peer.seconds(1.0)
		if await peer.meet("awake") and await reprinted() and await resupplied(): await lost()
	else: peer.check(false, "both worlds can be played")
	await peer.finish("teammates are printed again, wait for supplies, and lose together")

func supply() -> void:
	if guest: return
	var battery := BatteryState.new()
	battery.charge = battery.capacity
	rv.get_node("BatterySocket").installed_battery = battery
	rv.deposit_materials(recipe.costs)

func phase_of(player: CharacterBody3D) -> int: return player.recovery.phase

func reprinted() -> bool:
	if not guest:
		rv.inventory.clear()
		supply()
		me.global_position = rv.to_global(Vector3(0, 0.62, 2.5))
		await peer.seconds(0.5)
		mate.kill()
	var victim := me if guest else mate
	await peer.wait_for(func() -> bool: return victim.is_player_dead and victim.ragdoll_control.active, "the guest is dead on both machines", 8000)
	peer.check(not (mate if guest else me).is_player_dead, "the other one lives")
	await peer.wait_for(func() -> bool: return phase_of(victim) == me.recovery.Phase.RECORD, "the record plays", 8000)
	await peer.wait_for(func() -> bool: return phase_of(victim) == me.recovery.Phase.WATCHING, "a body is being printed", 15000)
	if guest:
		peer.check(is_instance_valid(me.recovery.observer) and me.recovery.observer.current, "the owner watches the bed")
		peer.check(me.recovery.station == station, "and it is the right bed")
	else:
		peer.check(me.camera.current or is_instance_valid(me.seated_in), "the host keeps their own view")
		await peer.seconds(1.0)
		peer.check(station.jobs.size() == 1, "one body is ordered")
		station.jobs[0].remaining = minf(station.jobs[0].remaining, 1.0)
	await peer.wait_for(func() -> bool: return not victim.is_player_dead, "the guest is printed again", 30000)
	await peer.wait_for(func() -> bool: return phase_of(victim) == me.recovery.Phase.IDLE, "and wakes up", 8000)
	await peer.meet("printed")
	await peer.seconds(1.0)
	if guest: peer.check(me.camera.current and me.grounded() and not me.host_holds, "the owner sees and stands again")
	peer.check(victim.current_player_health == victim.max_player_health and not victim.ragdoll_control.active, "with a whole body")
	near("the printed guest", in_cabin(victim), await share("printed", in_cabin(victim)), 0.05)
	var corpses: int = peer.world.find_children("*", "CorpseProp", true, false).size()
	peer.check(corpses == await share("corpses", corpses) and corpses > 0, "the old body lies on both machines: %d" % corpses)
	return peer.failures.is_empty()

func resupplied() -> bool:
	var victim := me if guest else mate
	if not guest:
		rv.inventory.clear()
		rv.inventory_changed.emit()
		mate.kill()
	await peer.wait_for(func() -> bool: return phase_of(victim) == me.recovery.Phase.WAITING, "nothing can print, so the guest waits", 15000)
	if guest:
		peer.check(me.recovery.spectated == mate and me.recovery.observer.current, "the guest watches the host")
		peer.check(me.recovery.observer.global_position.distance_to(mate.global_position) < 3.5, "from close by")
		peer.check(not me.recovery.status.text.is_empty(), "and is told what is missing")
	await peer.seconds(2.0)
	peer.check(root.get_node_or_null("RunEnding") == null, "the run goes on while the host lives")
	await peer.meet("waited")
	supply()
	await peer.wait_for(func() -> bool: return phase_of(victim) == me.recovery.Phase.WATCHING, "supplies bring the print back", 15000)
	if not guest:
		await peer.seconds(0.5)
		station.jobs[0].remaining = minf(station.jobs[0].remaining, 1.0)
	await peer.wait_for(func() -> bool: return not victim.is_player_dead and phase_of(victim) == me.recovery.Phase.IDLE, "the guest is back", 30000)
	await peer.meet("back")
	return peer.failures.is_empty()

func lost() -> void:
	if guest: peer.meeting.report(peer.failures)
	else:
		rv.inventory.clear()
		await peer.seconds(1.0)
		me.kill()
		await peer.seconds(1.0)
		mate.kill()
	var ended: bool = await peer.wait_for(func() -> bool: return root.get_node_or_null("RunEnding") != null, "the run is lost for everyone", 30000)
	if guest:
		var out := FileAccess.open(RESULT, FileAccess.WRITE)
		out.store_string(JSON.stringify({"ended": ended, "record": RunEnding.record, "cause": root.get_node("RunEnding").cause if ended else ""}))
		out.close()
	await peer.wait_for(func() -> bool: return current_scene is TitleScreen, "the failure screen takes over", 20000)
	peer.check(not Coop.active() or Coop.session.stage == CoopSession.Stage.CLOSED, "the session is over")
	if guest:
		await peer.seconds(60.0) # The host ends this process.
		return
	await peer.wait_for(func() -> bool: return FileAccess.file_exists(RESULT), "the guest's run ends too", 40000)
	var told: Variant = JSON.parse_string(FileAccess.get_file_as_string(RESULT)) if FileAccess.file_exists(RESULT) else null
	peer.check(told is Dictionary and told.ended and told.record.get("blocked") == str(RunEnding.record.blocked), "with the host's account: %s" % [told])

func in_cabin(node: Node3D) -> Vector3: return rv.to_local(node.global_position)


func share(title: String, value: Variant) -> Variant:
	peer.meeting.publish(title, value)
	await peer.wait_for(func() -> bool: return peer.meeting.published(title) != null, "the other machine reports " + title, 20000)
	return peer.meeting.published(title)


func near(title: String, mine: Vector3, theirs: Variant, reach: float) -> void:
	peer.check(theirs is Vector3 and mine.distance_to(theirs) <= reach, "%s: %s here, %s there" % [title, mine, theirs])

