extends Node
## RPC endpoints only. The scenario decides what they mean.
var proto: Object

@rpc("any_peer", "call_remote", "unreliable") func state(data: Array) -> void: proto.on_state(data)
@rpc("any_peer", "call_remote", "reliable") func tell(kind: String, data: Variant) -> void: proto.on_tell(kind, data)
func _physics_process(delta: float) -> void: proto.tick(delta)
