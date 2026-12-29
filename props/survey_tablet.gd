extends Item
class_name SurveyTablet
const LINK := 150.0
const PAIR := 8.0
const SCENE := "res://props/survey_tablet.tscn"
## A tablet preset in a vehicle scene mounts on initial_support and pairs with
## this antenna once both are in place. Portable tablets leave it empty.
@export var preset_antenna: NodePath
var record := {}
var receiver: SurveyAntenna
var live := false
var monitor: SurveyMonitor
var operator: Node ## The open terminal, or null while the tablet is put away.
var demo_station_id := ""
var demo_station_code := ""
var _poll := 0.0
@onready var screen: Control = $Display/Screen

func _ready() -> void:
	super._ready()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = $Display.get_texture()
	$Visuals/Screen.material_override = material
	monitor = SurveyMonitor.new()
	add_child(monitor)
	# Slot changes recreate the held actor. Keep its link and frozen frame in
	# the owning run, keyed by item identity, outside the checkpoint format.
	var domain: Node = self
	while domain and not domain.has_meta("entity_domain"): domain = domain.get_parent()
	if not domain:
		record = {"vehicle": "", "frame": {}}
		return
	if not domain.has_meta("survey_links"): domain.set_meta("survey_links", {})
	var links: Dictionary = domain.get_meta("survey_links")
	record = links.get_or_add(persistent_id, {"vehicle": "", "frame": {}})

func _initialize_mount() -> void:
	if preset_antenna.is_empty(): return super._initialize_mount()
	var antenna := get_node_or_null(preset_antenna) as SurveyAntenna
	if not presentation_only and not is_being_placed and not is_fixed and not _state_restored:
		var rv := RVConnection.resolve(get_parent())
		if rv == null: return
		var support := get_node_or_null(initial_support) as Node3D
		confirm_placement(global_transform, rv, support if support != null else rv)
	# The antenna mounts in its own deferred call; pair after physics settles it.
	await get_tree().physics_frame
	# The dash starts with its Audio on; a portable waits to be switched on.
	if is_instance_valid(antenna) and record.vehicle.is_empty() and pair(antenna) and antenna.listener.is_empty():
		antenna.listener = persistent_id
		refresh()

func nearby(distance: float, vehicle := "") -> SurveyAntenna:
	var candidate: SurveyAntenna
	for item in get_tree().get_nodes_in_group(SurveyAntenna.RECEIVERS):
		if not item is SurveyAntenna or not WorldEntities.same_world(self, item) or not item.roof_mounted(): continue
		var rv: Chassis = item.get_connected_rv()
		if not rv or (vehicle != "" and rv.persistent_id != vehicle): continue
		var gap := global_position.distance_to(item.global_position)
		if gap <= distance:
			candidate = item
			distance = gap
	return candidate

func pair(target: SurveyAntenna) -> bool:
	if not is_instance_valid(target) or not WorldEntities.same_world(self, target) or not target.roof_mounted(): return false
	var rv := target.get_connected_rv() as Chassis
	if not rv or global_position.distance_to(target.global_position) > PAIR: return false
	if record.vehicle != rv.persistent_id:
		record.vehicle = rv.persistent_id
		record.frame = {}
	refresh()
	return true

func refresh() -> void:
	receiver = nearby(LINK, record.vehicle) if not record.vehicle.is_empty() else null
	live = receiver != null and receiver.can_operate() and receiver.powered and not receiver.frame.is_empty()
	if live: record.frame = receiver.frame
	$Visuals/Link.visible = live
	screen.show_frame(record.frame, live)
	if listening(): monitor.tune(record.frame, receiver.programmes, DispatchNetwork.find(receiver), _supervisor_speaking(), is_instance_valid(operator))
	else: monitor.silence()

## Several tablets can share a receiver, but only one of them plays it.
func listening() -> bool:
	return live and receiver.listener == persistent_id

func toggle_audio() -> void:
	refresh()
	if not live: return
	receiver.listener = "" if listening() else persistent_id
	refresh()

## The supervisor's own devices in this vehicle, close enough to talk over the tablet.
func _supervisor_speaking() -> bool:
	var rv := receiver.get_connected_rv() as Chassis
	if rv == null: return false
	for device in rv.get_equipment():
		if (device is DispatchSpeaker or device is DispatchScreen) and device.speaking() and global_position.distance_to(device.global_position) < PAIR: return true
	return false

func _process(delta: float) -> void:
	if is_being_placed or not is_visible_in_tree():
		monitor.silence()
		return
	_poll -= delta
	# A 5 m scan ring arrives faster than the normal link poll, including the final frame.
	var sweeping: bool = live and is_instance_valid(receiver) and (receiver.scanning or record.frame.get("scan_radius", -1) >= 0)
	if _poll <= 0.0 or (sweeping and not is_same(record.frame, receiver.frame)):
		_poll = 0.2
		refresh()
	if live and is_instance_valid(receiver):
		var vehicle := receiver.get_connected_rv()
		if vehicle:
			var front := -vehicle.global_basis.z
			var at := receiver.global_position
			screen.follow_rv(Vector2(at.x, at.z), Vector2.UP.angle_to(Vector2(front.x, front.z)))

func interact(player: Node3D) -> String:
	if not is_fixed: return super.interact(player)
	open_panel(player)
	return ""

func open_panel(player: Node3D) -> bool:
	if not player.can_use_hands() or not enabled or condition <= 0 or player.is_gameplay_input_blocked(): return false
	if player.seated_in:
		var rv := ClimbMath.find_rv_ancestor(player.seated_in) as Chassis
		if not rv or rv.linear_velocity.length() > 0.5 or player.in_ui_mode: return false
		if presentation_only:
			if player.held_item_node != self or not player.can_hold_item_while_driving(): return false
		elif mount_support != player.seated_in or not can_operate() or not player.can_use_hands(2):
			return false
		rv.set_handbrake(true)
		player.in_ui_mode = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Passive physics keeps a standing player on a still-rolling RV.
	elif not player.enter_ui_mode():
		return false
	refresh()
	var panel = load("res://props/survey_panel.gd").new()
	panel.tablet = self
	panel.actor = player
	player.add_child(panel)
	return true
