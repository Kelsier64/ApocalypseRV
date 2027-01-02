extends Node
class_name CoopTestMeeting
## Lets co-op test processes wait for each other and hand in their results.
var failures: Array[String] = []
var reports := 0
var _seen := {}
var _values := {}

func arrive(title: String) -> void:
	_mark(title)
	_mark.rpc(title)

func count(title: String) -> int: return _seen.get(title, {}).size()

func publish(title: String, value: Variant) -> void: _publish.rpc(title, value)
func published(title: String) -> Variant: return _values.get(title)

@rpc("any_peer", "call_remote", "reliable") func _publish(title: String, value: Variant) -> void: _values[title] = value

func report(found: Array[String]) -> void: _report.rpc_id(1, found)

@rpc("any_peer", "call_remote", "reliable") func _mark(title: String) -> void:
	_seen.get_or_add(title, {})[multiplayer.get_remote_sender_id()] = true

@rpc("any_peer", "call_remote", "reliable") func _report(found: Array) -> void:
	failures.append_array(found)
	reports += 1
