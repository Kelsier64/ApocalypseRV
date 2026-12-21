extends CanvasLayer
class_name BroadcastCaptions
## Screen-space captions for the dispatch voice. Off unless the "captions" setting is on;
## shown only while the speaking player is playing and the camera is within its range.
const NODE_NAME := &"BroadcastCaptions"
# Leave room for the vitals even at the minimum logical width of 960.
const PANEL_WIDTH := 448.0
const TOP_MARGIN := 8.0

var source: AudioStreamPlayer3D
var text := ""
var _lines: Dictionary[int, String] = {}
var _panel: PanelContainer
var _label: Label

static func show_for(player: AudioStreamPlayer3D, line: String) -> void:
	if player == null or not player.is_inside_tree(): return
	var root := player.get_tree().root
	var captions := root.get_node_or_null(NodePath(NODE_NAME)) as BroadcastCaptions
	if captions == null:
		if line.is_empty(): return
		captions = BroadcastCaptions.new()
		captions.name = NODE_NAME
		root.add_child(captions)
	if line.is_empty(): captions._lines.erase(player.get_instance_id())
	else: captions._lines[player.get_instance_id()] = line
	captions._refresh()

static func enabled(tree: SceneTree) -> bool:
	var settings := tree.root.get_node_or_null("GameSettings")
	return settings != null and bool(settings.get_setting(&"captions"))

func _ready() -> void:
	# The root window composites the POI texture at layer 20 and settings at 60.
	layer = 25
	var screen := Control.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	var top := VBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.offset_left = -PANEL_WIDTH / 2.0
	top.offset_right = PANEL_WIDTH / 2.0
	top.offset_top = TOP_MARGIN
	top.offset_bottom = TOP_MARGIN
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.theme = RVTerminalTheme.hud(18)
	var background := RVTerminalTheme.box(Color(0.06, 0.08, 0.1, 0.62), Color.TRANSPARENT, 8)
	background.content_margin_top = 5
	background.content_margin_bottom = 5
	_panel.add_theme_stylebox_override("panel", background)
	top.add_child(_panel)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override("font_color", RVTerminalTheme.NET)
	_panel.add_child(_label)
	_panel.hide()
	HUDVisibility.attach(self)
	UILayout.attach(self, screen)

func _process(_delta: float) -> void:
	_refresh()

func _refresh() -> void:
	if not is_inside_tree(): return
	if _lines.is_empty() and source == null and not _panel.visible: return
	# A distant receiver or one left on the highway must not take the
	# caption away from a carried radio. Re-evaluate as the listener moves.
	var sfx := get_node("/root/Sfx")
	var camera: Camera3D = sfx.listener_camera()
	var nearest := INF
	source = null
	for id in _lines.keys():
		var player := instance_from_id(id) as AudioStreamPlayer3D
		if not is_instance_valid(player) or not player.is_inside_tree() or not player.playing:
			_lines.erase(id)
			continue
		if not sfx.listening_to(player): continue
		var distance := camera.global_position.distance_to(player.global_position) if camera != null else 0.0
		if player.max_distance > 0.0 and distance >= player.max_distance: continue
		if distance <= nearest:
			nearest = distance
			source = player
	if source != null and text != _lines[source.get_instance_id()]:
		text = _lines[source.get_instance_id()]
		_label.text = text
	_panel.visible = source != null and enabled(get_tree())
