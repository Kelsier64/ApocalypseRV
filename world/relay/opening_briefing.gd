class_name OpeningBriefing
## One continuous recording keeps the tape slip, ident and supervisor in sync.

const CLIP := preload("res://assets/audio/dispatch_speaker/welcome_driver.wav")
const ORDER := "follow the red lights ."
const ORDER_START := 34.04
const ORDER_END := 35.40 # Before the receiver clicks off.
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
	28.58: "Vehicle repair required.",
	30.61: "Replacement parts available at the nearest relay station.",
	ORDER_START: "Follow the red lights.",
	ORDER_END: "",
}


static func caption_at(seconds: float) -> String:
	var text := ""
	for start: float in CUES:
		if start > seconds: break
		text = CUES[start]
	return text


## Repeat the same sentence with the normal reminder ident, without replaying the tape.
static func reminder() -> Dictionary:
	var clip := AudioStreamWAV.new()
	clip.format = CLIP.format
	clip.mix_rate = CLIP.mix_rate
	clip.data = SupervisorVoice.IDENT.data + CLIP.data.slice(
		roundi(ORDER_START * CLIP.mix_rate) * 2, roundi(ORDER_END * CLIP.mix_rate) * 2)
	return {"clip": clip, "caption": CUES[ORDER_START]}
