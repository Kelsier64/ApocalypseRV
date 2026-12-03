class_name BunkerGenerator
extends StaticBody3D

signal started

const SUPPLIES := {
	"res://props/battery.tscn": "Insert battery",
	"res://props/battery_large.tscn": "Insert battery",
	"res://props/gas_can.tscn": "Pour gasoline",
}

var running := false

func interaction_hint(player: Node3D) -> String:
	if running: return "Generator running"
	return SUPPLIES.get(player.inventory.active_item().get("scene_path", ""), "Hold a battery or a full gasoline can")

func interact(player: Node3D) -> void:
	if running or player.get_player_mode() != player.PlayerMode.NORMAL: return
	var item: Dictionary = player.inventory.active_item()
	if not SUPPLIES.has(item.get("scene_path", "")): return
	if not player.can_use_hands(2 if item.is_large else 1): return
	player.consume_active_item()
	running = true
	$Starter.play()
	started.emit()
