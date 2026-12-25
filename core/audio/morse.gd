class_name Morse
## Keys a text as a tone in the word bank's PCM format.

const DOT := 0.09
const PITCH := 850.0
const RATE := 16000
const RAMP := 0.005
const CODE := {
	"A": ".-", "B": "-...", "C": "-.-.", "D": "-..", "E": ".", "F": "..-.", "G": "--.", "H": "....", "I": "..",
	"J": ".---", "K": "-.-", "L": ".-..", "M": "--", "N": "-.", "O": "---", "P": ".--.", "Q": "--.-", "R": ".-.",
	"S": "...", "T": "-", "U": "..-", "V": "...-", "W": ".--", "X": "-..-", "Y": "-.--", "Z": "--..",
}


## Dots of tone (positive) and silence (negative), with 1, 3 or 7 dots between marks, letters and words.
static func keyed(text: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	for letter in text.to_upper():
		if letter == " ":
			if not out.is_empty(): out[-1] = -7
			continue
		for mark: String in CODE.get(letter, ""):
			out.append(1 if mark == "." else 3)
			out.append(-1)
		if not out.is_empty(): out[-1] = -3
	return out


static func duration(text: String) -> float:
	var dots := 0
	for length in keyed(text): dots += absi(length)
	return dots * DOT


static func clip(text: String) -> AudioStreamWAV:
	var data := PackedByteArray()
	var marks := {1: _mark(1), 3: _mark(3)}
	for length in keyed(text):
		if length > 0: data.append_array(marks[length])
		else:
			var silence := PackedByteArray()
			silence.resize(-length * int(DOT * RATE) * 2)
			data.append_array(silence)
	var result := AudioStreamWAV.new()
	result.format = AudioStreamWAV.FORMAT_16_BITS
	result.mix_rate = RATE
	result.data = data
	return result


static func _mark(dots: int) -> PackedByteArray:
	var count := dots * int(DOT * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var edge := minf(1.0, mini(i, count - i) / (RAMP * RATE))
		data.encode_s16(i * 2, roundi(sin(TAU * PITCH * i / RATE) * edge * 4500.0))
	return data
