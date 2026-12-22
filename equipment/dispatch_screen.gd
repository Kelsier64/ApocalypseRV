class_name DispatchScreen
extends Item
## The supervisor's screen in the RV: quota or strike, and the nearest stations. Using the glass
## opens the full demands; the key has the supervisor read them.

const KEY := preload("res://assets/audio/events/dispatch_speaker/key.tres")
const UI := preload("res://equipment/dispatch_screen_ui.gd")
## A strike swaps the whole tube between inverse and normal on an even beat, then holds the list as long.
## The lamp blinks on the same beat throughout, so the cycle is an even number of beats.
const STRIKE_BEAT := 0.4
const STRIKE_SWAPS := 6
const STRIKE_HOLD := STRIKE_SWAPS
const KEY_MARGIN := 0.012

@export var power_draw := 0.01

var tube: DispatchTube
var ui: CanvasLayer
var network: DispatchNetwork
var current_user: Node3D
var powered := false
var clock := 0.0
## What the tube shows. rows hold code, bearing and frequency.
var page := {"quota": "--", "strike": 0, "rows": []}
var _drawn := ""
var _next := 0.0

@onready var _voice: AudioStreamPlayer3D = $Voice
@onready var _key: MeshInstance3D = $Model/RepeatButton


func _ready() -> void:
	super._ready()
	if presentation_only: return
	tube = DispatchTube.new()
	tube.attach($Model)
	tube.power(false)
	tube.lamp(false)
	ui = UI.new()
	ui.screen = self
	ui.visible = false
	add_child(ui)
	ui.close_requested.connect(_close)
	removing.connect(_close)
	availability_changed.connect(func() -> void: if not can_operate(): _on_service_stopped())


func step_work(delta: float) -> void:
	var supplied := can_operate() and consume_rv_power(power_draw * delta)
	if supplied == powered: return
	if supplied: turn_on()
	else: _on_service_stopped()


func turn_on() -> void:
	powered = true
	clock = 0.0
	_next = 0.0
	tube.power(true)
	_draw()


func _on_service_stopped() -> void:
	powered = false
	_voice.stop()
	_close()
	if tube == null: return
	tube.power(false)
	tube.lamp(false)


func _process(delta: float) -> void:
	if powered: advance(delta)


func advance(delta: float) -> void:
	clock += delta
	_next -= delta
	if _next <= 0.0:
		_next = 0.5
		_read_network()
	_draw()
	if is_instance_valid(current_user) and (current_user.is_player_dead or not current_user.can_use_hands()): _close()


func _read_network() -> void:
	if network == null: network = DispatchNetwork.find(self)
	if network == null or network.dispatch == null: return
	var quota := network.dispatch.quota
	page = {"quota": network.quota_text(), "strike": quota.strike_level if quota.phase == DispatchQuota.Phase.STRIKE else 0,
		"rows": network.list.map(func(row: Dictionary) -> Array:
			return [row.code, RelayDispatch.Bearing.keys()[row.bearing], DispatchNetwork.megahertz(row.frequency)])}


func _draw() -> void:
	var beat := int(clock / STRIKE_BEAT) % (STRIKE_SWAPS + STRIKE_HOLD)
	var alarm: bool = page.strike > 0 and beat < STRIKE_SWAPS
	var inverse := beat % 2 == 0
	var wanted := "%s %s %s" % [alarm, inverse if alarm else "", page]
	tube.lamp(inverse or page.strike == 0)
	if wanted == _drawn: return
	_drawn = wanted
	if alarm: _draw_alarm(inverse)
	else: _draw_stations()


func _draw_alarm(inverse: bool) -> void:
	var ink := DispatchTube.BACK if inverse else DispatchTube.INK
	tube.clear(DispatchTube.INK if inverse else DispatchTube.BACK)
	tube.text("STRIKE", Vector2(28, 70), 158, ink)
	tube.text("LEVEL %d" % page.strike, Vector2(28, 262), 110, ink)


## Where to go, never what to bring: a station may ask for more than a line can hold.
func _draw_stations() -> void:
	tube.clear()
	tube.bar(Rect2(0, 0, 640, 96), DispatchTube.INK)
	tube.text("STRIKE" if page.strike else "QUOTA", Vector2(28, 4), 64, DispatchTube.BACK)
	tube.text("LEVEL %d" % page.strike if page.strike else page.quota, Vector2(28, 4), 64, DispatchTube.BACK, true)
	if page.rows.is_empty(): tube.text("NO STATIONS", Vector2(28, 220), 80, DispatchTube.DIM)
	for i in page.rows.size():
		var top: int = 100 + i * 124
		if i > 0: tube.bar(Rect2(28, top, 584, 4), DispatchTube.DIM)
		tube.text(page.rows[i][0], Vector2(28, top - 5), 96, DispatchTube.INK)
		tube.text(page.rows[i][1], Vector2(204, top + 7), 80, DispatchTube.INK)
		tube.text(page.rows[i][2], Vector2(28, top + 7), 80, DispatchTube.DIM, true)


func aims_at_key(point: Vector3) -> bool:
	return (_key.global_transform * _key.get_aabb()).grow(KEY_MARGIN).has_point(point)


func use_panel(player: Node3D, point: Vector3) -> void:
	if aims_at_key(point): repeat()
	else: open(player)


func interact(player: Node3D) -> String:
	if not is_fixed: return super.interact(player)
	open(player)
	return ""


func open(player: Node3D) -> void:
	if not powered or ui.visible or not player.can_use_hands() or not player.enter_ui_mode(): return
	current_user = player
	player.grab_started.connect(_close)
	player.tree_exiting.connect(_close)
	ui.open()


func _close() -> void:
	if ui != null and ui.visible: ui.visible = false
	if is_instance_valid(current_user):
		current_user.grab_started.disconnect(_close)
		current_user.tree_exiting.disconnect(_close)
		current_user.exit_ui_mode()
	current_user = null


## The supervisor reads the whole list once.
func repeat() -> void:
	tube.press(_key, 0.005)
	var sfx := get_node_or_null("/root/Sfx")
	if sfx: sfx.play(KEY, self, _key.position)
	if not powered or network == null or network.dispatch == null: return
	var speech := SupervisorVoice.record(SupervisorVoice.board(network))
	_voice.stream = speech.clip
	_voice.play()
	BroadcastCaptions.show_for(_voice, speech.caption)


func speaking() -> bool:
	return _voice.playing


func begin_world_transfer() -> void:
	_close()
	super.begin_world_transfer()


func _exit_tree() -> void:
	_close()
	super._exit_tree()
