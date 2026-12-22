class_name SupervisorVoice
## Token lines the supervisor reads from the word bank, shared by the station terminal and the RV screen.

const BANK: WordBank = preload("res://assets/audio/dispatch_voice/word_bank.tres")
const WORD_GAP := 0.07
const STOP_GAP := 0.55 ## Also how long a line stays up after its last word.
## How each demand is said; every word must be in the word bank.
const SPOKEN := {
	"Gasoline Can": "gasoline", "Battery": "battery", "Engine Repair Kit": "engine repair kit",
	"Flashlight": "flashlight", "Road Flare": "road flare", "Pistol Ammo": "pistol ammunition",
	"Bandage": "bandage", "Duct Tape": "duct tape", "Tire Patch Kit": "tire patch kit",
}
const BEARINGS := ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]


## Joins lines into one clip: {clip, lines: [{text, until}], caption}. Empty when nothing can be said.
static func record(lines: PackedStringArray) -> Dictionary:
	var data := PackedByteArray()
	var clip: AudioStreamWAV
	var parts: Array[Dictionary] = []
	for line in lines:
		var tokens := WordBank.tokenize(line)
		var part := BANK.compose(tokens, WORD_GAP, STOP_GAP)
		if part == null: continue
		clip = part
		data.append_array(part.data)
		parts.append({"text": WordBank.caption(tokens), "until": data.size() / 2.0 / part.mix_rate})
	if clip == null: return {}
	clip.data = data
	return {"clip": clip, "lines": parts, "caption": " ".join(parts.map(func(part: Dictionary) -> String: return part.text))}


static func digits(value: int) -> String:
	return " ".join(Array(str(value).split("")).map(func(digit: String) -> String: return WordBank.DIGITS[digit.to_int()]))


## "K7" reads "kilo seven".
static func code(station: String) -> String:
	if station.length() < 2: return ""
	return "%s %s" % [WordBank.LETTERS[station.unicode_at(0) - 65], digits(station.substr(1).to_int())]


static func demand(item: String, count: int) -> String:
	return "%s . %s ." % [SPOKEN.get(item, "item"), digits(count)]


static func quota(network: DispatchNetwork) -> String:
	if network.dispatch == null: return "end of message ."
	var state := network.dispatch.quota
	if state.phase == DispatchQuota.Phase.STRIKE: return "strike authorized . level %s ." % digits(state.strike_level)
	if state.phase == DispatchQuota.Phase.WARNING: return "warning . quota overdue ."
	var hours := ceili(state.remaining(network.now()) / DispatchProfile.HOUR)
	return "quota %s days %s hours ." % [digits(hours / 24), digits(hours % 24)]


## The whole list: quota, then every station with its direction and demand.
static func board(network: DispatchNetwork) -> PackedStringArray:
	var lines := PackedStringArray([quota(network)])
	if network.list.is_empty(): lines.append("no new demands .")
	for row in network.list:
		lines.append("station %s . %s . %s" % [code(row.code), BEARINGS[row.bearing],
			demand("Battery" if row.power else row.item, network.wanted(row))])
	return lines
