extends PlayerControls
class_name RemoteControls
## A teammate's controls. Their own machine reports what is held; nothing here touches this screen.

var held: Dictionary[StringName, float] = {}
var keys: Dictionary[int, bool] = {}
var _fresh: Dictionary[StringName, bool] = {}
var _captured := true

func is_local() -> bool: return false

## Replaces everything held. An action that was up counts as just pressed until the next end_tick().
func hold(actions: Dictionary[StringName, float]) -> void:
	for action in actions:
		if not held.has(action): _fresh[action] = true
	held = actions

func end_tick() -> void: _fresh.clear()

func pressed(action: StringName) -> bool: return held.get(action, 0.0) > 0.0
func just_pressed(action: StringName) -> bool: return _fresh.has(action)
func strength(action: StringName) -> float: return held.get(action, 0.0)
func key_down(key: Key) -> bool: return keys.get(key, false)
func button_down(_button: MouseButton) -> bool: return false

func direction() -> Vector2:
	return Vector2(strength(&"move_right") - strength(&"move_left"), strength(&"move_back") - strength(&"move_forward")).limit_length()

func capture_mouse() -> void: _captured = true
func free_mouse() -> void: _captured = false
func mouse_captured() -> bool: return _captured
func take_view(_camera: Camera3D) -> void: pass
