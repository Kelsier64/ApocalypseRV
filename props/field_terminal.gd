extends Item
class_name FieldTerminal
## A handheld map back to the RV. PlayerNavigation keeps what it knows, so item state stays generic.
const SCENE := "res://props/field_terminal.tscn"

@onready var display: SubViewport = $Display
@onready var screen: Control = $Display/Screen

func _ready() -> void:
	super._ready()
	var material := StandardMaterial3D.new()
	material.albedo_texture = display.get_texture()
	material.roughness = 0.38
	material.emission_enabled = true
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	material.emission = Color.WHITE
	material.emission_texture = material.albedo_texture
	material.emission_energy_multiplier = 0.8
	$Visuals/Glass.material_override = material
	set_process(presentation_only and not is_being_placed)

func _process(_delta: float) -> void:
	var holder := _holder()
	if holder == null or not enabled or condition <= 0.0 or not is_visible_in_tree():
		screen.standby()
		return
	var time := ""
	var clock := WorldClock.find(holder)
	if clock != null:
		var minutes := floori(fposmod(clock.elapsed_seconds, WorldClock.DAY_SECONDS) / 60.0)
		time = "%02d:%02d" % [floori(minutes / 60.0), minutes % 60]
	screen.show_map(time, holder.navigation, holder.navigation.record(persistent_id))

func _holder() -> CharacterBody3D:
	var node := get_parent()
	while node != null:
		if node is CharacterBody3D and "held_item_node" in node:
			return node if node.held_item_node == self and not node.is_player_dead else null
		node = node.get_parent()
	return null
