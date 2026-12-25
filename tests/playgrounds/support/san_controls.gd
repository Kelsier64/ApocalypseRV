class_name SanControls
extends RefCounted
## Playground tab section that sets SAN and shows what moves it.

static func add(controls: PlaygroundControls, player: CharacterBody3D) -> void:
	controls.section("SAN")
	controls.slider("Set SAN", -100.0, PlayerSurvival.MAX_SAN, 1.0, player.survival.san, func(value: float) -> void: put(player, value))
	controls.readout("SAN", func() -> String: return "%.1f" % player.survival.san)
	controls.readout("Rate now", func() -> String:
		player.sanity.assess(player)
		return "%+.2f per minute" % player.sanity.rate(player.survival.san))
	controls.readout("Reasons", func() -> String:
		return "\n".join(player.sanity.causes.map(func(cause: Array) -> String: return "%s %+.2f" % cause)))
	controls.readout("Strange events", func() -> String: return "x%.1f" % PlayerSanity.strange_event_rate(player))

static func put(player: CharacterBody3D, value: float) -> void:
	player.survival.san = minf(value, PlayerSurvival.MAX_SAN)
	player._update_san_bar()
	player._advance_san_effects(0.0)
