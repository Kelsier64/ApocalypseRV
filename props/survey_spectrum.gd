extends Control
## Continuous spectrum, digit editor and scope share one receiver snapshot.
signal tuned(frequency: int)
signal selected

const PLACES := [1000, 100, 10, 1]
const JADE := Color("99c6b8")
const GRID := Color("263c45")
const WELL := Color("0c171f")
const INSET := 16.0
const PLOT := 70.0
const DIAL := 38.0
const HEIGHT := 195.0
const CELL := 30.0
var digit := 3
var editing := false
var _frame := {}
var _live := false
var _drag := false
var _phase := 0
var _elapsed := 0.0
var _audio: Button
var _tone: AudioStreamPlayer
var _hiss: AudioStreamPlayer

func _ready() -> void:
	custom_minimum_size.y = HEIGHT
	_audio = Button.new()
	_audio.text = "[ Audio off ]"
	_audio.focus_mode = FOCUS_NONE
	_audio.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_audio.add_theme_font_size_override("font_size", 15)
	_audio.pressed.connect(_toggle_audio)
	add_child(_audio)
	_audio.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	_audio.offset_left = -136
	_audio.offset_top = -29
	for state in ["normal", "pressed", "hover", "disabled"]:
		_audio.add_theme_stylebox_override(state, RVTerminalTheme.style(Color("26333c") if state == "hover" else Color.TRANSPARENT, 1))

func show_frame(data: Dictionary, connected: bool, active: bool) -> void:
	_frame = data
	_live = connected
	editing = active and connected
	_audio.disabled = not connected
	if not connected:
		_drag = false
		_stop_audio()
	elif _tone and _tone.playing:
		_mix()
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if connected else CURSOR_ARROW
	queue_redraw()

# Short, seamless loops on the UI bus. Pitch and hiss follow the same response as the scope.
func _loop(noise: bool) -> AudioStreamPlayer:
	var stream := AudioStreamWAV.new()
	stream.mix_rate = 16000
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = stream.mix_rate
	var bytes := PackedByteArray()
	bytes.resize(stream.loop_end * 2)
	var rng := RandomNumberGenerator.new()
	var last := 0.0
	for i in stream.loop_end:
		var value := sin(TAU * 400.0 * i / stream.mix_rate)
		if noise:
			var sample := rng.randf_range(-1, 1)
			value = (sample + last) * 0.5
			last = sample
		bytes.encode_s16(i * 2, roundi(value * 30000))
	stream.data = bytes
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = &"UI"
	add_child(player)
	return player

func _stop_audio() -> void:
	if not _tone or not _tone.playing: return
	_tone.stop()
	_hiss.stop()
	_audio.text = "[ Audio off ]"

func _toggle_audio() -> void:
	if not _live: return
	if _tone and _tone.playing:
		_stop_audio()
		return
	if not _tone:
		_tone = _loop(false)
		_hiss = _loop(true)
	_mix()
	_tone.play()
	_hiss.play()
	_audio.text = "[ Audio on ]"

func _mix() -> void:
	var q: float = _frame.quality
	_tone.pitch_scale = ((554.0 if _frame.tone else 370.0) + (1.0 - q) * 230.0) / 400.0
	_tone.volume_db = linear_to_db(maxf(0.00001, q * 0.055))
	_hiss.volume_db = linear_to_db(0.002 if _frame.locked else 0.08 * (1.0 - q) + 0.01)

func _process(delta: float) -> void:
	if not _live: return
	_elapsed += delta
	if _elapsed >= 0.09:
		_elapsed = 0.0
		_phase += 1
		queue_redraw()

func select_digit(index: int) -> void:
	digit = clampi(index, 0, PLACES.size() - 1)
	selected.emit()
	queue_redraw()

func step(direction: int) -> void:
	if _live: tuned.emit(_frame.frequency + direction * PLACES[digit])

func type_number(value: int) -> void:
	if not _live: return
	var place: int = PLACES[digit]
	var current: int = _frame.frequency
	var next := current + (value - floori(float(current) / place) % 10) * place
	if digit == 0 and value <= 1 and next > SignalSurvey.MAX_FREQ: next = 11000
	if next < SignalSurvey.MIN_FREQ or next > SignalSurvey.MAX_FREQ: return
	tuned.emit(next)
	select_digit(digit + 1)

func _x(frequency: int) -> float:
	return INSET + (size.x - INSET * 2.0) * (frequency - SignalSurvey.MIN_FREQ) / (SignalSurvey.MAX_FREQ - SignalSurvey.MIN_FREQ)

func _seek(x: float) -> void:
	var fraction := clampf((x - INSET) / (size.x - INSET * 2.0), 0, 1)
	select_digit(3)
	tuned.emit(SignalSurvey.MIN_FREQ + roundi(fraction * (SignalSurvey.BINS - 1)) * SignalSurvey.COARSE)

func _digit_x(index: int) -> float:
	return size.x * 0.5 - 84.0 + index * CELL + (16.0 if index >= 2 else 0.0)

