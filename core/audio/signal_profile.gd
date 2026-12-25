extends Resource
class_name SignalProfile
## Tuning for what the radio bands carry. Times are real seconds, distances metres in world XZ.

@export_group("Programmes")
## Shares of ordinary signals. The rest only have a carrier.
@export_range(0.0, 1.0) var music_share := 0.33
@export_range(0.0, 1.0) var message_share := 0.34
## Entertainment. Only a carrier until its content exists.
@export_range(0.0, 1.0) var show_share := 0.1
@export_range(0.0, 1.0) var morse_share := 0.08
@export_range(0.0, 1.0) var fault_share := 0.06
## Without songs a song's turn is only the silence after it.
@export var songs: Array[AudioStream] = []
@export var song_gap := Vector2(180.0, 360.0)
@export var message_gap := Vector2(30.0, 120.0)
## Air time kept for a station's report, whose wording changes with its demand.
@export var report_slot := 30.0
## Signals start up to this long before the receiver does, so they are out of step.
@export var stagger := 900.0

@export_group("Messages")
## Shares of the signals that carry a message. The rest split evenly between orders and the past.
@export_range(0.0, 1.0) var rule_share := 0.2
@export_range(0.0, 1.0) var clue_share := 0.1
## One signal this close to the opening always reads a rule.
@export var rule_radius := 6000.0
## One signal this close to the opening reads the roster of lost units, the only one in the world.
@export var roster_radius := 15000.0
## Nearest and farthest place a clue points to.
@export var clue_reach := Vector2(1500.0, 5000.0)
## Share of a station's reports that add a giant, while one walks within its broadcast range.
@export_range(0.0, 1.0) var giant_chance := 0.3333
## Times a faulty machine repeats the start of its line.
@export var fault_repeats := Vector2i(4, 8)

@export_group("Wording")
## Word bank lines. {unit} is a call letter and two digits, {station} a station that does not exist,
## {letter} and {digit} one word each, and {a|b} one of the words.
@export var orders := PackedStringArray([
	"all units . maintain assigned route . do not deviate . repeat . do not deviate . end of message .",
	"attention unit {unit} . proceed to relay station {station} . end of message .",
	"all units . maintain vehicle . replacement vehicle not provided .",
	"all units . recover materials along assigned route .",
	"unit {unit} . delivery received . commendation {digit} .",
	"unit {unit} . status lost . replacement assigned .",
	"all units . resupply arrival in zero days .",
	"mission progress nominal . days active nine nine nine nine .",
])
@export var past := PackedStringArray([
	"shelter {letter} {digit} {digit} . status {open|closed} . power {nominal|offline} . bodies {digit} {digit} {digit} .",
	"forecast . heavy {rain|fog} in {two|four|six|eight} hours . evacuation route {open|closed} .",
	"evacuation of shelter {letter} {digit} {digit} complete . bodies received zero .",
])
## Always true.
@export var survival_rules := PackedStringArray([
	"survival rules . do not look at white figures .",
	"survival rules . do not light dark figures .",
])
@export var morse := PackedStringArray(["ALL UNITS HOLD POSITION", "AWAIT RELIEF", "MAINTAIN ROUTE", "SEND BATTERIES", "NO TRAFFIC FOR YOU"])


func gap_after(kind: SignalSchedule.Kind) -> Vector2:
	return song_gap if kind == SignalSchedule.Kind.MUSIC else message_gap
