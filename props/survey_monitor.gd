class_name SurveyMonitor
extends Node3D
## What a survey tablet plays while its Audio is on: static and a tuning tone, or the programme of a
## relay station on the air. The supervisor never comes through here, and this stays quiet while it speaks.

const BUS := &"Station"
const PITCH := 0.86 ## With the bus filters, tells a station from the supervisor, who shares its words.
const VOICE_DB := -4.0
const REST := 4.0 ## Dead air between two readings of a programme.
const AUDIBLE := Vector2(0.35, 0.9) ## Reception quality over which a voice comes out of the static.
const CAPTIONED := 0.6
const TONE_HOLD := 1.5 ## Seconds the steady tone of a lock stays before it fades.
const TONE_FADE := 1.0 ## Seconds it takes to fade out.

var tone: AudioStreamPlayer3D
var hiss: AudioStreamPlayer3D
var voice: AudioStreamPlayer3D
var station := "" ## Relay station being heard, or empty.
var held := false ## Quiet because the supervisor is speaking.
var _programme := "" ## Lines the voice stream was made from.
var _lines: Array = []
var _length := 0.0
var _caption := ""
var _frame := {}
var _tuning := [] ## Dials of the last reading; turning any brings the lock tone back.
var _steady := 0.0 ## Seconds the lock tone has been heard since then.


func playing() -> bool:
	return hiss != null and (hiss.playing or voice.playing)


## Reads the receiver again. Called with the tablet's own link poll. Static and the
## tuning tone only sound while the tablet is being operated.
func tune(frame: Dictionary, network: DispatchNetwork, supervisor_speaking: bool, operated: bool) -> void:
	if tone == null:
		tone = _player(_loop(false), &"Voice")
		hiss = _player(_loop(true), &"Voice")
		voice = _player(null, BUS)
		voice.pitch_scale = PITCH
	if supervisor_speaking:
		silence()
		held = true
		return
	# A followed signal keeps the speaker; without one, a station fades in while it is tuned.
	var followed: String = frame.get("followed", "")
	var source: String = frame.heard if followed.is_empty() else followed
	station = source if network != null and not source.is_empty() and network.broadcasting(source) else ""
	if station.is_empty(): _stop_voice()
	else: _load(SupervisorVoice.station_report(network, station))
	if not operated:
		_stop_noise()
	elif not hiss.playing:
		tone.play()
		hiss.play()
	held = false
	_mix(frame)


func _process(delta: float) -> void:
	if tone == null or not tone.playing or not _frame.locked: return
	_steady += delta
	_mix_tone()


func silence() -> void:
	held = false
	if tone == null: return
	_stop_noise()
	station = ""
	_stop_voice()


func _mix(frame: Dictionary) -> void:
	_frame = frame
	var quality := _reception()
	var words := smoothstep(AUDIBLE.x, AUDIBLE.y, quality) if not station.is_empty() else 0.0
	tone.pitch_scale = ((554.0 if frame.tone else 370.0) + (1.0 - quality) * 230.0) / 400.0
	var tuning := [frame.get("frequency"), frame.get("azimuth"), frame.get("width"), frame.get("gain")]
	if tuning != _tuning or not frame.locked: _steady = 0.0
	_tuning = tuning
	_mix_tone()
	_level(hiss, linear_to_db(0.002 if frame.locked and station.is_empty() else 0.08 * (1.0 - quality) + 0.01))
	_level(voice, VOICE_DB + linear_to_db(maxf(0.00001, words)))
	_show(_line() if quality >= CAPTIONED else "")


func _mix_tone() -> void:
	var quality := _reception()
	var words := smoothstep(AUDIBLE.x, AUDIBLE.y, quality) if not station.is_empty() else 0.0
	var held_back := 1.0 - smoothstep(TONE_HOLD, TONE_HOLD + TONE_FADE, _steady)
	_level(tone, linear_to_db(maxf(0.00001, quality * 0.055 * (1.0 - words) * held_back)))


# The sector may point elsewhere: a followed station stays clear.
func _reception() -> float:
	return 1.0 if not station.is_empty() and station == _frame.get("followed", "") else float(_frame.quality)


func _stop_noise() -> void:
	tone.stop()
	hiss.stop()
	_steady = 0.0


func _level(player: AudioStreamPlayer3D, db: float) -> void:
	SoundAttenuation.set_level_db(player, db, 0.0)


## The programme repeats on its own clock, so tuning in lands anywhere in it. After the supervisor it starts over.
func _load(lines: PackedStringArray) -> void:
	var programme := "\n".join(lines)
	if programme != _programme:
		var speech := SupervisorVoice.record(lines, SupervisorVoice.ident(PITCH))
		if speech.is_empty(): return
		var clip: AudioStreamWAV = speech.clip
		var data := clip.data
		data.resize(data.size() + int(REST * clip.mix_rate) * 2)
		clip.data = data
		clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
		clip.loop_end = data.size() / 2
		voice.stop()
		voice.stream = clip
		_programme = programme
		_lines = speech.lines
		_length = clip.loop_end / float(clip.mix_rate)
	if not voice.playing: voice.play(0.0 if held else fposmod(Time.get_ticks_msec() / 1000.0 * PITCH + absi(station.hash()) % 100, _length))


func _stop_voice() -> void:
	if voice == null: return
	voice.stop()
	_programme = ""
	_show("")


func _line() -> String:
	if not voice.playing: return ""
	var at := fposmod(voice.get_playback_position(), _length)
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
