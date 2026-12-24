class_name SupervisorVoice
## Token lines the supervisor reads from the word bank, shared by the station terminal and the RV screen.

const BANK: WordBank = preload("res://assets/audio/dispatch_voice/word_bank.tres")
const ALERT := preload("res://assets/audio/dispatch_speaker/alert.wav") ## In the bank's PCM format.
const IDENT := preload("res://assets/audio/dispatch_speaker/ident.wav") ## Same format.
const WORD_GAP := 0.07
const STOP_GAP := 0.55 ## Also how long a line stays up after its last word.
## How each demand is said; every word must be in the word bank.
const SPOKEN := {
	"Gasoline Can": "gasoline", "Battery": "battery", "Engine Repair Kit": "engine repair kit",
	"Flashlight": "flashlight", "Road Flare": "road flare", "Pistol Ammo": "pistol ammunition",
	"Bandage": "bandage", "Duct Tape": "duct tape", "Tire Patch Kit": "tire patch kit",
	"Large Capacity Battery": "large capacity battery", "Upgraded Engine": "upgraded engine",
}
const BEARINGS := ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]


## Joins lines into one clip: {clip, lines: [{text, until}], caption}. Empty when nothing can be said.
## `lead` is a tone in the bank's format to put first; it gets a line without words.
static func record(lines: PackedStringArray, lead := PackedByteArray()) -> Dictionary:
	var data := lead.duplicate()
	var clip: AudioStreamWAV
	var parts: Array[Dictionary] = []
	if not lead.is_empty(): parts.append({"text": "", "until": lead.size() / 2.0 / IDENT.mix_rate})
	for line in lines:
		var tokens := WordBank.tokenize(line)
		var part := BANK.compose(tokens, WORD_GAP, STOP_GAP)
		if part == null: continue
		clip = part
		data.append_array(part.data)
		parts.append({"text": WordBank.caption(tokens), "until": data.size() / 2.0 / part.mix_rate})
	if clip == null: return {}
	clip.data = data
	return {"clip": clip, "lines": parts, "caption": " ".join(parts.map(func(part: Dictionary) -> String: return part.text)).strip_edges()}


## The network ident, squeezed so that it keeps its own pitch on a player running at `pitch`.
static func ident(pitch := 1.0) -> PackedByteArray:
	if pitch == 1.0: return IDENT.data
	var data := PackedByteArray()
	data.resize(int(IDENT.data.size() / 2 * pitch) * 2)
	for i in data.size() / 2:
		var at := i / pitch
		var from := IDENT.data.decode_s16(int(at) * 2)
		var to := IDENT.data.decode_s16(mini(int(at) + 1, IDENT.data.size() / 2 - 1) * 2)
		data.encode_s16(i * 2, roundi(lerpf(from, to, fposmod(at, 1.0))))
	return data


## Puts the network ident in front of a spoken clip.
static func opened(clip: AudioStreamWAV) -> AudioStreamWAV:
	if clip != null: clip.data = IDENT.data + clip.data
	return clip


## How a station names itself, after its ident.
static func sign_on(network: DispatchNetwork, id: String) -> String:
	return "relay station %s . online ." % code(network.code(id))


static func digits(value: int) -> String:
	return " ".join(Array(str(value).split("")).map(func(digit: String) -> String: return WordBank.DIGITS[digit.to_int()]))


## "K7" reads "kilo seven".
static func code(station: String) -> String:
	if station.length() < 2: return ""
	return "%s %s" % [WordBank.LETTERS[station.unicode_at(0) - 65], digits(station.substr(1).to_int())]


static func demand(item: String, count: int) -> String:
	return "%s . %s ." % [SPOKEN.get(item, "item"), digits(count)]


static func unlocked(item: String) -> PackedStringArray:
	return PackedStringArray(["fabrication authorized .", "%s ." % SPOKEN.get(item, "item")])


## Reads a WorldWeather.forecast record; an empty one reports nothing ahead.
static func forecast(ahead: Dictionary) -> String:
	if ahead.is_empty(): return "forecast . nominal ."
	return "forecast . %s in %s hours ." % [" . ".join(severe(ahead.weather)), digits(hours_until(ahead))]


static func severe(weather: Vector3) -> PackedStringArray:
	var result := PackedStringArray()
	if weather.y >= 2.0: result.append("heavy rain")
	if weather.z >= WorldWeather.FOG_HEAVY: result.append("heavy fog")
	return result


static func hours_until(ahead: Dictionary) -> int:
	return maxi(1, roundi(ahead.seconds / DispatchProfile.HOUR))


static func quota(network: DispatchNetwork) -> String:
	if network.dispatch == null: return "end of message ."
	var state := network.dispatch.quota
	if state.under_strike(): return "strike authorized ."
	if state.phase == DispatchQuota.Phase.WARNING: return "warning . quota overdue ."
	var hours := ceili(state.remaining(network.now()) / DispatchProfile.HOUR)
	return "quota %s days %s hours ." % [digits(hours / 24), digits(hours % 24)]


static func due(hours: int) -> PackedStringArray:
	return PackedStringArray(["warning . quota ends in %s hours ." % digits(hours), "delivery required ."])


static func overdue(network: DispatchNetwork) -> PackedStringArray:
	return PackedStringArray([quota(network), "delivery required immediately ."])


static func new_demands(network: DispatchNetwork, rows: Array[Dictionary]) -> PackedStringArray:
	var lines := PackedStringArray(["new demands on file ."])
	for row in rows: lines.append(_entry(network, row))
	return lines


## What a station itself transmits: its own name and state, not the supervisor's record of it.
static func station_report(network: DispatchNetwork, id: String) -> PackedStringArray:
	var lines := PackedStringArray([sign_on(network, id)])
	var need := network.need(id)
	lines.append("no new demands ." if need.is_empty() else "demand . " + demand(need.item, need.count))
	lines.append("end of message .")
	return lines


static func _entry(network: DispatchNetwork, row: Dictionary) -> String:
	return "station %s . %s . %s" % [code(row.code), BEARINGS[row.bearing],
		demand("Battery" if row.power else row.item, network.wanted(row))]


## The whole list: quota, then every station with its direction and demand.
static func board(network: DispatchNetwork) -> PackedStringArray:
	var lines := PackedStringArray([quota(network)])
	if network.list.is_empty(): lines.append("no new demands .")
	for row in network.list: lines.append(_entry(network, row))
	return lines
