class_name TitleLog
extends RefCounted
## What the terminal's jobs write before the title: the checks of the main menu, and how the failure
## screen loses a unit and closes its file. Each line is a list of segments for TitleScreen.put.

const STARTED: Array[Array] = [["Started siren %d.", 1, 60], ["Lit searchlight %d.", 1, 30], ["Armed minefield %d.", 1, 70], ["Heated shelter %d.", 1, 99],
	["Opened route %d.", 1, 40], ["Charged battery %d.", 1, 24], ["Sent rations to station %d.", 100, 999], ["Pumped water to sector %d.", 1, 80],
	["Started curfew in sector %d.", 1, 80], ["Printed ration cards for sector %d.", 1, 80]]
const BROKEN: Array[Array] = [["Siren %d is not responding.", 1, 60], ["Pump %d has no pressure.", 1, 40], ["Battery %d will not charge.", 1, 24],
	["Lost signal from relay %d.", 100, 999], ["Searchlight %d will not turn.", 1, 30], ["Generator %d is out of fuel.", 1, 50],
	["Shelter door %d is stuck open.", 1, 99], ["Fabricator %d is jammed.", 1, 60]]
const NOBODY: Array[Array] = [["No answer from shelter %d.", 1, 99], ["No driver for route %d.", 1, 40], ["No doctor at clinic %d.", 1, 50],
	["No signature for delivery %d.", 8800000, 8899999], ["Rations not collected at station %d.", 100, 999], ["Mail not collected in sector %d.", 1, 80],
	["Guard post %d did not report.", 1, 90], ["Work crew %d did not report.", 1, 60]]
const MIX: Array[int] = [0, 0, 0, 0, 1, 1, 2, 2] ## Half of the checks succeed. The rest is broken machines and missing people.
## Why a unit was not printed again: the word in its record, the line that says so, and whether a fabricator was found first.
const BLOCKED: Dictionary[StringName, Array] = {&"power": ["no power", "Fabricator has no power.", true], &"material": ["no material", "Fabricator has no material.", true],
	&"unfinished": ["not finished", "Fabricator did not finish.", true], &"fabricator": ["no fabricator", "No working fabricator.", false],
	&"vehicle": ["vehicle lost", "Vehicle lost, no fabricator.", false]}


static func tagged(tag: String, color: StringName, text: String) -> Array:
	return ["[", [tag, color], "] " + text]


static func checks(count: int) -> Array[Array]:
	var kinds: Array[Array] = [STARTED, BROKEN, NOBODY]
	var left: Array[Array] = [[], [], []] # No line comes back before the others of its kind had their turn.
	var deal: Array[int] = []
	var lines: Array[Array] = []
	for i in count:
		if deal.is_empty():
			deal = MIX.duplicate()
			deal.shuffle()
		var kind: int = deal.pop_back()
		if left[kind].is_empty():
			left[kind] = kinds[kind].duplicate()
			left[kind].shuffle()
		var entry: Array = left[kind].pop_back()
		var text: String = entry[0] % randi_range(entry[1], entry[2])
		lines.append(tagged("  OK  ", &"ok", text) if kind == 0 else tagged("FAILED", &"bad", text))
	return lines


## The errors of every death's record, cut to what fits this log.
static func body_errors(unit: int) -> Array[Array]:
	var lines: Array[Array] = []
	for entry in DeathLog.new(unit).failure():
		if entry.has("tag"): lines.append(tagged(entry.tag, entry.color, "%s %s." % [entry.verb, entry.about]))
		else: lines.append([[entry.text.get_slice(" op ", 0).get_slice(" ip ", 0), entry.color]])
	return lines


static func write_offs(unit: int, destroyed: bool) -> Array[Array]:
	var lines: Array[Array] = []
	for text: String in ["vehicle: destroyed" if destroyed else "vehicle: written off", "body: written off", "mask: returned to hook", "route: reassigned",
			"next of kin: none on file", "name: none on file", "file: closed"]:
		lines.append([["unit%d.%s" % [unit, text], &"dim"]])
	return lines


## Counts on while nobody plays.
static func last_contact() -> String:
	return "Last contact: %d days ago." % int(Time.get_unix_time_from_system() / 86400.0)
