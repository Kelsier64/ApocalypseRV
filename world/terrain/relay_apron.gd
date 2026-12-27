extends Node3D
class_name RelayApron
## Broken paving of a relay station's court and drive, and the door lamp of a
## station that still has power. Purely visual: wheels and feet stay on the
## graded ground below, so no slab on the open way stands above it by more than
## a few centimetres.
const SLAB := 2.9
const TOP := 0.035
## The shell already paves this strip in front of the door.
const THRESHOLD := Rect2(-10.0, 2.6, 20.0, 12.7)
const LAMP := Vector3(-3.0, 8.98, 5.5)
const LAMP_COLOR := Color("ffe3bc")

var _light: SpotLight3D
var _lens: MeshInstance3D

## Worker half: slab geometry in the site's local frame.
static func prepare(grounds: RelayGrounds, abandoned: bool) -> MegashelterKit.Batch:
	var batch := MegashelterKit.Batch.new()
	batch.set_appearance(int(grounds.plan.seed), 0.04)
	var rng := RandomNumberGenerator.new()
	rng.seed = ("relay:apron:%d" % int(grounds.plan.seed)).hash()
	var end: float = grounds.site.footprint.end.y
	if grounds.site.walk > 0.0: end = grounds.court.y + RelayGrounds.COURT + 4.0
	var first := Vector2i(floori(minf(grounds.court.x - 20.0, -8.0) / SLAB), floori(grounds.door.y / SLAB))
	var last := Vector2i(ceili(maxf(grounds.court.x + 20.0, 8.0) / SLAB), floori(end / SLAB))
	for row in range(first.y, last.y):
		for col in range(first.x, last.x):
			var at := (Vector2(col, row) + Vector2.ONE * 0.5) * SLAB
			var roll := rng.randf()
			var split := rng.randf()
			var shade := rng.randf_range(0.66, 0.9)
			var turn := rng.randf_range(-0.025, 0.025)
			var tilt := Vector2(rng.randf_range(-0.16, 0.16), rng.randf_range(-0.16, 0.16))
			var variant := rng.randi_range(0, 63)
			if THRESHOLD.grow(SLAB * 0.5).has_point(at - grounds.door) or grounds.wall(at) < SLAB * 0.6: continue
			var paving := grounds.paving(at)
			if paving > 3.6: continue
			if paving > SLAB * 0.45:
				# Roots lift the slabs that no longer carry traffic.
				if roll < 0.4: _slab(batch, at, Vector2.ONE * SLAB * 0.8, Basis.from_euler(Vector3(tilt.x, turn * 9.0, tilt.y)), 0.06, shade, variant)
				continue
			var keep := lerpf(0.72, 0.5, float(abandoned)) if paving > -2.0 else lerpf(0.95, 0.84, float(abandoned))
			if roll > keep: continue
			var basis := Basis(Vector3.UP, turn)
			if split > 0.36:
				_slab(batch, at, Vector2.ONE * (SLAB - 0.09), basis, 0.0, shade, variant)
				continue
			# A cracked slab: two uneven halves with a gap for weeds.
			var share := lerpf(0.3, 0.7, split / 0.36)
			var width := SLAB - 0.09
			for half in 2:
				var part := width * (share if half == 0 else 1.0 - share) - 0.05
				var offset := (part - width) * 0.5 if half == 0 else (width - part) * 0.5
				_slab(batch, at + Vector2(offset, 0), Vector2(part, width), Basis(Vector3.UP, turn * (3.0 if half == 0 else -2.0)), -0.012 * half, shade, variant + half * 5)
	return batch

static func _slab(batch: MegashelterKit.Batch, at: Vector2, size: Vector2, basis: Basis, lift: float, shade: float, variant: int) -> void:
	batch.add_piece(Transform3D.IDENTITY, {"center": Vector3(at.x, TOP - 0.05 + lift, at.y), "size": Vector3(size.x, 0.1, size.y),
		"material": 0, "bevel": 0.0, "shade": shade, "shape": "paver", "chip_variant": variant, "basis": basis})

static func build(grounds: RelayGrounds, batch: MegashelterKit.Batch, powered: bool) -> RelayApron:
	var result := RelayApron.new()
	result.name = "RelayApron"
	result.transform = grounds.site.building
	var slabs := MeshInstance3D.new()
	slabs.name = "Paving"
	slabs.mesh = batch.mesh()
	slabs.material_override = ModularMegashelter._surface_materials(grounds.plan)[0]
	slabs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	result.add_child(slabs)
	result._add_lamp(Vector3(grounds.door.x, 0, grounds.door.y) + LAMP)
	result.set_powered(powered)
	return result

## One of the canopy's two fixtures still burns, day and night.
func _add_lamp(at: Vector3) -> void:
	_lens = MeshInstance3D.new()
	_lens.name = "Lens"
	var box := BoxMesh.new()
	box.size = Vector3(1.44, 0.03, 0.24)
	_lens.mesh = box
	var glow := StandardMaterial3D.new()
	glow.albedo_color = LAMP_COLOR
	glow.emission_enabled = true
	glow.emission = LAMP_COLOR
	glow.emission_energy_multiplier = 1.6
	_lens.material_override = glow
	_lens.position = at
	add_child(_lens)
	_light = SpotLight3D.new()
	_light.name = "DoorLamp"
	# Leaning out keeps the portal's lintel from cutting the beam.
	_light.transform = Transform3D(Basis.looking_at(Vector3(0, -1, 0.42), Vector3.BACK), at + Vector3(0, -0.1, 0.75))
	_light.light_color = LAMP_COLOR
	_light.light_energy = 9.0
	_light.spot_range = 17.0
	_light.spot_angle = 52.0
	_light.spot_angle_attenuation = 1.4
	_light.spot_attenuation = 1.2
	_light.light_volumetric_fog_energy = 0.14
	_light.shadow_enabled = true
	add_child(_light)

## Repairing a dead station lights its door without clearing the growth.
func set_powered(on: bool) -> void:
	_light.visible = on
	_lens.visible = on
