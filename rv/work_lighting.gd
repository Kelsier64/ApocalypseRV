extends Node3D
var service_lamp: SpotLight3D
@onready var rv: Chassis = get_parent()
func _ready() -> void:
	var bay: Node3D = rv.get_node("EngineBay")
	service_lamp = lamp(self, bay.position + Vector3(-0.48, 0.25, -0.47), 1.8, 3.0)
	service_lamp.look_at_from_position(service_lamp.global_position, bay.global_position)
func lamp(parent: Node3D, at: Vector3, reach: float, energy: float) -> SpotLight3D:
	var light := SpotLight3D.new()
	light.position = at
	light.rotation.x = -PI / 2
	light.light_color = Color("efdbb0")
	light.light_energy = energy
	light.spot_range = reach
	light.spot_angle = 55
	light.shadow_enabled = true
	light.visible = false
	parent.add_child(light)
	return light
func _process(_delta: float) -> void:
	service_lamp.visible = rv.interior_powered.service and rv.engine_bay.hatch_open and rv.has_usable_power()
