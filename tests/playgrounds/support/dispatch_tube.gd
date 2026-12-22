class_name DispatchTube
extends Node
## Sample picture and lamp for one of the network's CRT devices, until the equipment draws its own.

const GLASS := preload("res://assets/models/dispatch_network/crt_glass.gdshader")
const BACK := Color("07110d")
const INK := RVTerminalTheme.NET
const DIM := Color("659286")

var page := Control.new()
var glass := ShaderMaterial.new()
var lens: StandardMaterial3D
var lens_energy: float
var powered := true


## Takes over the device's Screen and PilotLens nodes.
func attach(device: Node3D) -> void:
	device.add_child(self)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 480)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	viewport.add_child(page)
	glass.shader = GLASS
	glass.set_shader_parameter("page", viewport.get_texture())
	(device.get_node("Screen") as MeshInstance3D).set_surface_override_material(0, glass)
	var lamp := device.get_node("PilotLens") as MeshInstance3D
	lens = lamp.get_active_material(0).duplicate()
	lens_energy = lens.emission_energy_multiplier
	lamp.set_surface_override_material(0, lens)


func power(on: bool) -> void:
	powered = on
	glass.set_shader_parameter("power", 1.0 if on else 0.0)


func lamp(on: bool) -> void:
	lens.emission_energy_multiplier = lens_energy if powered and on else 0.0


func clear(back := BACK) -> void:
	for child in page.get_children(): child.free()
	bar(Rect2(0, 0, 640, 480), back)


func bar(rect: Rect2, color: Color) -> void:
	var fill := ColorRect.new()
	fill.color = color
	fill.position = rect.position
	fill.size = rect.size
	page.add_child(fill)


func text(line: String, at: Vector2, size: int, color: Color, right := false) -> void:
	var label := Label.new()
	label.text = line
	label.add_theme_font_override("font", RVTerminalTheme.FONT)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.position = at
	if right:
		label.size.x = 640 - at.x * 2
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	page.add_child(label)


func press(key: Node3D, travel: float) -> void:
	var stroke := create_tween()
	stroke.tween_property(key, "position:z", -travel, 0.06).as_relative()
	stroke.tween_property(key, "position:z", travel, 0.12).as_relative()
