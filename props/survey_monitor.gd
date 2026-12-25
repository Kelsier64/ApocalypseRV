class_name SurveyMonitor
extends Node3D
## What a survey tablet plays while its Audio is on: static and a tuning tone, or the programme of the
## signal it hears. The supervisor never comes through here, and this stays quiet while it speaks.

const BUS := &"Station"
const BAND := &"Band" ## Ordinary signals, narrower and duller than a station.
const PITCH := 0.86 ## With the bus filters, tells a station from the supervisor, who shares its words.
const VOICE_DB := -4.0
const FADE := 1.0 ## Seconds a segment takes to come up from its start.
const TAIL := 1.0 ## How long a clip may run into the gap after it before it is cut.
const AUDIBLE := Vector2(0.35, 0.9) ## Reception quality over which a voice comes out of the static.
const CAPTIONED := 0.6
const TONE_HOLD := 1.5 ## Seconds the steady tone of a lock stays before it fades.
const TONE_FADE := 1.0 ## Seconds it takes to fade out.

var tone: AudioStreamPlayer3D
var hiss: AudioStreamPlayer3D
var voice: AudioStreamPlayer3D
var heard := "" ## Signal being heard, or empty.
var _playing := [] ## Signal and start of the segment the voice stream was made from.
var _finished := false ## That clip has played to its end.
var _lines: Array = []
var _caption := ""
var _frame := {}
var _tuning := [] ## Dials of the last reading; turning any brings the lock tone back.
var _steady := 0.0 ## Seconds the lock tone has been heard since then.


func playing() -> bool:
	return hiss != null and (hiss.playing or voice.playing)


## Reads the receiver again. Called with the tablet's own link poll. Static and the
## tuning tone only sound while the tablet is being operated.
func tune(frame: Dictionary, programmes: SignalProgrammes, network: DispatchNetwork, supervisor_speaking: bool, operated: bool) -> void:
	if tone == null:
		tone = _player(_loop(false), &"Voice")
		hiss = _player(_loop(true), &"Voice")
		voice = _player(null, BUS)
		voice.finished.connect(func() -> void: _finished = true)
	# A followed signal keeps the speaker; without one, a programme fades in while it is tuned.
	var followed: String = frame.get("followed", "")
	heard = frame.heard if followed.is_empty() else followed
	if supervisor_speaking:
		_stop_noise()
		_stop_voice()
		return
	if followed.is_empty() and frame.quality < AUDIBLE.x: _stop_voice()
	else: _follow(programmes, network)
	if not operated:
		_stop_noise()
	elif not hiss.playing:
		tone.play()
		hiss.play()
	_mix(frame)


func _process(delta: float) -> void:
	if tone == null or _frame.is_empty(): return
	if voice.playing: _mix_voice()
	if not tone.playing or not _frame.locked: return
	_steady += delta
	_mix_tone()


func silence() -> void:
	if tone == null: return
	_stop_noise()
	heard = ""
	_stop_voice()


func _mix(frame: Dictionary) -> void:
	_frame = frame
	var quality := _reception()
	tone.pitch_scale = ((554.0 if frame.tone else 370.0) + (1.0 - quality) * 230.0) / 400.0
	var tuning := [frame.get("frequency"), frame.get("azimuth"), frame.get("width"), frame.get("gain")]
	if tuning != _tuning or not frame.locked: _steady = 0.0
	_tuning = tuning
	_mix_tone()
	_level(hiss, linear_to_db(0.002 if frame.locked and not voice.playing else 0.08 * (1.0 - quality) + 0.01))
	_mix_voice()
	_show(_line() if quality >= CAPTIONED else "")


func _mix_tone() -> void:
	var held_back := 1.0 - smoothstep(TONE_HOLD, TONE_HOLD + TONE_FADE, _steady)
	_level(tone, linear_to_db(maxf(0.00001, _reception() * 0.055 * (1.0 - _words()) * held_back)))


# A segment heard from its start comes up slowly; one tuned in halfway is already there.
func _mix_voice() -> void:
	var risen := smoothstep(0.0, FADE, voice.get_playback_position() / voice.pitch_scale)
	_level(voice, VOICE_DB + linear_to_db(maxf(0.00001, _words() * risen)))


## How clearly the programme comes out of the static, from 0 to 1.
func _words() -> float:
	return smoothstep(AUDIBLE.x, AUDIBLE.y, _reception()) if voice.playing else 0.0


# The sector may point elsewhere: the programme of a followed signal stays clear.
func _reception() -> float:
	return 1.0 if voice.playing and heard == _frame.get("followed", "") else float(_frame.quality)


func _stop_noise() -> void:
	tone.stop()
	hiss.stop()
	_steady = 0.0


func _level(player: AudioStreamPlayer3D, db: float) -> void:
	SoundAttenuation.set_level_db(player, db, 0.0)


## Joins the programme wherever it is by now. Nothing on the air waits for a listener.
func _follow(programmes: SignalProgrammes, network: DispatchNetwork) -> void:
	var segment := programmes.now(heard, network) if not heard.is_empty() else null
	if segment == null:
		_stop_voice()
		return
	var since := programmes.clock - segment.start
	if not segment.speaks():
		if _playing.is_empty() or _playing[0] != heard or since > TAIL: _stop_voice()
		return
	if _playing != [heard, segment.start]:
		var speech := programmes.speech(heard, segment, network)
		var station := segment.kind == SignalSchedule.Kind.REPORT
		voice.stop()
		_playing = [heard, segment.start]
		_finished = speech.is_empty()
		if _finished: return
		voice.stream = speech.clip
		voice.bus = BUS if station else BAND
		voice.pitch_scale = PITCH if station else SignalBulletins.PITCH
		_lines = speech.lines
	var from := since * voice.pitch_scale
	if not voice.playing and not _finished and from < voice.stream.get_length(): voice.play(from)


func _stop_voice() -> void:
	if voice == null: return
	voice.stop()
	_show("")


func _line() -> String:
	if not voice.playing: return ""
	var at := voice.get_playback_position()
	for line: Dictionary in _lines:
		if at < line.until: return line.text
	return ""


func _show(text: String) -> void:
	if text == _caption: return
	_caption = text
	BroadcastCaptions.show_for(voice, text)


func _player(stream: AudioStream, bus: StringName) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = bus
	player.unit_size = 1.4
	player.max_distance = 14.0
	add_child(player)
	return player


# Short, seamless loops. Pitch and hiss follow the same response as the scope.
func _loop(noise: bool) -> AudioStreamWAV:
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
	return stream
