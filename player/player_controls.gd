extends RefCounted
class_name PlayerControls
## What one player is pressing, and whether this machine shows their view.
## The player at this machine reads the keyboard. A teammate's body reads a RemoteControls.

static var _keyboard := PlayerControls.new()

## Controls of any actor that may drive. Fixtures without their own read the keyboard.
static func of(actor: Object) -> PlayerControls:
	var own: Variant = actor.get("controls") if is_instance_valid(actor) else null
	return own if own is PlayerControls else _keyboard

## True for the player at this machine: the one with a screen, a mouse and a HUD here.
func is_local() -> bool: return true

func pressed(action: StringName) -> bool: return Input.is_action_pressed(action)
func just_pressed(action: StringName) -> bool: return Input.is_action_just_pressed(action)
func strength(action: StringName) -> float: return Input.get_action_strength(action)
func key_down(key: Key) -> bool: return Input.is_physical_key_pressed(key)
func button_down(button: MouseButton) -> bool: return Input.is_mouse_button_pressed(button)

func direction() -> Vector2:
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back")

func capture_mouse() -> void: Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
func free_mouse() -> void: Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
func mouse_captured() -> bool: return Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED

func take_view(camera: Camera3D) -> void:
	camera.make_current()
