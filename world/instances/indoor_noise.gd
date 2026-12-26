extends Node
class_name IndoorNoise
## One event per sound in an isolated interior. Loudness is a radius in metres.
signal heard(position: Vector3, loudness: float)
## Quiet footsteps. Only something that lives by its ears listens for these.
signal stepped(position: Vector3, loudness: float)

var rules: BunkerEncounterRules
## The room with water falling through its ceiling, if this interior has one.
var downpour: BunkerDownpour

static func at(source: Node3D) -> IndoorNoise:
	if not source.is_inside_tree(): return null
	var domain := WorldActorSnapshot.domain(source)
	if domain == null or (domain != source and not domain.is_ancestor_of(source)): return null
	return domain.get_node_or_null("IndoorNoise") as IndoorNoise

## Whether falling water covers footsteps at this point. Louder noises still carry.
func covers_steps(position: Vector3) -> bool:
	return downpour != null and downpour.covers(position)

func emit_noise(position: Vector3, loudness: float) -> void:
	if position.is_finite() and is_finite(loudness) and loudness > 0.0:
		heard.emit(position, loudness)

func emit_step(position: Vector3, loudness: float) -> void:
	if position.is_finite() and is_finite(loudness) and loudness > 0.0:
		stepped.emit(position, loudness)
