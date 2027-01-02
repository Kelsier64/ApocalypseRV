class_name RunEnding
extends CanvasLayer
## A lost run: picture and sound are cut, the unit goes into the history, and the title screen takes
## over as the failure screen with the real cause. The lost world is freed before that screen shows.

const TITLE := "res://title/title_screen.tscn"
const SILENCE := 2.2

static var fresh := false ## The title still has to show this loss.
static var denied := false ## The unit was lost under a strike, so its reprint is refused.
static var record := {} ## What the unit did, for the failure screen: bodies, deliveries, repaired, and what blocked the reprint.
static var world_scene := "" ## The scene the lost run was played in, so a playground hands over to itself.
var cause := ""
var day := 1
var age := 0.0
var _leaving := false


## The running one, if this run has already been lost. "blocked" is a key of TitleLog.BLOCKED where the caller knows better than the stations.
static func begin(player: Node, why: String, blocked := &"") -> RunEnding:
	var root := player.get_tree().root
	var running := root.get_node_or_null("RunEnding") as RunEnding
	if running != null: return running
	var network := DispatchNetwork.find(player)
	denied = network != null and network.under_strike()
	var quota: DispatchQuota = network.dispatch.quota if network != null and network.dispatch != null else null
	record = {"bodies": maxi(1, network.deaths) if network != null else 1, "deliveries": quota.completed.size() if quota != null else 0,
		"repaired": quota.repaired.size() if quota != null else 0, "blocked": player.recovery.reprint_blocker() if blocked.is_empty() else blocked}
	var day := network.day() if network != null else 1
	if Coop.hosting(): Coop.session.end_run(why, why == player.death_cause, day, denied, record)
	return _open(root, why, day)


## A guest's run ends with the host's, and with the host's account of it.
static func receive(root: Node, why: String, on_day: int, refused: bool, account: Dictionary) -> void:
	if root.get_node_or_null("RunEnding") != null: return
	denied = refused
	record = account
	_open(root, why, on_day)


static func _open(root: Node, why: String, on_day: int) -> RunEnding:
	var ending := RunEnding.new()
	ending.name = "RunEnding"
	ending.cause = why
	ending.day = on_day
	root.add_child(ending)
	return ending


func _ready() -> void:
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	var shade := ColorRect.new()
	shade.color = Color.BLACK
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UnitHistory.lose(cause, day)
	fresh = true
	var scene := get_tree().current_scene
	world_scene = scene.scene_file_path if scene != null else ""
	# Pausing cuts every sound of the world with the picture. Sfx outlives that world, so its
	# one-shots would play on over the failure screen.
	get_node("/root/Sfx").stop_all()
	get_tree().paused = true


func _process(delta: float) -> void:
	if _leaving: return
	age += delta
	if age >= SILENCE: _hand_over()


func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()


func _hand_over() -> void:
	_leaving = true
	var tree := get_tree()
	var old := tree.current_scene
	tree.paused = false
	if Coop.active(): Coop.session.leave()
	tree.change_scene_to_file(TITLE)
	while tree.current_scene == null or tree.current_scene == old: await tree.process_frame
	queue_free()
