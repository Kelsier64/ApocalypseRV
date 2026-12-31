class_name OpeningBriefing
## One continuous recording keeps the tape slip, ident and supervisor in sync.

const CLIP := preload("res://assets/audio/dispatch_speaker/welcome_driver.wav")
const REPAIR_START := 28.58
const PARTS_START := 30.61
const REPEAT := 45.0
const ORDER := "follow the red lights ."
const ORDER_START := 32.80
const ORDER_END := 34.16 # Before the receiver clicks off.
const CUES := {
	2.54: "Welcome, driver!",
	4.10: "On behalf of the Emergency Logistics Network,",
	7.26: "thank you for doing your part.",
	9.29: "This vehicle will be your home until the end of the war.",
	13.55: "Every delivery brings us one step closer to victory.",
	17.40: "Together, we'll get through this.",
	19.81: "And soon, we'll all be home again.",
	22.32: "Home again... home... home...",
	23.756: "",
	26.541: "Driver replacement complete.",
	REPAIR_START: "Vehicle repair required.",
	PARTS_START: "Replacement parts at the station.",
	ORDER_START: "Follow the red lights.",
	ORDER_END: "",
}


static func caption_at(seconds: float, cues: Dictionary = CUES) -> String:
	var text := ""
	for start: float in cues:
		if start > seconds: break
		text = cues[start]
	return text


static func record() -> Dictionary:
	return {"clip": CLIP, "caption": "", "cues": CUES}


## The same recording with another repair sentence, for an opening where the vehicle works.
## The line carries the receiver noise and the pause after it, in the recording's format.
static func record_with_repair(line: AudioStreamWAV, text: String) -> Dictionary:
	var clip := AudioStreamWAV.new()
	clip.format = CLIP.format
	clip.mix_rate = CLIP.mix_rate
	clip.data = CLIP.data.slice(0, roundi(REPAIR_START * CLIP.mix_rate) * 2) + line.data \
		+ CLIP.data.slice(roundi(PARTS_START * CLIP.mix_rate) * 2)
	var shift := line.get_length() - (PARTS_START - REPAIR_START)
	var cues := {}
	for start: float in CUES:
		cues[start + shift if start >= PARTS_START else start] = CUES[start]
	cues[REPAIR_START] = text
	return {"clip": clip, "caption": "", "cues": cues}


## Repeat the same sentence with the normal reminder ident, without replaying the tape.
static func reminder() -> Dictionary:
	var clip := AudioStreamWAV.new()
	clip.format = CLIP.format
	clip.mix_rate = CLIP.mix_rate
	clip.data = SupervisorVoice.IDENT.data + CLIP.data.slice(
		roundi(ORDER_START * CLIP.mix_rate) * 2, roundi(ORDER_END * CLIP.mix_rate) * 2)
	return {"clip": clip, "caption": CUES[ORDER_START]}
