class_name StrikeEnding
extends CanvasLayer
## The final strike's black screen: everything stops at once, the supervisor files one line, and the
## next unit starts from the opening shelter of a new seed.

const SILENCE := 2.2
const TYPING := 0.045
const READ := 3.2
const FADE := 1.2

var lines := PackedStringArray()
var text := ""
var age := 0.0
var leaving := false
var _label: Label
var _voice := AudioStreamPlayer.new()
var _speech: Dictionary
var _spoken := false
var _shade: ColorRect


func _ready() -> void:
	name = "StrikeEnding"
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	var screen := Control.new()
	screen.theme = RVTerminalTheme.hud(26)
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade = ColorRect.new()
	_shade.color = Color.BLACK
	screen.add_child(_shade)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_color", RVTerminalTheme.NET)
	screen.add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_speech = SupervisorVoice.record(lines)
	text = _speech.get("caption", "")
	_voice.bus = &"UI"
	_voice.stream = _speech.get("clip")
	_voice.volume_db = -6.0
	add_child(_voice)
	# Pausing cuts every sound of the world with the picture.
	get_tree().paused = true


func _process(delta: float) -> void:
	if leaving: return
	age += delta
	if age < SILENCE: return
	if not _spoken:
		_spoken = true
		_voice.play()
	_label.text = text.left(int((age - SILENCE) / TYPING))
	var length: float = _voice.stream.get_length() if _voice.stream != null else 0.0
	if age >= SILENCE + maxf(length, text.length() * TYPING) + READ: _next_unit()


func _input(_event: InputEvent) -> void:
	if not leaving: get_viewport().set_input_as_handled()


## A fresh main scene draws its own seed. The screen stays black until that world can be played.
func _next_unit() -> void:
	leaving = true
	DispatchNetwork.unit = DispatchNetwork.unit % 99 + 1
	_label.text = ""
	var tree := get_tree()
	tree.paused = false
	var old := tree.current_scene
	if old != null and not old.scene_file_path.is_empty(): tree.reload_current_scene()
	else: tree.change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	while tree.current_scene == null or tree.current_scene == old: await tree.process_frame
	var world := tree.current_scene
	if world.has_method("wait_for_play"): await world.wait_for_play()
	var fade := create_tween()
	fade.tween_property(_shade, "color:a", 0.0, FADE)
	fade.tween_callback(queue_free)
