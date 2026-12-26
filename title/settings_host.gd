extends Node
## Stands in for the player as the settings menu's owner, so the title opens the same menu.

signal closed
@warning_ignore("unused_signal")
signal grab_started ## The menu closes when the player is grabbed. Nothing grabs here.
const MENU := preload("res://player/settings_menu.tscn")
var in_ui_mode := true ## Keeps Esc from opening the menu by itself, and the mouse free once it closes.
var is_player_dead := false
var menu: CanvasLayer


func _ready() -> void:
	menu = MENU.instantiate()
	add_child(menu)


func open() -> void:
	in_ui_mode = false
	menu.open_menu()


func can_open_settings() -> bool:
	return not in_ui_mode


func is_grabbed() -> bool:
	return false


func set_settings_open(value: bool) -> void:
	in_ui_mode = not value
	if not value: closed.emit()