func _gui_input(event: InputEvent) -> void:
	if not _live: return
	if event is InputEventMouseMotion and _drag and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_seek(event.position.x)
		return
	if not event is InputEventMouseButton: return
	if event.button_index == MOUSE_BUTTON_LEFT: _drag = false
	if not event.pressed: return
	var p: Vector2 = event.position
	var wheel := 0
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP: wheel = 1
		MOUSE_BUTTON_WHEEL_DOWN: wheel = -1
		MOUSE_BUTTON_LEFT: pass
		_: return
	accept_event()
	if p.y < PLOT:
		if wheel:
			select_digit(3)
			tuned.emit(snappedi(_frame.frequency, SignalSurvey.COARSE) + wheel * SignalSurvey.COARSE)
		else:
			_drag = true
			_seek(p.x)
		return
	if p.y < PLOT + DIAL:
		for i in PLACES.size():
			if p.x >= _digit_x(i) and p.x < _digit_x(i) + CELL:
				select_digit(i)
				break
		if not wheel and (p.x < 48 or p.x > size.x - 48):
			step(-1 if p.x < 48 else 1)
			return
	if wheel: step(wheel)

func _text(x: float, y: float, text: String, color: Color, font := 14) -> void:
	draw_string(RVTerminalTheme.FONT, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font, color)

func _draw() -> void:
	if _frame.is_empty(): return
	var floor_y := PLOT - 21.0
	draw_rect(Rect2(0, 0, size.x, PLOT), WELL)
	for i in 13:
		var x := _x(SignalSurvey.MIN_FREQ + i * 100)
		draw_line(Vector2(x, 3), Vector2(x, floor_y + 3), GRID)
		if i % 2 == 0: _text(x - 12, PLOT - 4, str(101 + i), RVTerminalTheme.DIM, 13)
	for i in 4:
		draw_line(Vector2(INSET, floor_y - i * 12), Vector2(size.x - INSET, floor_y - i * 12), GRID)
	for i in SignalSurvey.BINS:
		var x := _x(SignalSurvey.MIN_FREQ + i * SignalSurvey.COARSE)
		var value: float = _frame.spectrum[i]
		var base := 1 + int(hash(Vector2i(i, _phase >> 2)) % 4 == 0)
		var height := clampi(roundi(value * 10) + base, 1, 11)
		var color := JADE if value > 0.04 and _live else Color("50696d")
		for j in height:
			draw_rect(Rect2(roundf(x) - 1, floor_y - 3 - j * 4, 2, 3), color)
	var cursor := _x(_frame.frequency)
	draw_line(Vector2(cursor, 3), Vector2(cursor, floor_y + 2), RVTerminalTheme.AMBER, 1.5)
	draw_colored_polygon(PackedVector2Array([Vector2(cursor - 6, 2), Vector2(cursor + 6, 2), Vector2(cursor, 9)]), RVTerminalTheme.AMBER)
	_draw_digits()
	_draw_wave()

func _draw_digits() -> void:
	var string := str(_frame.frequency)
	var ink := RVTerminalTheme.CYAN if _live else RVTerminalTheme.DIM
	_text(3, PLOT + 25, "[−]", RVTerminalTheme.INK, 18)
	_text(size.x - 36, PLOT + 25, "[+]", RVTerminalTheme.INK, 18)
	_text(_digit_x(0) - 17, PLOT + 27, "1", ink, 25)
	_text(_digit_x(2) - 17, PLOT + 27, ".", ink, 25)
	for i in PLACES.size():
		var active := editing and i == digit
		var x := _digit_x(i)
		draw_rect(Rect2(x, PLOT + 4, CELL - 2, 30), RVTerminalTheme.AMBER if active else Color("1b3038"))
		_text(x + 6, PLOT + 27, string[i + 1], RVTerminalTheme.BACKGROUND if active else ink, 25)
	_text(_digit_x(3) + CELL + 5, PLOT + 25, "MHz", RVTerminalTheme.DIM, 15)

func _draw_wave() -> void:
	var y := PLOT + DIAL
	var h := HEIGHT - y - 29
	draw_rect(Rect2(0, y, size.x, h), WELL)
	for x in range(0, int(size.x), 22): draw_line(Vector2(x, y), Vector2(x, y + h), GRID)
	for i in 5: draw_line(Vector2(0, y + i * h / 4), Vector2(size.x, y + i * h / 4), GRID)
	var q: float = _frame.quality
	var previous := y + h * 0.5
	for x in range(0, int(size.x), 2):
		var signal_y := sin(x * TAU * (7 if _frame.tone else 5) / size.x + _phase * 0.19)
		var fuzz := float(hash(Vector2i(x, _phase)) % 2000) / 1000.0 - 1.0
		var next := snappedf(y + h * (0.5 + lerpf(fuzz, signal_y, q) * 0.32), 2)
		draw_rect(Rect2(x, minf(previous, next), 2, absf(previous - next) + 2), Color("b1ddbd") if _frame.locked else JADE)
		previous = next
	_text(0, HEIGHT - 9, "RX", RVTerminalTheme.DIM)
	for i in 24:
		var ink := JADE if _frame.locked else RVTerminalTheme.CYAN
		draw_rect(Rect2(24 + i * 5, HEIGHT - 20, 4, 11), ink if i < roundi(_frame.level * 24) else GRID)
	_text(156, HEIGHT - 9, "%3d%%" % roundi(_frame.level * 100), JADE)
