extends Node
class_name IndoorNoise
## One event per sound in an isolated interior. Loudness is a radius in metres.
signal heard(position: Vector3, loudness: float)

var rules: BunkerEncounterRules

static func at(source: Node3D) -> IndoorNoise:
	if not source.is_inside_tree(): return null
	var domain := WorldActorSnapshot.domain(source)
	if domain == null or (domain != source and not domain.is_ancestor_of(source)): return null
	return domain.get_node_or_null("IndoorNoise") as IndoorNoise

func emit_noise(position: Vector3, loudness: float) -> void:
	if position.is_finite() and is_finite(loudness) and loudness > 0.0:
		heard.emit(position, loudness)
