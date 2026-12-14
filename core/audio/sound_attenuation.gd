class_name SoundAttenuation
extends Resource
## Distance falloff shared by every sound of one kind. Presets live in
## assets/audio/attenuation/: near for hand-sized actions, vehicle for the RV and
## mounted equipment, loud for gunshots and explosions, distant for ambience heard
## from tens of metres away.

@export_range(0.1, 100.0) var unit_size := 2.0
@export_range(1.0, 1000.0) var max_distance := 18.0

## Godot caps the sum of source gain and inverse-distance gain. Keep the
## proximity boost relative to the mix, even for a sound at the listener.
const NEAR_BOOST_DB := 3.0


static func set_level_db(player: AudioStreamPlayer3D, level_db: float, ceiling_db := 3.0) -> void:
	player.volume_db = level_db
	player.max_db = minf(ceiling_db, level_db + NEAR_BOOST_DB)


func apply(player: AudioStreamPlayer3D) -> void:
	player.unit_size = unit_size
	player.max_distance = max_distance
